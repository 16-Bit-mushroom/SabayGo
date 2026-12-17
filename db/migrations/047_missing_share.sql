-- 047_missing_share: the 15 % of passengers the camera saw and the list
-- does not have.
--
-- A2Z's interview (17 Dec 2026): what is remitted has to match the camera,
-- so that the office can check each trip for itself. The server counts,
-- for each trip, the people the door camera saw who are not on the paid
-- list, and what their 15 % comes to (application/edge/missing_share.py).
-- It is shown, never charged: the camera can miscount. The Terminal
-- Manager decides once the trip has arrived, one row per trip:
--
--   billed    the amount joins the van's terminal fees;
--   cleared   nothing is charged, with a written reason.
--
-- The count, the fare and the rate are kept as they were decided on.
-- remittances.missing_share adds up the billed amounts of the van's day,
-- beside the 15 % of the list, so the two never mix.
-- Down: db/migrations/down/047_missing_share.sql.

CREATE TABLE missing_shares (
    missing_share_id    CHAR(36)          NOT NULL,
    trip_id             CHAR(36)          NOT NULL,
    remittance_id       CHAR(36)          NOT NULL,
    decision            ENUM('billed','cleared') NOT NULL,
    passenger_count     SMALLINT UNSIGNED NOT NULL,
    fare_per_passenger  DECIMAL(10,2)     NOT NULL,
    rate_pct            DECIMAL(5,2)      NOT NULL,
    amount              DECIMAL(10,2)     NOT NULL,
    reason              VARCHAR(255)      NULL,
    decided_by          CHAR(36)          NOT NULL,
    decided_at          DATETIME(6)       NOT NULL,
    PRIMARY KEY (missing_share_id),
    UNIQUE KEY uq_missing_share_trip (trip_id),
    KEY idx_missing_share_statement (remittance_id, decision),
    CONSTRAINT fk_missing_share_trip
        FOREIGN KEY (trip_id) REFERENCES trips (trip_id),
    CONSTRAINT fk_missing_share_statement
        FOREIGN KEY (remittance_id) REFERENCES remittances (remittance_id),
    CONSTRAINT fk_missing_share_decided_by
        FOREIGN KEY (decided_by) REFERENCES users (user_id),
    CONSTRAINT chk_missing_share_amounts
        CHECK (passenger_count > 0 AND fare_per_passenger > 0 AND amount > 0),
    CONSTRAINT chk_missing_share_reason
        CHECK (decision = 'billed' OR reason IS NOT NULL)
) ENGINE=InnoDB;

ALTER TABLE remittances
    ADD COLUMN missing_share DECIMAL(12,2) NOT NULL DEFAULT 0.00 AFTER parking_fee,
    DROP CHECK chk_remittance_terminal_fees;

ALTER TABLE remittances
    ADD CONSTRAINT chk_remittance_terminal_fees
        CHECK (missing_share >= 0
               AND terminal_fees_owed = remittance_owed + dcott_fees + parking_fee + missing_share);

INSERT INTO schema_migrations (version) VALUES ('047_missing_share');
