-- Down for 042_full_van_fee: every statement back on 15 % of each fare.
-- A route trip's fare lines get their share back; a statement's totals
-- are recomputed the next time anything on it changes.

UPDATE remittance_lines l
  JOIN remittances r ON r.remittance_id = l.remittance_id
   SET l.share_amount = ROUND(l.gross_fare * r.rate_pct / 100, 2)
 WHERE r.fee_basis = 'full_van' AND l.request_id IS NULL;

ALTER TABLE remittances DROP COLUMN fee_basis;

DELETE FROM cooperative_policies WHERE policy_key = 'fee_basis';

DELETE FROM schema_migrations WHERE version = '042_full_van_fee';
