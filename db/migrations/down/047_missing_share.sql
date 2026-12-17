-- Down for 047_missing_share: the decisions and what they billed go. What
-- was already paid stays recorded on its statement.

ALTER TABLE remittances DROP CHECK chk_remittance_terminal_fees;

UPDATE remittances
   SET terminal_fees_owed = terminal_fees_owed - missing_share
 WHERE missing_share > 0;

ALTER TABLE remittances
    DROP COLUMN missing_share,
    ADD CONSTRAINT chk_remittance_terminal_fees
        CHECK (terminal_fees_owed = remittance_owed + dcott_fees + parking_fee);

DROP TABLE missing_shares;

DELETE FROM schema_migrations WHERE version = '047_missing_share';
