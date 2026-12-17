-- Down for 049_camera_only: the mark goes, and the trips that had it are
-- trips with no Dispatcher assigned again.
--
-- A phone checked out with no Dispatcher cannot be kept as it was: the old
-- column needs a person. It is given whoever checked the phone out, who is
-- on the same row and did hold it; nobody is invented.

UPDATE device_checkouts SET dispatcher_id = checked_out_by
 WHERE dispatcher_id IS NULL;

-- MySQL refuses to make a foreign key's column required while the key is
-- there (error 1832), so the key is put back after it.
ALTER TABLE device_checkouts DROP FOREIGN KEY fk_checkout_dispatcher;

ALTER TABLE device_checkouts
    MODIFY COLUMN dispatcher_id CHAR(36) NOT NULL,
    ADD CONSTRAINT fk_checkout_dispatcher
        FOREIGN KEY (dispatcher_id) REFERENCES users (user_id);

ALTER TABLE trips
    DROP CHECK chk_trip_camera_only,
    DROP COLUMN camera_only;

DELETE FROM schema_migrations WHERE version = '049_camera_only';
