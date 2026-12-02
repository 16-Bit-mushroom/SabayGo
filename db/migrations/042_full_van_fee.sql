-- 042_full_van_fee: the 15 % on a full van at the full-route fare.
--
-- The owner's decision (1 Dec 2026): A2Z's 15 % is the dispatching fee of
-- a full van, paid at the terminal before Start whether or not the van is
-- full. For a route trip it is
--
--     rate x seat capacity (14) x the full-route fare
--
-- the full-route fare being the fare from the route's first stop to its
-- last on the trip's day (Ecoland-Cotabato at P363: 15 % x 14 x 363 =
-- P762.30). It is also the most the operator pays for the trip. A rental
-- keeps 15 % of its agreed fee. The DCOTT ticket and the day's parking
-- stay separate fees, as before.
--
-- A statement records which rule it was opened under, so nothing already
-- settled is recomputed under the new one:
--   fares     the rule until 1 Dec: 15 % of each paid seat's fare;
--   full_van  the rule from 1 Dec: the trip's fixed 15 %, the fare lines
--             of a route trip recording income only (share 0.00).
-- Statements of earlier days, or with a payment already recorded, keep
-- 'fares'. Application: application/finance/statement.py.
-- Down: db/migrations/down/042_full_van_fee.sql.

-- The rule is a cooperative setting, read when a statement opens and kept
-- on it, like the rate: 'full_van' from now; 'fares' stays available.
INSERT INTO cooperative_policies
    (policy_key, policy_value, data_type, description)
VALUES
    ('fee_basis', 'full_van', 'string',
     'How a route trip''s 15 % is counted: full_van (seat capacity x full-route fare) or fares (each paid fare)');

ALTER TABLE remittances
    ADD COLUMN fee_basis ENUM('fares','full_van') NOT NULL DEFAULT 'full_van' AFTER rate_pct;

UPDATE remittances SET fee_basis = 'fares'
 WHERE service_date < CURDATE() OR settled_amount > 0;

-- On a full_van statement a route trip's fare line records income only.
UPDATE remittance_lines l
  JOIN remittances r ON r.remittance_id = l.remittance_id
   SET l.share_amount = 0.00
 WHERE r.fee_basis = 'full_van' AND l.request_id IS NULL;

INSERT INTO schema_migrations (version) VALUES ('042_full_van_fee');
