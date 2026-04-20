MERGE INTO __SCHEMA_NAME__.__TABLE_NAME__ AS target
USING (
    SELECT * FROM 
        (SELECT *, row_number() over (partition by ts, device_id ORDER BY severity DESC) as rn FROM staging___TABLE_NAME__)
    WHERE rn = 1
) AS source
ON target.ts = source.ts 
AND target.device_id = source.device_id 
WHEN MATCHED THEN
UPDATE SET 
    target.severity = source.severity,
    target.message = source.message,
    target.updated_date_time_utc = current_timestamp(),
    target.process_id = '__PROCESS_ID__'
WHEN NOT MATCHED THEN
INSERT (ts, device_id, severity, message, created_date_time_utc, updated_date_time_utc, process_id) 
VALUES (source.ts, source.device_id, source.severity, source.message, current_timestamp(), current_timestamp(), '__PROCESS_ID__')