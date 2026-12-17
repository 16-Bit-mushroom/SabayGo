#!/usr/bin/env bash
# One price per route, and 15 % of each passenger's fare (A2Z's interview,
# 17 Dec 2026; migrations 045 and 046).
#
#   ./tests/integration/test_one_price.sh
#
# A passenger pays the route's full price -- the fare from its first stop to
# its last -- wherever they get off. On the fixture route Ecoland - Sta. Cruz -
# Digos that is Digos's P110 (the fare table has P70 to Sta. Cruz, unused).
# The rule is a setting, `fare_rule`: `by_drop_off` brings P70 back, and a seat
# already reserved keeps the fare it was reserved at.
#
# A2Z's 15 % is counted on the passengers: 5 paid seats owe
# 0.15 x 5 x 110 = P82.50, beside the P75 DCOTT ticket and the P50 parking.
#
# Needs: ./db/reset-dev.sh --soon, and the backend running. Voids the two
# fixture trips, so the trip is XYZ-9876's first of the day.
# fixture trips, so the trip is XYZ-9876's first of the day.
set -uo pipefail
cd "$(dirname "$0")/../.."

API="${SABAYGO_API:-http://127.0.0.1:8000/api/v1}"
ROUTE="ROUTE-ECO-DIG-0001"     # 1 Ecoland, 2 Sta. Cruz, 3 Digos (P110)
VAN="VAN-0002"; PLATE="XYZ-9876"
STAMP=$(date +%s)
PASS_N=0; FAIL_N=0

j() { python3 -c "import json,sys;d=json.load(sys.stdin);print(d$1)" 2>/dev/null; }
hdr() { printf '\n\033[1m%s\033[0m\n' "── $* ────────────────────────────────"; }
ok()  { printf '  \033[32mPASS\033[0m  %s\n' "$1"; PASS_N=$((PASS_N+1)); }
bad() { printf '  \033[31mFAIL\033[0m  %s\n' "$1"; FAIL_N=$((FAIL_N+1)); }
is()  { [ "$1" = "$2" ] && ok "$3" || bad "$3 (got '$1', wanted '$2')"; }

code() {
  local m=$1 p=$2 d=${3:-} t=${4:-}
  local args=(-s -o /tmp/resp.json -w "%{http_code}" -X "$m" "$API$p")
  [ -n "$t" ] && args+=(-H "Authorization: Bearer $t")
  [ -n "$d" ] && args+=(-H "Content-Type: application/json" -d "$d")
  curl "${args[@]}"
}
login() { code POST /auth/login "{\"email\":\"$1\",\"password\":\"sabaygo123\"}" >/dev/null
          j "['access_token']" < /tmp/resp.json; }
field() { j "['$1']" < /tmp/resp.json; }
stmt() {  # FIELD [DATE]: the van's statement for the day
  code GET "/statements?date=${2:-$DAY}" "" "$CT" >/dev/null
  python3 -c "import json;print({s['plate_number']:s for s in json.load(open('/tmp/resp.json'))}['$PLATE']['$1'])"
}
share() { code GET "/trips/$1/share" "" "$CT" >/dev/null; field "$2"; }
lines() {  # TRIP PYTHON_EXPR over the trip's lines, e.g. "len(L)"
  code GET "/trips/$1/share" "" "$CT" >/dev/null
  python3 -c "import json;L=json.load(open('/tmp/resp.json'))['lines'];print($2)"
}
pay() { code POST "/trips/$1/payment" "{\"amount\":\"$2\",\"reference\":\"OR-$RANDOM\"}" "$CT"; }
curl -sf "${API%/api/v1}/health" >/dev/null || { echo "API not running"; exit 1; }
new_trip() {  # DATE_EXPR [ROUTE] -> $TRIP_ID
  code POST /config/trips/special "{\"route_id\":\"${2:-$ROUTE}\",
    \"departure_datetime\":\"$(date -d "$1" '+%Y-%m-%dT%H:%M:00')\",
    \"trip_label\":\"One price $STAMP\"}" "$OT" >/dev/null
  TRIP_ID=$(field trip_id)
}
found() {  # TRIP ALIGHTING_STOP FIELD [DATE]: the trip as the passenger's search lists it
  code GET "/trips/search?boarding_stop=1&alighting_stop=$2&service_date=${4:-$DAY}" "" "$PT" >/dev/null
  python3 -c "import json;r=[t for t in json.load(open('/tmp/resp.json')) if t['trip_id']=='$1'];print(r[0]['$3'] if r else 'not listed')"
}
reserve() { code POST /bookings/reserve \
              "{\"trip_id\":\"$1\",\"boarding_stop\":1,\"alighting_stop\":$2}" "$PT"; }
walk_in() { code POST /bookings/walk-in \
              "{\"trip_id\":\"$1\",\"boarding_stop\":1,\"alighting_stop\":$2}" "$DT"; }
rule() { code PUT /config/policies/fare_rule "{\"policy_value\":\"$1\"}" "$OT"; }

# ═══════════════════════════════════════════════ 0. setup
hdr "0. Accounts, the rule, and a trip"
OT=$(login manager@sabaygo.dev); CT=$(login cashier@sabaygo.dev)
[ -n "$OT" ] && [ -n "$CT" ] && ok "manager@ and cashier@ signed in" || { bad "login failed"; exit 1; }
code GET /config/policies "" "$OT" >/dev/null
is "$(python3 -c "import json;p={p['policy_key']:p['policy_value'] for p in json.load(open('/tmp/resp.json'))};print(p['fare_rule'])")" \
   one_price "the setting ships as 'one_price'"
is "$(rule per_km)" 409 "fare_rule takes only one_price or by_drop_off"
code POST /auth/register "{\"email\":\"oneprice${STAMP}@sabaygo.dev\",
  \"phone_number\":\"0901${STAMP: -7}\",\"password\":\"sabaygo123\",
  \"first_name\":\"One\",\"last_name\":\"Price\"}" >/dev/null
PT=$(field access_token)
[ -n "$PT" ] && ok "a passenger registered" || { bad "register failed"; exit 1; }
code POST /trips/TRIP-DEMO-00000002/void '{"reason":"Fixture: frees XYZ-9876"}' "$OT" >/dev/null
code POST /trips/TRIP-DEMO-00000001/void '{"reason":"Fixture: frees a Dispatcher"}' "$OT" >/dev/null
new_trip "+25 minutes"; TRIP=$TRIP_ID; DAY=$(date -d "+25 minutes" +%F)
DT=""
for n in 3 2 4 5; do
  if [ "$(code PUT "/trips/$TRIP/assignment" \
        "{\"van_id\":\"$VAN\",\"dispatcher_id\":\"USER-DISPATCHER-000$n\"}" "$OT")" = "200" ]; then
    DT=$(login "dispatcher$n@sabaygo.dev"); break
  fi
done
[ -n "$DT" ] && ok "a departure on Ecoland - Digos in 25 min, $PLATE and a Dispatcher on it" \
  || { bad "no Dispatcher: $(cat /tmp/resp.json)"; exit 1; }

# ═══════════════════════════════════════════════ 1. the price, everywhere it is read
hdr "1. One price, wherever they get off"
is "$(found "$TRIP" 3 fare_amount)" 110.00 "the search quotes P110 to Digos, the last stop"
is "$(found "$TRIP" 2 fare_amount)" 110.00 "and the same P110 to Sta. Cruz on the way"
is "$(found "$TRIP" 2 one_price)" True "and says it is the route's one price"
is "$(found "$TRIP" 4 fare_amount)" "not listed" "a stop the route does not reach is not listed"
is "$(code GET "/trips/$TRIP/fares" "" "$DT")" 200 "the Dispatcher's walk-in screen reads the fares"
is "$(python3 -c "import json;print(sorted({f['fare_amount'] for f in json.load(open('/tmp/resp.json'))}))")" "['110.00']" \
   "every pair on it is P110.00"
is "$(reserve "$TRIP" 2)/$(field fare_amount)" 201/110.00 "a seat to Sta. Cruz is reserved at P110"
FIRST=$(field booking_id)
code GET "/bookings/$FIRST" "" "$PT" >/dev/null
is "$(field fare_amount)/$(field one_price)" 110.00/True "the reservation says so too"
is "$(walk_in "$TRIP" 2)/$(field fare_amount)" 201/110.00 "a walk-in to Sta. Cruz pays P110"
is "$(reserve "$TRIP" 4)" 404 "no seat past the last stop"

# ═══════════════════════════════════════════════ 2. the earlier rule stays available
hdr "2. 'by_drop_off' brings the fare table back; a reserved seat keeps its fare"
is "$(rule by_drop_off)" 200 "the Terminal Manager switches to by_drop_off"
is "$(found "$TRIP" 2 fare_amount)/$(found "$TRIP" 2 one_price)" 70.00/False "Sta. Cruz is P70 again"
is "$(reserve "$TRIP" 2)/$(field fare_amount)" 201/70.00 "and a new seat is reserved at P70"
SECOND=$(field booking_id)
code GET "/bookings/$FIRST" "" "$PT" >/dev/null
is "$(field fare_amount)" 110.00 "the seat reserved earlier keeps its P110"
is "$(rule one_price)" 200 "back to one_price"
code GET "/bookings/$SECOND" "" "$PT" >/dev/null
is "$(field fare_amount)/$(field one_price)" 70.00/False "the P70 seat keeps its fare and is not called one price"
is "$(code POST "/bookings/$SECOND/cancel" "" "$PT")" 200 "it is cancelled, to leave five passengers below"

# ═══════════════════════════════════════════════ 3. a new price, from a day
hdr "3. A new price takes effect on its day, for every drop-off"
NEXT=$(date -d "tomorrow" +%F)
is "$(code POST /config/fares "{\"route_id\":\"$ROUTE\",\"fares\":[{\"from_stop_sequence\":1,
      \"to_stop_sequence\":3,\"fare_amount\":\"150.00\",\"effective_from\":\"$NEXT\"}]}" "$OT")" 201 \
   "the Terminal Manager sets P150 from tomorrow: one amount"
new_trip "tomorrow 10:00"; LATER=$TRIP_ID
is "$(found "$LATER" 2 fare_amount "$NEXT")/$(found "$LATER" 3 fare_amount "$NEXT")" 150.00/150.00 \
   "tomorrow's trip is P150 to Sta. Cruz and to Digos"
[ "$DAY" = "$NEXT" ] || is "$(found "$TRIP" 2 fare_amount)" 110.00 "today's trip keeps P110"

# ═══════════════════════════════════════════════ 4. 15 % of the passengers
hdr "4. 5 passengers: the van owes 15 % of 5 fares"
is "$(share "$TRIP" fee_basis)" fares "the trip's statement counts the 15 % on each passenger's fare"
is "$(code POST "/bookings/$FIRST/mark-paid" '{}' "$DT")" 200 "the reserved seat is marked Paid"
for s in 2 3 3; do walk_in "$TRIP" $s >/dev/null; done
is "$(lines "$TRIP" "sum(l['passenger_count'] for l in L)")" 5 "5 passengers on the list: 3 to Sta. Cruz, 2 to Digos"
is "$(stmt booked_income)/$(stmt walk_in_income)" 110.00/440.00 "income: booked P110, walk-in P440"
is "$(stmt remittance_owed)" 82.50 "15 % = 0.15 x 5 x 110 = P82.50, not a full van's P231"
is "$(stmt terminal_fees_owed)" 207.50 "with the P75 ticket and the P50 parking: P207.50"
is "$(stmt operator_share_owed)" 342.50 "the operator's share = 550.00 - 207.50 = P342.50"
is "$(pay "$TRIP" 207.50)/$(field payment_status)" 200/paid "the Cashier records P207.50"
is "$(code POST "/trips/$TRIP/start" "" "$CT")" 200 "and the trip starts"
is "$(walk_in "$TRIP" 2)" 201 "one more walk-in before the van leaves"
is "$(share "$TRIP" payment_status)/$(field amount_due)" unpaid/16.50 "adds its own 15 %, P16.50, still to hand over"

# ═══════════════════════════════════════════════ 5. a route without a price
hdr "5. A route with no price cannot be booked"
code GET /config/terminals "" "$OT" >/dev/null
STOPS=$(python3 -c "import json;t=[x['terminal_id'] for x in json.load(open('/tmp/resp.json'))][:3];print(json.dumps([{'stop_sequence':n+1,'terminal_id':i,'offset_minutes':n*40} for n,i in enumerate(t)]))")
code POST /config/routes "{\"route_code\":\"NP$STAMP\",\"route_name\":\"No price $STAMP\",\"stops\":$STOPS}" "$OT" >/dev/null
BARE=$(field route_id)
[ -n "$BARE" ] && ok "a new route of three stops" || bad "route: $(cat /tmp/resp.json)"
code POST /config/fares "{\"route_id\":\"$BARE\",\"fares\":[{\"from_stop_sequence\":1,\"to_stop_sequence\":2,\"fare_amount\":\"40.00\"}]}" "$OT" >/dev/null
new_trip "tomorrow 11:00" "$BARE"
is "$(found "$TRIP_ID" 2 fare_amount "$NEXT")" "not listed" \
   "a fare to its middle stop alone is no price: the trip is not listed"
is "$(reserve "$TRIP_ID" 2)" 404 "and a seat on it is refused"

printf '\n\033[1m%s\033[0m\n' "── one price, 15 % per passenger: $PASS_N passed, $FAIL_N failed"
[ "$FAIL_N" -eq 0 ]
