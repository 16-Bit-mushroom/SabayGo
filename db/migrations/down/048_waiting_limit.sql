-- Down for 048_waiting_limit: the alerts already sent stay, as system
-- alerts; the value leaves the list, whatever else the list holds.

UPDATE notifications SET type = 'system_alert' WHERE type = 'must_leave';

SET @types = (SELECT COLUMN_TYPE FROM information_schema.COLUMNS
               WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'notifications'
                 AND COLUMN_NAME = 'type');
SET @ddl = CONCAT('ALTER TABLE notifications MODIFY COLUMN type ',
                  REPLACE(@types, ',''must_leave''', ''), ' NOT NULL');
PREPARE drop_type FROM @ddl;
EXECUTE drop_type;
DEALLOCATE PREPARE drop_type;

DELETE FROM cooperative_policies WHERE policy_key = 'max_wait_minutes';

DELETE FROM schema_migrations WHERE version = '048_waiting_limit';
