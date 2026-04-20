# Build context: spark-app/ (see ./build.sh --help).
# One image per Spark application: pick driver via SPARK_APP (applications/<SPARK_APP>/driver.py).
# Shared layer: Apache Spark base + optional Iceberg JAR + st_engineering wheel.
ARG SPARK_BASE=apache/spark:3.5.4-java17-python3
FROM ${SPARK_BASE}

USER root
ARG ICEBERG_VERSION=1.10.1
RUN mkdir -p /opt/spark/jars && \
    curl -fsSL "https://repo1.maven.org/maven2/org/apache/iceberg/iceberg-spark-runtime-3.5_2.12/${ICEBERG_VERSION}/iceberg-spark-runtime-3.5_2.12-${ICEBERG_VERSION}.jar" \
    -o "/opt/spark/jars/iceberg-spark-runtime-3.5_2.12-${ICEBERG_VERSION}.jar" && \
    chmod 644 "/opt/spark/jars/iceberg-spark-runtime-3.5_2.12-${ICEBERG_VERSION}.jar"

ARG WHEEL=st_engineering-0.1.0-py3-none-any.whl
COPY dist/${WHEEL} /opt/deps/${WHEEL}
RUN pip install --no-cache-dir /opt/deps/${WHEEL}

ARG SPARK_APP=ingestion
COPY applications/${SPARK_APP}/driver.py /opt/spark/work-dir/driver.py
RUN chown -R spark:spark /opt/spark/work-dir && chmod 644 /opt/spark/work-dir/driver.py

USER spark
WORKDIR /opt/spark/work-dir
LABEL org.opencontainers.image.description="st_engineering Spark job" \
      st_engineering.spark_app="${SPARK_APP}"
