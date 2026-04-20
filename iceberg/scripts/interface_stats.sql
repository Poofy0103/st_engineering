CREATE TABLE IF NOT EXISTS __FULL_TABLE_NAME__ (
  ts timestamp_ltz,
  device_id string,
  interface_name string,
  util_in double,
  util_out double,
  admin_status int,
  oper_status int,
  created_date_time_utc timestamp_ltz,
  updated_date_time_utc timestamp_ltz,
  process_id string
)
USING iceberg
PARTITIONED BY (days(updated_date_time_utc), bucket(16, device_id), days(ts))
TBLPROPERTIES (
  'format'='parquet',
  'write.compression.codec'='ZSTD',
  'write.compression-level'='4',
  'optimize.rewrite.data-file-threshold'='10',
  'optimize.rewrite.delete-file-threshold'='2',
  'vacuum.max-snapshot-age-ms'='432000000',
  'vacuum.max-metadata-files-to-keep'='10',
  'write.object-storage.enabled' = 'true',
  'write.distribution-mode' = 'range'
);

ALTER TABLE __FULL_TABLE_NAME__ WRITE ORDERED BY ts DESC, updated_date_time_utc DESC;
