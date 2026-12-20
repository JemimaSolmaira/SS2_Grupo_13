FROM apache/airflow:3.1.3

COPY requirements.txt /tmp/requirements-fase2.txt

RUN python -m pip install --no-cache-dir \
    -r /tmp/requirements-fase2.txt \
    && python -m pip check
