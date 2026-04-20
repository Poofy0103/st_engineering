MERGE INTO __SCHEMA_NAME__.__TABLE_NAME__ AS target
USING (
    SELECT * FROM staging___TABLE_NAME__
) AS source
ON target.device_id = source.device_id
WHEN MATCHED THEN
UPDATE SET 
    target.site_id = source.site_id,
    target.vendor = source.vendor,
    target.role = source.role,
    target.updated_date_time_utc = current_timestamp(),
    target.process_id = '__PROCESS_ID__'
WHEN NOT MATCHED THEN
INSERT (device_id, site_id, vendor, role, created_date_time_utc, updated_date_time_utc, process_id) 
VALUES (source.device_id, source.site_id, source.vendor, source.role, current_timestamp(), current_timestamp(), '__PROCESS_ID__')