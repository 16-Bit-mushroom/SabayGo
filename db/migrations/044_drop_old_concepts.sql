-- 044_drop_old_concepts: what the system no longer uses (the owner's review,
-- 1 Dec 2026). Every one of them is unused by the code and has no row in
-- the live data; an ALTER that would cut a value still in use fails rather
-- than truncating it.
--
--   tables   cash_remittances (the crew's per-trip cash handover, before the
--            statements of rev 603), van_photos (photos are four columns on
--            vans), yolov8_audit_logs (the rev 468 camera audit, retired)
--   values   bookings.booking_type 'driver_issued' (rev 468); bookings.status
--            'pending' (online payment; the default is now 'confirmed');
--            seat_inventory.status 'blocked' (never used);
--            conversations.kind 'conductor_driver' (the old word);
--            notifications.type 'variance_alert', 'unremitted_fare',
--            'tailored_schedule', 'terminal_policy', 'home_pickup_photo'
--            (never sent)
--   settings licence_expiry_warning_days, tracking_ping_interval_seconds,
--            walkin_info_required (nothing read them)
--   push     users.fcm_token, notifications.fcm_message_id and
--            delivery_status, passenger_settings.tailored_schedules: push
--            notifications are not part of the study; notices are in-app.
--
-- Kept, though it looked unused: trip_legs, which trip creation reads to
-- build each trip's seat slots (application/scheduling/generate_trips.py).
-- Down: db/migrations/down/044_drop_old_concepts.sql.

DROP TABLE cash_remittances;
DROP TABLE van_photos;
DROP TABLE yolov8_audit_logs;

ALTER TABLE bookings MODIFY COLUMN booking_type ENUM('app','walk_in') NOT NULL;
ALTER TABLE bookings MODIFY COLUMN status
    ENUM('confirmed','checked_in','boarded','completed','cancelled','no_show') NOT NULL DEFAULT 'confirmed';
ALTER TABLE seat_inventory MODIFY COLUMN status ENUM('available','held','booked') NOT NULL DEFAULT 'available';
ALTER TABLE conversations MODIFY COLUMN kind ENUM('passenger_dispatcher','office') NOT NULL;

-- The notification types: taken out of whatever list the column holds (a
-- database may carry another branch's type, as 043 explains).
SET @types = (SELECT COLUMN_TYPE FROM information_schema.COLUMNS
               WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'notifications' AND COLUMN_NAME = 'type');
SET @ddl = CONCAT('ALTER TABLE notifications MODIFY COLUMN type ',
                  REPLACE(REPLACE(@types, ',''variance_alert''', ''), '(''variance_alert'',', '('), ' NOT NULL');
PREPARE drop_type FROM @ddl; EXECUTE drop_type; DEALLOCATE PREPARE drop_type;
SET @types = (SELECT COLUMN_TYPE FROM information_schema.COLUMNS
               WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'notifications' AND COLUMN_NAME = 'type');
SET @ddl = CONCAT('ALTER TABLE notifications MODIFY COLUMN type ',
                  REPLACE(REPLACE(@types, ',''unremitted_fare''', ''), '(''unremitted_fare'',', '('), ' NOT NULL');
PREPARE drop_type FROM @ddl; EXECUTE drop_type; DEALLOCATE PREPARE drop_type;
SET @types = (SELECT COLUMN_TYPE FROM information_schema.COLUMNS
               WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'notifications' AND COLUMN_NAME = 'type');
SET @ddl = CONCAT('ALTER TABLE notifications MODIFY COLUMN type ',
                  REPLACE(REPLACE(@types, ',''tailored_schedule''', ''), '(''tailored_schedule'',', '('), ' NOT NULL');
PREPARE drop_type FROM @ddl; EXECUTE drop_type; DEALLOCATE PREPARE drop_type;
SET @types = (SELECT COLUMN_TYPE FROM information_schema.COLUMNS
               WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'notifications' AND COLUMN_NAME = 'type');
SET @ddl = CONCAT('ALTER TABLE notifications MODIFY COLUMN type ',
                  REPLACE(REPLACE(@types, ',''terminal_policy''', ''), '(''terminal_policy'',', '('), ' NOT NULL');
PREPARE drop_type FROM @ddl; EXECUTE drop_type; DEALLOCATE PREPARE drop_type;
SET @types = (SELECT COLUMN_TYPE FROM information_schema.COLUMNS
               WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'notifications' AND COLUMN_NAME = 'type');
SET @ddl = CONCAT('ALTER TABLE notifications MODIFY COLUMN type ',
                  REPLACE(REPLACE(@types, ',''home_pickup_photo''', ''), '(''home_pickup_photo'',', '('), ' NOT NULL');
PREPARE drop_type FROM @ddl; EXECUTE drop_type; DEALLOCATE PREPARE drop_type;

DELETE FROM cooperative_policies
 WHERE policy_key IN ('licence_expiry_warning_days', 'tracking_ping_interval_seconds', 'walkin_info_required');

ALTER TABLE users DROP COLUMN fcm_token;
ALTER TABLE notifications DROP COLUMN fcm_message_id, DROP COLUMN delivery_status;
ALTER TABLE passenger_settings DROP COLUMN tailored_schedules;

INSERT INTO schema_migrations (version) VALUES ('044_drop_old_concepts');
