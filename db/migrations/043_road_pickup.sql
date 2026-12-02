-- 043_road_pickup: an alert for each boarding the camera sees on the road.
--
-- The owner's decision (1 Dec 2026): the 15 % is paid at the terminal for
-- a full van (042), so the driver may fill empty seats on the road and the
-- fares are his. The door camera's count is the check on that: each
-- boarding after departure alerts the Terminal Manager, with where it
-- happened and how many are aboard. It prices nothing. Application:
-- application/edge/capacity.py.
--
-- The value is added to whatever list the column already has, not to a
-- list written out here: a database that ran another branch's migration
-- (041_reservation_released, on the live dev database) has a type this
-- branch does not know, and a fixed list would refuse its rows.
-- Down: db/migrations/down/043_road_pickup.sql.

SET @types = (SELECT COLUMN_TYPE FROM information_schema.COLUMNS
               WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'notifications'
                 AND COLUMN_NAME = 'type');
SET @ddl = CONCAT('ALTER TABLE notifications MODIFY COLUMN type ',
                  REPLACE(@types, ')', ',''road_pickup'')'), ' NOT NULL');
PREPARE add_type FROM @ddl;
EXECUTE add_type;
DEALLOCATE PREPARE add_type;

INSERT INTO schema_migrations (version) VALUES ('043_road_pickup');
