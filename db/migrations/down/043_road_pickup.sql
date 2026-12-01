-- Down for 043_road_pickup: the alerts already sent stay, as system alerts;
-- the value leaves the list, whatever else the list holds.

UPDATE notifications SET type = 'system_alert' WHERE type = 'road_pickup';

SET @types = (SELECT COLUMN_TYPE FROM information_schema.COLUMNS
               WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'notifications'
                 AND COLUMN_NAME = 'type');
SET @ddl = CONCAT('ALTER TABLE notifications MODIFY COLUMN type ',
                  REPLACE(@types, ',''road_pickup''', ''), ' NOT NULL');
PREPARE drop_type FROM @ddl;
EXECUTE drop_type;
DEALLOCATE PREPARE drop_type;

DELETE FROM schema_migrations WHERE version = '043_road_pickup';
