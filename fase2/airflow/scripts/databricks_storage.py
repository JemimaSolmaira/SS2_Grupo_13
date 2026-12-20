import json
from pathlib import Path

import requests
from airflow.sdk import BaseHook


CONNECTION_ID = "databricks_default"

CDC_VOLUME = "/Volumes/ss2_grupo13/bronze/cdc_raw"
API_VOLUME = "/Volumes/ss2_grupo13/bronze/api_raw"


def obtener_conexion():
    conexion = BaseHook.get_connection(CONNECTION_ID)

    host = conexion.host.rstrip("/")

    if not host.startswith("https://"):
        host = f"https://{host}"

    token = (conexion.password or "").strip()

    if not token:
        raise ValueError("Token de Databricks no configurado")

    return host, token


def subir_archivo(archivo_local, ruta_destino):
    host, token = obtener_conexion()

    url = f"{host}/api/2.0/fs/files{ruta_destino}"

    headers = {
        "Authorization": f"Bearer {token}",
        "Content-Type": "application/octet-stream"
    }

    with open(archivo_local, "rb") as archivo:
        respuesta = requests.put(
            url,
            headers=headers,
            params={"overwrite": "true"},
            data=archivo,
            timeout=(10, 120)
        )

    respuesta.raise_for_status()

    print(f"Archivo subido: {ruta_destino}")

    return ruta_destino


def guardar_jsonl(eventos, archivo_local):
    ruta = Path(archivo_local)
    ruta.parent.mkdir(parents=True, exist_ok=True)

    with ruta.open("w", encoding="utf-8") as archivo:
        for evento in eventos:
            archivo.write(
                json.dumps(evento, ensure_ascii=False) + "\n"
            )

    return str(ruta)