-- 048_waiting_limit: a van waits 2 hours 30 minutes at most.
--
-- A2Z's interview (17 Dec 2026): a van leaves once its waiting time is up,
-- even without 14 passengers, because other vans are in line behind it.
-- The management has already agreed this with the drivers and dispatchers.
-- The trip's own time is the end of the wait, so a reservation made days
-- ahead keeps its meaning: loading opens `max_wait_minutes` before the
-- trip time, the van may start as soon as all its seats are paid, and at
-- the trip time it must leave. `must_leave` is the alert that says so, to
-- the Dispatcher, the Cashier and the Terminal Manager, once per trip.
-- Application: application/operations/waiting.py.
--
-- The value is added to whatever list the column already has, as in 043.
-- Down: db/migrations/down/048_waiting_limit.sql.

INSERT INTO cooperative_policies
    (policy_key, policy_value, data_type, description)
VALUES
    ('max_wait_minutes', '150', 'int',
     'The longest a van waits for passengers: loading opens this many minutes before the trip time, and at the trip time the van must leave');

SET @types = (SELECT COLUMN_TYPE FROM information_schema.COLUMNS
               WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'notifications'
                 AND COLUMN_NAME = 'type');
SET @ddl = CONCAT('ALTER TABLE notifications MODIFY COLUMN type ',
                  REPLACE(@types, ')', ',''must_leave'')'), ' NOT NULL');
PREPARE add_type FROM @ddl;
EXECUTE add_type;
DEALLOCATE PREPARE add_type;

INSERT INTO schema_migrations (version) VALUES ('048_waiting_limit');
