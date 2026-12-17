-- 046_fee_per_passenger: A2Z's 15 % on each passenger's fare again.
--
-- A2Z's interview (17 Dec 2026): 5 passengers aboard, the van owes 15 % of
-- 5 fares. That is the 'fares' rule of the statement, which 042 had
-- replaced on 1 Dec with a fixed 15 % of a full van. Both stay available
-- (the `fee_basis` setting); the one in force from now is 'fares'.
--
-- A statement with a payment recorded on it, or of an earlier day, keeps
-- the rule it opened under: nothing settled is recomputed. An unpaid
-- statement of today or later moves to the new rule here, its lines and
-- its totals with it, so Start asks for the right amount at once.
-- Application: application/finance/statement.py.
-- Down: db/migrations/down/046_fee_per_passenger.sql.

INSERT INTO cooperative_policies
    (policy_key, policy_value, data_type, description)
VALUES
    ('fee_basis', 'fares', 'string',
     'How a route trip''s 15 % is counted: fares (each passenger''s fare) or full_van (seat capacity x full-route fare)');

ALTER TABLE remittances
    MODIFY COLUMN fee_basis ENUM('fares','full_van') NOT NULL DEFAULT 'fares';

-- Per statement, as Statements.recompute counts it: a voided trip counts
-- nothing, and a trip whose start waits for a review is held, not owed.
-- Worked out first, then written in one update: the statement's totals are
-- tied by a CHECK (terminal fees = 15 % + tickets + parking).
CREATE TEMPORARY TABLE moved_046 AS
SELECT r.remittance_id,
       COALESCE(SUM(IF(t.start_review_status <> 'pending',
                       ROUND(l.gross_fare * r.rate_pct / 100, 2), 0)), 0) AS owed,
       COALESCE(SUM(IF(t.start_review_status = 'pending',
                       ROUND(l.gross_fare * r.rate_pct / 100, 2), 0)), 0)
         + r.dcott_ticket_fee * (
           SELECT COUNT(*) FROM trips h
            WHERE h.van_id = r.van_id AND h.service_date = r.service_date
              AND h.status <> 'cancelled' AND h.start_review_status = 'pending') AS held
  FROM remittances r
  LEFT JOIN remittance_lines l ON l.remittance_id = r.remittance_id
       AND l.trip_id IN (SELECT trip_id FROM trips WHERE status <> 'cancelled')
  LEFT JOIN trips t ON t.trip_id = l.trip_id
 WHERE r.fee_basis = 'full_van' AND r.service_date >= CURDATE() AND r.settled_amount = 0
 GROUP BY r.remittance_id;

UPDATE remittance_lines l
  JOIN moved_046 m ON m.remittance_id = l.remittance_id
  JOIN remittances r ON r.remittance_id = l.remittance_id
   SET l.share_amount = ROUND(l.gross_fare * r.rate_pct / 100, 2);

UPDATE remittances r
  JOIN moved_046 m ON m.remittance_id = r.remittance_id
   SET r.fee_basis = 'fares',
       r.remittance_owed = m.owed,
       r.held_share = m.held,
       r.terminal_fees_owed = m.owed + r.dcott_fees + r.parking_fee,
       r.operator_share_owed = GREATEST(
           r.booked_income + r.walk_in_income - (m.owed + r.dcott_fees + r.parking_fee), 0);

DROP TEMPORARY TABLE moved_046;

INSERT INTO schema_migrations (version) VALUES ('046_fee_per_passenger');
