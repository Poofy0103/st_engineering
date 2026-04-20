# Extends the official image so extra Python deps are baked in (compose + Dev Container).
ARG AIRFLOW_BASE_IMAGE=apache/airflow:3.2.0
FROM ${AIRFLOW_BASE_IMAGE}

USER root
COPY --chown=airflow:root airflow-docker/requirements-container.txt /tmp/requirements-container.txt
USER airflow
RUN pip install --no-cache-dir --user -r /tmp/requirements-container.txt
