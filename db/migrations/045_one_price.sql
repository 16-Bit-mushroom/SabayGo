-- 045_one_price: every passenger pays the route's full price.
--
-- A2Z's interview (17 Dec 2026): a route has one price. A passenger on a
-- Cotabato van who gets off at Kidapawan pays the Cotabato price. Until
-- now the fare was that of the passenger's own drop-off, as A2Z's paper
-- trip ticket No. 0012223 charged it; the two disagree, so the rule is a
-- cooperative setting and the earlier one stays available:
--
--   one_price     the fare from the route's first stop to its last, for
--                 every drop-off;
--   by_drop_off   the fare of the passenger's own pair of stops.
--
-- No fare row is touched: the fares by drop-off stay on record, unused
-- under 'one_price'. A seat already reserved keeps the fare on its
-- booking. Application: infrastructure/repositories/fare_repository.py.
-- Down: db/migrations/down/045_one_price.sql.

INSERT INTO cooperative_policies
    (policy_key, policy_value, data_type, description)
VALUES
    ('fare_rule', 'one_price', 'string',
     'What a passenger pays: one_price (the route''s full price, wherever they get off) or by_drop_off (the fare to their own stop)');

INSERT INTO schema_migrations (version) VALUES ('045_one_price');
