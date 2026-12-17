-- Down for 046_fee_per_passenger: the 15 % on a full van is the setting
-- again for the statements opened from now. A statement opened under
-- 'fares' keeps it: the two rules live side by side, so nothing already
-- counted is recomputed.

DELETE FROM cooperative_policies
 WHERE policy_key = 'fee_basis' AND updated_by IS NULL
   AND description LIKE '%fares (each passenger''s fare) or full_van%';

ALTER TABLE remittances
    MODIFY COLUMN fee_basis ENUM('fares','full_van') NOT NULL DEFAULT 'full_van';

DELETE FROM schema_migrations WHERE version = '046_fee_per_passenger';
