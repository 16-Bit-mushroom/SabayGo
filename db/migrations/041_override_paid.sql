-- 041_override_paid: an overridden trip reads Paid once its fees are paid.
--
-- The owner's decision (30 Nov 2026): the Terminal Manager's override
-- lets a van leave before its terminal fees are recorded; when the van's
-- statement is settled afterwards, the trip's payment status turns
-- 'paid', exactly as a 'left_unpaid' trip does (since 20 Nov). The
-- override itself stays on record -- payment_override_by, _at and _note
-- are never cleared -- and the console's trip panel keeps showing who let
-- it go, when, and why.
--
-- New settlements do this in Statements.record_payment
-- (application/finance/statement.py); this brings the trips settled
-- before the change into line. A statement still open is left alone.
-- No schema change. Down: db/migrations/down/041_override_paid.sql.

UPDATE trips t
  JOIN remittances r
    ON r.van_id = t.van_id AND r.service_date = t.service_date
   SET t.payment_status = 'paid'
 WHERE t.payment_status = 'overridden'
   AND r.status = 'settled';

INSERT INTO schema_migrations (version) VALUES ('041_override_paid');
