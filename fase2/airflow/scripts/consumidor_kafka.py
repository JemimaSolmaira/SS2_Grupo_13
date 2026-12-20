
import hashlib
import json
import os
import time

from collections import defaultdict, Counter
from pathlib import Path

from confluent_kafka import Consumer, TopicPartition

from databricks_storage import (
    guardar_jsonl,
    subir_archivo,
    CDC_VOLUME
)


BOOTSTRAP_SERVERS = os.getenv(
    "KAFKA_BOOTSTRAP_SERVERS",
    "kafka:29092"
)

GROUP_ID = "ss2-fase2-airflow-cdc"

DIRECTORIO_LOCAL = Path(
    "/opt/airflow/fase2/data"
)

TOPICS = [
    "ss2.oltp.aduana",
    "ss2.oltp.declaracion",
    "ss2.oltp.declaracion_linea",
    "ss2.oltp.departamento",
    "ss2.oltp.empresa",
    "ss2.oltp.municipio",
    "ss2.oltp.pais",
    "ss2.oltp.producto_sac",
    "ss2.oltp.tipo_cambio"
]


def validar_kafka(consumidor):

    print("Validando conexion con Kafka...")

    metadata = consumidor.list_topics(timeout=10)

    faltantes = [
        topic for topic in TOPICS
        if topic not in metadata.topics
        or metadata.topics[topic].error is not None
    ]

    if faltantes:
        raise RuntimeError(
            f"Topics no disponibles: {faltantes}"
        )

    print("Conexion con Kafka validada correctamente")
    print(f"Topics disponibles: {len(TOPICS)}")


def consumir_lote(max_eventos=20000, timeout=60):

    inicio = time.monotonic()

    DIRECTORIO_LOCAL.mkdir(
        parents=True,
        exist_ok=True
    )

    errores_kafka = []

    def registrar_error(error):
        errores_kafka.append(str(error))

    consumidor = Consumer({
        "bootstrap.servers": BOOTSTRAP_SERVERS,
        "group.id": GROUP_ID,
        "auto.offset.reset": "earliest",
        "enable.auto.commit": False,
        "enable.auto.offset.store": False,
        "max.poll.interval.ms": 900000,
        "error_cb": registrar_error
    })

    eventos_por_topic = defaultdict(list)
    operaciones = defaultdict(Counter)

    # Timestamp mas antiguo por topic

    timestamps_origen = {}

    rangos = {}
    offsets = {}

    total = 0
    tombstones = 0
    archivos = []

    try:

        # 1. Validar disponibilidad de Kafka

        validar_kafka(consumidor)

        consumidor.subscribe(TOPICS)

        print("Iniciando consumo de eventos CDC")

        inicio_consumo = time.monotonic()

        # 2. Consumir eventos de Kafka

        while (
            total < max_eventos
            and time.monotonic() - inicio_consumo < timeout
        ):

            mensaje = consumidor.poll(2.0)

            if errores_kafka:
                raise RuntimeError(
                    f"Error de Kafka: {errores_kafka[-1]}"
                )

            if mensaje is None:
                continue

            if mensaje.error():
                raise RuntimeError(
                    str(mensaje.error())
                )

            topic = mensaje.topic()
            particion = mensaje.partition()
            offset = mensaje.offset()

            identificador = (topic, particion)

            if identificador not in rangos:
                rangos[identificador] = [
                    offset,
                    offset
                ]
            else:
                rangos[identificador][1] = offset

            offsets[identificador] = offset + 1

            total += 1

            # 3. Manejar tombstones

            if mensaje.value() is None:

                tombstones += 1

                operaciones[topic]["tombstone"] += 1

                continue

            # 4. Interpretar evento Debezium

            evento = json.loads(
                mensaje.value().decode("utf-8")
            )

            operacion = evento.get("op")

            if operacion not in ("r", "c", "u", "d"):

                raise ValueError(
                    f"Operacion CDC desconocida: {operacion}"
                )

            clave = (
                json.loads(
                    mensaje.key().decode("utf-8")
                )
                if mensaje.key()
                else None
            )

            # Obtener timestamp original de PostgreSQL
            # Excluir snapshots del calculo de latencia

            origen = evento.get("source") or {}

            timestamp_origen = origen.get("ts_ms")

            if (
                operacion in ("c", "u", "d")
                and isinstance(timestamp_origen, (int, float))
                and timestamp_origen > 0
            ):

                timestamp_origen = int(timestamp_origen)

                if topic not in timestamps_origen:

                    timestamps_origen[topic] = timestamp_origen

                else:

                    timestamps_origen[topic] = min(
                        timestamps_origen[topic],
                        timestamp_origen
                    )

            # Agregar metadatos de Kafka

            evento["_kafka"] = {
                "topic": topic,
                "partition": particion,
                "offset": offset,
                "key": clave
            }

            eventos_por_topic[topic].append(evento)

            operaciones[topic][operacion] += 1

        # 5. Verificar disponibilidad de Kafka

        validar_kafka(consumidor)

        if errores_kafka:
            raise RuntimeError(
                f"Error de Kafka: {errores_kafka[-1]}"
            )

        # 6. Verificar si existen eventos

        if not offsets:

            if not consumidor.assignment():
                raise RuntimeError(
                    "Kafka no asigno particiones al consumidor"
                )

            print("No hay eventos nuevos en Kafka")

            return {
                "eventos": 0,
                "mensajes_consumidos": 0,
                "tombstones": 0,
                "archivos": [],
                "operaciones": {},
                "timestamps_origen": {},
                "duracion_segundos": round(
                    time.monotonic() - inicio,
                    2
                ),
                "estado": "sin_datos"
            }

        # 7. Generar identificador del lote

        contenido_lote = json.dumps(
            sorted([
                [
                    topic,
                    particion,
                    rango[0],
                    rango[1]
                ]
                for (topic, particion), rango
                in rangos.items()
            ])
        )

        batch_id = hashlib.sha256(
            contenido_lote.encode("utf-8")
        ).hexdigest()[:20]

        print(f"Batch ID: {batch_id}")
        print(f"Mensajes consumidos: {total}")
        print(f"Tombstones detectados: {tombstones}")

        # 8. Generar y subir un archivo por topic

        for topic, eventos in eventos_por_topic.items():

            nombre = f"{topic}_{batch_id}.jsonl"

            archivo_local = DIRECTORIO_LOCAL / nombre

            for evento in eventos:

                evento["_batch_id"] = batch_id

                evento["_file_name"] = nombre

            guardar_jsonl(
                eventos,
                archivo_local
            )

            destino = f"{CDC_VOLUME}/{nombre}"

            print(f"Subiendo archivo: {nombre}")

            subir_archivo(
                archivo_local,
                destino
            )

            archivos.append(destino)

            archivo_local.unlink(missing_ok=True)

            print(
                f"Topic: {topic} | "
                f"Eventos: {len(eventos)} | "
                f"Operaciones: {dict(operaciones[topic])}"
            )

        # 9. Confirmar offsets despues de las subidas

        validar_kafka(consumidor)

        if errores_kafka:
            raise RuntimeError(
                f"Error de Kafka: {errores_kafka[-1]}"
            )

        confirmados = consumidor.commit(
            offsets=[
                TopicPartition(
                    topic,
                    particion,
                    offset
                )
                for (topic, particion), offset
                in offsets.items()
            ],
            asynchronous=False
        )

        if not confirmados:
            raise RuntimeError(
                "Kafka no devolvio offsets confirmados"
            )

        for particion in confirmados:

            if particion.error:

                raise RuntimeError(
                    str(particion.error)
                )

            print(
                f"Offset confirmado: "
                f"{particion.topic} | "
                f"Particion: {particion.partition} | "
                f"Offset: {particion.offset}"
            )

        print("Offsets confirmados correctamente")

        # 10. Generar resumen de ejecucion

        resumen = {
            "batch_id": batch_id,
            "eventos": total - tombstones,
            "mensajes_consumidos": total,
            "tombstones": tombstones,
            "archivos": archivos,
            "operaciones": {
                topic: dict(conteo)
                for topic, conteo
                in operaciones.items()
            },
            "timestamps_origen": timestamps_origen,
            "duracion_segundos": round(
                time.monotonic() - inicio,
                2
            ),
            "estado": "exitoso"
        }

        print("Resumen de ingesta CDC:")

        print(
            json.dumps(
                resumen,
                indent=2
            )
        )

        return resumen

    except Exception as error:

        print(f"Error durante la ingesta: {error}")

        print(
            "La ingesta fallo. "
            "Revisar archivos y offsets antes de continuar."
        )

        raise

    finally:

        consumidor.close()

        print("Consumidor Kafka cerrado")
