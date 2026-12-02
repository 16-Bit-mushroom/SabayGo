-- Down for 041_override_paid: a paid trip that was let go under an
-- override reads 'overridden' again, as it did before 30 Nov. The
-- override columns were never cleared, so they say which trips these are.

UPDATE trips
   SET payment_status = 'overridden'
 WHERE payment_status = 'paid'
   AND payment_override_by IS NOT NULL;

DELETE FROM schema_migrations WHERE version = '041_override_paid';
