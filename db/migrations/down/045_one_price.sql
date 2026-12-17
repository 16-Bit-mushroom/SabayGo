-- Down for 045_one_price: fares by drop-off again. Seats reserved in the
-- meantime keep the fare on their booking.

DELETE FROM cooperative_policies WHERE policy_key = 'fare_rule';

DELETE FROM schema_migrations WHERE version = '045_one_price';
