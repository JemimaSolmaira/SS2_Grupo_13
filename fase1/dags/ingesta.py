"""Ingesta incremental del dominio retail. Ejecutar mediante Airflow."""
import hashlib
import json
import logging
from contextlib import closing

from airflow.providers.postgres.hooks.postgres import PostgresHook
from psycopg2 import sql
from psycopg2.extras import execute_values

LOG = logging.getLogger(__name__)
TABLAS = ('categoria', 'cliente', 'departamento', 'empleado', 'municipio',
          'producto', 'subcategoria', 'ticket', 'ticket_detalle', 'tienda')


def columnas(cur, tabla):
    cur.execute('''SELECT a.attname, format_type(a.atttypid, a.atttypmod)
                   FROM pg_attribute a JOIN pg_class c ON c.oid=a.attrelid
                   JOIN pg_namespace n ON n.oid=c.relnamespace
                   WHERE n.nspname='oltp' AND c.relname=%s
                     AND a.attnum>0 AND NOT a.attisdropped
                   ORDER BY a.attnum''', (tabla,))
    return cur.fetchall()


def preparar_raw(cur, tabla, cols):
    defs = [sql.SQL('{} {}{}').format(sql.Identifier(n), sql.SQL(t),
            sql.SQL(' NOT NULL' if n in ('id', 'actualizado_en') else ''))
            for n, t in cols]
    defs += [sql.SQL('_lote_id TEXT NOT NULL'),
             sql.SQL('_fecha_extraccion TIMESTAMPTZ NOT NULL'),
             sql.SQL('PRIMARY KEY (_lote_id, id)')]
    cur.execute(sql.SQL('CREATE TABLE IF NOT EXISTS raw.{} ({}) '
                        'PARTITION BY LIST (_lote_id)').format(
                            sql.Identifier(tabla), sql.SQL(', ').join(defs)))


def validar(tabla, r, superior):
    motivos = []
    if r['id'] is None or r['id'] <= 0:
        motivos.append('ID nulo o no positivo')
    if r['creado_en'] is None or r['actualizado_en'] is None or r['actualizado_en'] < r['creado_en']:
        motivos.append('Fechas de auditoria incoherentes')
    if tabla == 'producto' and r['precio_lista'] < 0:
        motivos.append('Precio de lista negativo')
    if tabla == 'ticket_detalle':
        if r['cantidad'] <= 0:
            motivos.append('Cantidad no positiva')
        if r['precio_unitario'] < 0 or r['descuento'] < 0:
            motivos.append('Precio o descuento negativo')
        if r['cantidad'] > 0 and r['descuento'] > r['cantidad'] * r['precio_unitario']:
            motivos.append('Descuento superior al importe bruto')
    if tabla == 'ticket' and r['fecha_hora'] > superior:
        motivos.append('Fecha del ticket futura respecto al corte')
    return motivos


def ingerir(lote):
    """Un lote atomico; reintentar con el mismo run_id no duplica datos."""
    with closing(PostgresHook(postgres_conn_id='fuente_postgres').get_conn()) as origen, \
         closing(PostgresHook(postgres_conn_id='dw_postgres').get_conn()) as destino:
        with origen.cursor() as src, destino.cursor() as dst:
            # Serializar cargas incluso si se invoca desde otro DAG.
            dst.execute('SELECT pg_advisory_lock(13001)')
            dst.execute('SELECT tabla, estado, marca_superior FROM control.bitacora_cargas WHERE lote=%s', (lote,))
            previos = dst.fetchall()
            if len(previos) == len(TABLAS) and all(r[1] == 'EXITOSO' for r in previos):
                LOG.info('Lote %s ya cargado; se omite', lote)
                destino.commit()
                return
            # Evitar perder escrituras que aun no han confirmado al fijar el corte.
            # SHARE bloquea temporalmente INSERT/UPDATE/DELETE de la fuente.
            src.execute("SET LOCAL lock_timeout = '30s'")
            src.execute(sql.SQL('LOCK TABLE {} IN SHARE MODE').format(sql.SQL(', ').join(
                sql.Identifier('oltp', t) for t in TABLAS)))
            src.execute('SELECT clock_timestamp()')
            fecha_extraccion = src.fetchone()[0]
            corte = fecha_extraccion
            if previos:
                corte = previos[0][2]
            # Persistir los limites del lote antes de cargar; conservarlos al reintentar.
            for tabla in TABLAS:
                nombre = 'oltp.' + tabla
                dst.execute('INSERT INTO control.marca_agua(tabla) VALUES (%s) ON CONFLICT DO NOTHING', (nombre,))
                dst.execute('''INSERT INTO control.bitacora_cargas(lote, tabla, marca_inferior, marca_superior)
                               SELECT %s, tabla, ultima_marca, %s FROM control.marca_agua WHERE tabla=%s
                               ON CONFLICT (lote, tabla) DO NOTHING''', (lote, corte, nombre))
            destino.commit()
            conteos = {}
            try:
                for tabla in TABLAS:
                    nombre = 'oltp.' + tabla
                    dst.execute('''SELECT b.marca_inferior::text, b.marca_superior, m.ultima_marca=b.marca_inferior
                                   FROM control.bitacora_cargas b JOIN control.marca_agua m USING(tabla)
                                   WHERE b.lote=%s AND b.tabla=%s''', (lote, nombre))
                    inferior, superior, vigente = dst.fetchone()
                    if not vigente:
                        raise RuntimeError(f'Lote antiguo: la marca de {nombre} ya avanzo')
                    cols = columnas(src, tabla)
                    nombres = [n for n, _ in cols]
                    preparar_raw(dst, tabla, cols)
                    src.execute(sql.SQL('SELECT {} FROM {} WHERE actualizado_en > %s::timestamptz '
                                        'AND actualizado_en <= %s ORDER BY actualizado_en, id').format(
                        sql.SQL(', ').join(map(sql.Identifier, nombres)), sql.Identifier('oltp', tabla)),
                        (inferior, superior))
                    extraidas = cargadas = rechazadas = 0
                    insert = sql.SQL('INSERT INTO raw.{} ({}) VALUES %s ON CONFLICT (_lote_id,id) DO NOTHING').format(
                        sql.Identifier(tabla), sql.SQL(', ').join(map(sql.Identifier, nombres + ['_lote_id', '_fecha_extraccion'])))
                    particion = False
                    while True:
                        filas = src.fetchmany(2000)
                        if not filas:
                            break
                        buenas, malas = [], []
                        for fila in filas:
                            r = dict(zip(nombres, fila))
                            motivos = validar(tabla, r, superior)
                            if motivos:
                                registro = json.dumps(r, default=str, ensure_ascii=False, sort_keys=True)
                                huella = hashlib.sha256(registro.encode('utf-8')).hexdigest()
                                malas.append((lote, nombre, registro, huella, '; '.join(motivos)))
                            else:
                                buenas.append(tuple(fila) + (lote, fecha_extraccion))
                        extraidas += len(filas)
                        if buenas:
                            if not particion:
                                dst.execute('SELECT raw.crear_particion_lote(%s,%s)', (tabla, lote))
                                particion = True
                            execute_values(dst, insert.as_string(dst), buenas, page_size=1000)
                            cargadas += len(buenas)
                        if malas:
                            execute_values(dst, '''INSERT INTO control.cuarentena(lote,tabla,registro,huella_registro,motivo)
                                VALUES %s ON CONFLICT (lote,tabla,huella_registro) DO NOTHING''', malas, page_size=1000)
                            rechazadas += len(malas)
                        conteos[nombre] = (extraidas, cargadas, rechazadas)
                    dst.execute('SELECT count(*) FROM raw.' + sql.Identifier(tabla).as_string(dst) + ' WHERE _lote_id=%s', (lote,))
                    if dst.fetchone()[0] != cargadas:
                        raise RuntimeError(f'Conteo RAW inesperado en {nombre}')
                    dst.execute('SELECT count(*) FROM control.cuarentena WHERE lote=%s AND tabla=%s', (lote, nombre))
                    if dst.fetchone()[0] != rechazadas:
                        raise RuntimeError(f'Conteo cuarentena inesperado en {nombre}')
                    dst.execute('''UPDATE control.marca_agua SET ultima_marca=%s, fecha_actualizacion=clock_timestamp()
                                   WHERE tabla=%s''', (superior, nombre))
                    dst.execute('''UPDATE control.bitacora_cargas SET filas_extraidas=%s, filas_cargadas=%s,
                                   filas_rechazadas=%s, estado='EXITOSO', fin=clock_timestamp(), mensaje_error=NULL
                                   WHERE lote=%s AND tabla=%s''', (extraidas, cargadas, rechazadas, lote, nombre))
                    LOG.info('%s: extraidas=%s cargadas=%s rechazadas=%s', nombre, extraidas, cargadas, rechazadas)
                destino.commit()
            except Exception as exc:
                destino.rollback()
                # Ninguna carga ni marca se confirma si falla el lote.
                for tabla in TABLAS:
                    nombre = 'oltp.' + tabla
                    dst.execute('''UPDATE control.bitacora_cargas SET estado='FALLIDO', fin=clock_timestamp(),
                                   filas_extraidas=%s, filas_cargadas=0, filas_rechazadas=0, mensaje_error=%s
                                   WHERE lote=%s AND tabla=%s''', (conteos.get(nombre, (0,0,0))[0], type(exc).__name__, lote, nombre))
                destino.commit()
                raise
            finally:
                origen.rollback()  # libera bloqueos de la fuente
