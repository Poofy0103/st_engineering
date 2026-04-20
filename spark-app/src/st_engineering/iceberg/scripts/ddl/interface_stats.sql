CREATE TABLE IF NOT EXISTS __SCHEMA_NAME__.__TABLE_NAME__ (
  ts timestamp,
  device_id string,
  interface_name string,
  util_in double,
  util_out double,
  admin_status int,
  oper_status int,
  created_date_time_utc timestamp,
  updated_date_time_utc timestamp,
  process_id string
)
USING iceberg
PARTITIONED BY (hour(updated_date_time_utc), truncate(process_id, 24))
TBLPROPERTIES (
  'format'='parquet',
  'write.compression.codec'='ZSTD',
  'write.compression-level'='4',
  'optimize.rewrite.data-file-threshold'='10',
  'optimize.rewrite.delete-file-threshold'='2',
  'vacuum.max-snapshot-age-ms'='432000000',
  'vacuum.max-metadata-files-to-keep'='10',
  'write.distribution-mode' = 'range',
  'write.spark.accept-any-schema' = 'true'
);

ALTER TABLE __SCHEMA_NAME__.__TABLE_NAME__ WRITE ORDERED BY updated_date_time_utc DESC, ts DESC;