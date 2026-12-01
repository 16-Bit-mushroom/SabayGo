-- Down for 044_drop_old_concepts: the structure back, empty as it was.
-- The settings return at the values they shipped with.

ALTER TABLE passenger_settings ADD COLUMN tailored_schedules TINYINT(1) NOT NULL DEFAULT 1 AFTER push_enabled;
ALTER TABLE notifications
    ADD COLUMN fcm_message_id VARCHAR(128) NULL AFTER is_read,
    ADD COLUMN delivery_status ENUM('queued','sent','failed') NOT NULL DEFAULT 'queued' AFTER fcm_message_id;
ALTER TABLE users ADD COLUMN fcm_token VARCHAR(512) NULL AFTER account_status;

INSERT INTO cooperative_policies (policy_key, policy_value, data_type, description) VALUES
    ('licence_expiry_warning_days', '30', 'int', 'Days before a driver licence expires that the office is warned.'),
    ('tracking_ping_interval_seconds', '10', 'int', 'How often an in-vehicle unit should report its position.'),
    ('walkin_info_required', 'false', 'bool', 'Walk-in passenger details optional (receipt purposes only)');

SET @types = (SELECT COLUMN_TYPE FROM information_schema.COLUMNS
               WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'notifications' AND COLUMN_NAME = 'type');
SET @ddl = CONCAT('ALTER TABLE notifications MODIFY COLUMN type ',
                  REPLACE(@types, ')', ',''variance_alert'')'), ' NOT NULL');
PREPARE add_type FROM @ddl; EXECUTE add_type; DEALLOCATE PREPARE add_type;
SET @types = (SELECT COLUMN_TYPE FROM information_schema.COLUMNS
               WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'notifications' AND COLUMN_NAME = 'type');
SET @ddl = CONCAT('ALTER TABLE notifications MODIFY COLUMN type ',
                  REPLACE(@types, ')', ',''unremitted_fare'')'), ' NOT NULL');
PREPARE add_type FROM @ddl; EXECUTE add_type; DEALLOCATE PREPARE add_type;
SET @types = (SELECT COLUMN_TYPE FROM information_schema.COLUMNS
               WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'notifications' AND COLUMN_NAME = 'type');
SET @ddl = CONCAT('ALTER TABLE notifications MODIFY COLUMN type ',
                  REPLACE(@types, ')', ',''tailored_schedule'')'), ' NOT NULL');
PREPARE add_type FROM @ddl; EXECUTE add_type; DEALLOCATE PREPARE add_type;
SET @types = (SELECT COLUMN_TYPE FROM information_schema.COLUMNS
               WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'notifications' AND COLUMN_NAME = 'type');
SET @ddl = CONCAT('ALTER TABLE notifications MODIFY COLUMN type ',
                  REPLACE(@types, ')', ',''terminal_policy'')'), ' NOT NULL');
PREPARE add_type FROM @ddl; EXECUTE add_type; DEALLOCATE PREPARE add_type;
SET @types = (SELECT COLUMN_TYPE FROM information_schema.COLUMNS
               WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'notifications' AND COLUMN_NAME = 'type');
SET @ddl = CONCAT('ALTER TABLE notifications MODIFY COLUMN type ',
                  REPLACE(@types, ')', ',''home_pickup_photo'')'), ' NOT NULL');
PREPARE add_type FROM @ddl; EXECUTE add_type; DEALLOCATE PREPARE add_type;

ALTER TABLE conversations MODIFY COLUMN kind ENUM('passenger_dispatcher','office','conductor_driver') NOT NULL;
ALTER TABLE seat_inventory MODIFY COLUMN status ENUM('available','held','booked','blocked') NOT NULL DEFAULT 'available';
ALTER TABLE bookings MODIFY COLUMN status
    ENUM('pending','confirmed','checked_in','boarded','completed','cancelled','no_show') NOT NULL DEFAULT 'pending';
ALTER TABLE bookings MODIFY COLUMN booking_type ENUM('app','walk_in','driver_issued') NOT NULL;

CREATE TABLE `cash_remittances` (
  `remittance_id` char(36) NOT NULL,
  `trip_id` char(36) NOT NULL,
  `collected_by_user_id` char(36) NOT NULL,
  `expected_amount` decimal(10,2) NOT NULL,
  `declared_amount` decimal(10,2) DEFAULT NULL,
  `received_amount` decimal(10,2) DEFAULT NULL,
  `variance` decimal(10,2) DEFAULT NULL,
  `status` enum('pending','submitted','received','disputed') NOT NULL DEFAULT 'pending',
  `submitted_at` datetime(6) DEFAULT NULL,
  `received_at` datetime(6) DEFAULT NULL,
  `received_by_user_id` char(36) DEFAULT NULL,
  `notes` varchar(512) DEFAULT NULL,
  `created_at` datetime(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
  `updated_at` datetime(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6),
  PRIMARY KEY (`remittance_id`),
  UNIQUE KEY `uq_remittance_trip_crew` (`trip_id`,`collected_by_user_id`),
  KEY `idx_remittance_status` (`status`,`created_at`),
  KEY `idx_remittance_crew` (`collected_by_user_id`,`created_at`),
  KEY `fk_remittance_receiver` (`received_by_user_id`),
  CONSTRAINT `fk_remittance_collector` FOREIGN KEY (`collected_by_user_id`) REFERENCES `users` (`user_id`),
  CONSTRAINT `fk_remittance_receiver` FOREIGN KEY (`received_by_user_id`) REFERENCES `users` (`user_id`),
  CONSTRAINT `fk_remittance_trip` FOREIGN KEY (`trip_id`) REFERENCES `trips` (`trip_id`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;
CREATE TABLE `van_photos` (
  `photo_id` char(36) NOT NULL,
  `van_id` char(36) NOT NULL,
  `position` enum('front','back','left','right','interior') NOT NULL,
  `photo_url` varchar(512) NOT NULL,
  `uploaded_at` datetime(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
  PRIMARY KEY (`photo_id`),
  UNIQUE KEY `uq_van_position` (`van_id`,`position`),
  CONSTRAINT `fk_van_photo_van` FOREIGN KEY (`van_id`) REFERENCES `vans` (`van_id`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;
CREATE TABLE `yolov8_audit_logs` (
  `audit_id` char(36) NOT NULL,
  `trip_id` char(36) NOT NULL,
  `leg_sequence` smallint unsigned DEFAULT NULL,
  `triggered_by_user_id` char(36) DEFAULT NULL,
  `trigger_type` enum('manual','door_close','gps_node','scheduled') NOT NULL DEFAULT 'manual',
  `visual_count` smallint unsigned NOT NULL,
  `booked_count` smallint unsigned NOT NULL,
  `variance` smallint NOT NULL,
  `model_version` varchar(32) DEFAULT NULL,
  `inference_ms` int unsigned DEFAULT NULL,
  `confidence_avg` decimal(4,3) DEFAULT NULL,
  `snapshot_url` varchar(512) DEFAULT NULL,
  `resolution_status` enum('reconciled','pending','resolved','ignored','failed') NOT NULL DEFAULT 'pending',
  `resolved_by_user_id` char(36) DEFAULT NULL,
  `resolved_at` datetime(6) DEFAULT NULL,
  `resolution_notes` varchar(512) DEFAULT NULL,
  `captured_at` datetime(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
  PRIMARY KEY (`audit_id`),
  KEY `idx_audit_trip` (`trip_id`,`captured_at`),
  KEY `idx_audit_pending` (`resolution_status`,`captured_at`),
  KEY `fk_audit_trigger_user` (`triggered_by_user_id`),
  KEY `fk_audit_resolver` (`resolved_by_user_id`),
  CONSTRAINT `fk_audit_resolver` FOREIGN KEY (`resolved_by_user_id`) REFERENCES `users` (`user_id`),
  CONSTRAINT `fk_audit_trigger_user` FOREIGN KEY (`triggered_by_user_id`) REFERENCES `users` (`user_id`),
  CONSTRAINT `fk_audit_trip` FOREIGN KEY (`trip_id`) REFERENCES `trips` (`trip_id`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

DELETE FROM schema_migrations WHERE version = '044_drop_old_concepts';
