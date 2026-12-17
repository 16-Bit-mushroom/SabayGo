-- 049_camera_only: a trip with the camera and no Dispatcher.
--
-- A2Z's interview (17 Dec 2026): when none of its dispatchers is free, the
-- camera stands in, so nobody outside A2Z is asked to collect. The owner's
-- decision the same day: on such a trip the Cashier takes the cash at the
-- counter. Marking a trip `camera_only` is the office's choice on the
-- Dispatcher picker; it names no Dispatcher (the CHECK), it starts only
-- while the van's camera is live, and only there may a Cashier mark seats
-- Paid, list walk-ins, cancel, explain a boarding and mark Arrived
-- (application/operations/guards.py). The camera's count still sets no fee.
--
-- A phone may therefore go out with the van alone: the check-out's
-- Dispatcher becomes optional.
--
-- Down: db/migrations/down/049_camera_only.sql.

ALTER TABLE trips
    ADD COLUMN camera_only BOOLEAN NOT NULL DEFAULT FALSE AFTER dispatcher_id,
    ADD CONSTRAINT chk_trip_camera_only
        CHECK (camera_only = FALSE OR dispatcher_id IS NULL);

ALTER TABLE device_checkouts
    MODIFY COLUMN dispatcher_id CHAR(36) NULL;

INSERT INTO schema_migrations (version) VALUES ('049_camera_only');
