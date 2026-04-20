MERGE INTO __SCHEMA_NAME__.__TABLE_NAME__ AS target
USING (
    SELECT * FROM 
        (SELECT *, row_number() over (partition by ts, device_id, interface_name ORDER BY util_out DESC) as rn FROM staging___TABLE_NAME__)
    WHERE rn = 1
) AS source
ON target.ts = source.ts 
AND target.device_id = source.device_id 
AND target.interface_name = source.interface_name
WHEN MATCHED THEN
UPDATE SET 
    target.util_in = source.util_in,
    target.util_out = source.util_out,
    target.admin_status = source.admin_status,
    target.oper_status = source.oper_status,
    target.updated_date_time_utc = current_timestamp(),
    target.process_id = '__PROCESS_ID__'
WHEN NOT MATCHED THEN
INSERT (ts, device_id, interface_name, util_in, util_out, admin_status, oper_status, created_date_time_utc, updated_date_time_utc, process_id)
VALUES (source.ts, source.device_id, source.interface_name, source.util_in, source.util_out, source.admin_status, source.oper_status, current_timestamp(), current_timestamp(), '__PROCESS_ID__')