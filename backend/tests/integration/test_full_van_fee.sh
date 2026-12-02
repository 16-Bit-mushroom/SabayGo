#!/usr/bin/env bash
# The 15 % on a full van (the owner's decision of 1 Dec 2026; migration 042).
#
#   ./tests/integration/test_full_van_fee.sh
#
# A2Z's 15 % is the dispatching fee of a full van, paid at the terminal
# before Start whether or not the van is full:
#
#   15 % of a route trip = rate x seat capacity x full-route fare
#
# On the fixture route Ecoland - Sta. Cruz - Digos the full-route fare is
# Digos's P110, so every trip owes 0.15 x 14 x 110 = P231.00, whoever
# boards. The DCOTT ticket (P75 a trip) and the parking (P50 a van a day)
# stay separate. A seat changes no fee: it is income on the statement,
# never a top-up that blocks, and no passenger line can be disputed. The
# per-fare rule ('fares') is test_terminal_fees.sh.
#
# Needs: ./db/reset-dev.sh --soon, and the backend running. Voids the two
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
reserve_paid() {  # TRIP ALIGHTING_STOP COUNT
  local i bid
  for i in $(seq 1 "$3"); do
    code POST /bookings/reserve \
      "{\"trip_id\":\"$1\",\"boarding_stop\":1,\"alighting_stop\":$2}" "$PT" >/dev/null
    bid=$(field booking_id)
    [ "$(code POST "/bookings/$bid/mark-paid" '{}' "$DT")" = "200" ] || return 1
  done
}
walk_in() { code POST /bookings/walk-in \
              "{\"trip_id\":\"$1\",\"boarding_stop\":1,\"alighting_stop\":$2}" "$DT"; }
new_trip() {  # MINUTES_FROM_NOW -> $TRIP_ID
  code POST /config/trips/special "{\"route_id\":\"$ROUTE\",
    \"departure_datetime\":\"$(date -d "+$1 minutes" '+%Y-%m-%dT%H:%M:00')\",
    \"trip_label\":\"Full van $STAMP\"}" "$OT" >/dev/null
  TRIP_ID=$(field trip_id)
}

curl -sf "${API%/api/v1}/health" >/dev/null || { echo "API not running"; exit 1; }

# ═══════════════════════════════════════════════ 0. setup
hdr "0. Accounts, the rule, and a trip"
OT=$(login manager@sabaygo.dev); CT=$(login cashier@sabaygo.dev)
[ -n "$OT" ] && [ -n "$CT" ] && ok "manager@ and cashier@ signed in" || { bad "login failed"; exit 1; }
code PUT /config/policies/fee_basis '{"policy_value":"full_van"}' "$OT" >/dev/null
code GET /config/policies "" "$OT" >/dev/null
is "$(python3 -c "import json;print({p['policy_key']:p['policy_value'] for p in json.load(open('/tmp/resp.json'))}['fee_basis'])")" \
   full_van "the setting is 'full_van'"
code POST /auth/register "{\"email\":\"fullvan${STAMP}@sabaygo.dev\",
  \"phone_number\":\"0900${STAMP: -7}\",\"password\":\"sabaygo123\",
  \"first_name\":\"Full\",\"last_name\":\"Van\"}" >/dev/null
PT=$(field access_token)
[ -n "$PT" ] && ok "a passenger registered" || { bad "register failed"; exit 1; }
is "$(code POST /trips/TRIP-DEMO-00000002/void '{"reason":"Fixture: frees XYZ-9876"}' "$OT")" 200 \
   "the fixture trip on XYZ-9876 is voided"
code POST /trips/TRIP-DEMO-00000001/void '{"reason":"Fixture: frees a Dispatcher"}' "$OT" >/dev/null

new_trip 25; TRIP=$TRIP_ID
[ -n "$TRIP" ] && ok "a departure on Ecoland - Digos in 25 min" || { bad "trip: $(cat /tmp/resp.json)"; exit 1; }
DAY=$(date -d "+25 minutes" +%F)
DT=""
for n in 3 2 4 5; do
  if [ "$(code PUT "/trips/$TRIP/assignment" \
        "{\"van_id\":\"$VAN\",\"dispatcher_id\":\"USER-DISPATCHER-000$n\"}" "$OT")" = "200" ]; then
    DT=$(login "dispatcher$n@sabaygo.dev"); DISP=$n; break
  fi
done
[ -n "$DT" ] && ok "$PLATE and dispatcher$DISP@ assigned" || { bad "no Dispatcher: $(cat /tmp/resp.json)"; exit 1; }

# ═══════════════════════════════════════════════ 1. owed before anyone boards
hdr "1. The 15 % of a full van, owed as soon as the trip has a van"
is "$(share "$TRIP" fee_basis)/$(field seat_capacity)/$(field full_route_fare)" full_van/14/110.00 \
   "the trip's statement is 'full_van': 14 seats at the full-route fare P110"
is "$(share "$TRIP" full_van_share)" 231.00 "its 15 % = 0.15 x 14 x 110.00 = P231.00, with nobody on the list"
is "$(share "$TRIP" amount_due)" 356.00 "due before Start: 231.00 + the P75 ticket + the day's P50 parking"
is "$(share "$TRIP" dcott_ticket_fee)/$(field parking_fee)" 75.00/50.00 \
   "the dialog's lines: this trip's P75 ticket, and the P50 parking on the van's first trip of the day"
is "$(stmt remittance_owed)/$(stmt dcott_fees)/$(stmt parking_fee)/$(stmt terminal_fees_owed)" \
   231.00/75.00/50.00/356.00 "the statement: 15 % P231.00, DCOTT P75.00, parking P50.00, fees P356.00"
is "$(code POST /trips/$TRIP/start "" "$CT")" 409 "Start is blocked until the fees are recorded"

# ═══════════════════════════════════════════════ 2. passengers are income, not fees
hdr "2. Passengers change the income, never the fee"
reserve_paid "$TRIP" 3 3 && ok "3 seats to Digos reserved and marked Paid (P110 each)" \
  || bad "a Digos seat: $(cat /tmp/resp.json)"
is "$(walk_in "$TRIP" 2)" 201 "a walk-in to Sta. Cruz, paid as it is listed"
WALK_FARE=$(lines "$TRIP" "[l['fare_per_passenger'] for l in L if l['income_group']=='walk_in'][0]")
is "$(stmt booked_income)" 330.00 "B = 3 x 110.00 = P330.00"
[ -n "$WALK_FARE" ] && ok "W = the Sta. Cruz fare, P$WALK_FARE" || bad "no walk-in line"
is "$(lines "$TRIP" "sorted(set(l['share_amount'] for l in L))")" "['0.00']" \
   "every fare line carries a share of P0.00: the 15 % is the trip's, not the passengers'"
is "$(share "$TRIP" amount_due)/$(field full_van_share)" 356.00/231.00 "still P356.00 due: the fee did not move"
WANT_OP=$(python3 -c "print(f'{max(330+float($WALK_FARE)-356, 0):.2f}')")
is "$(stmt operator_share_owed)" "$WANT_OP" "the operator's share = B + W - fees = P$WANT_OP"

LINE=$(lines "$TRIP" "L[0]['line_id']")
is "$(code POST /disputes "{\"subject\":\"fare_line\",\"line_id\":\"$LINE\",
      \"operator_statement\":\"That passenger never rode.\"}" "$DT")" 409 \
   "a fare line of a route trip cannot be disputed"
field detail | grep -q "fixed on a full van" && ok "and the reason says the 15 % is fixed on a full van" \
  || bad "dispute wording: $(field detail)"

# ═══════════════════════════════════════════════ 3. paid, started; a later seat is no top-up
hdr "3. Recorded, started; a seat added after the payment owes nothing"
is "$(pay "$TRIP" 356.00)" 200 "the Cashier records P356.00"
is "$(field payment_status)/$(field amount_due)" paid/0.00 "Paid, nothing due"
is "$(code POST /trips/$TRIP/start "" "$CT")" 200 "the Cashier taps Start"
is "$(walk_in "$TRIP" 3)" 201 "a walk-in to Digos after the payment"
is "$(lines "$TRIP" "[(l['is_top_up'], l['share_amount']) for l in L if l['is_top_up']]")" "[(True, '0.00')]" \
   "it is a top-up line in the record, with a share of P0.00"
is "$(share "$TRIP" payment_status)/$(field amount_due)" paid/0.00 \
   "the trip stays Paid and nothing is due: the full van was already paid for"
is "$(code POST /trips/$TRIP/depart "" "$DT")/$(code POST /trips/$TRIP/arrive "" "$DT")" 200/200 \
   "the van departs and arrives"
is "$(stmt terminal_fees_owed)/$(stmt status)" 356.00/settled "the fees stay P356.00, settled"

# ═══════════════════════════════════════════════ 4. the van's second trip
hdr "4. The van's second trip of the day: its own P231.00 and ticket, no second parking"
new_trip 300; TRIP2=$TRIP_ID
DAY2=$(date -d "+300 minutes" +%F)
is "$(code PUT "/trips/$TRIP2/assignment" \
      "{\"van_id\":\"$VAN\",\"dispatcher_id\":\"USER-DISPATCHER-000$DISP\"}" "$OT")" 200 \
   "$PLATE takes a second trip: its last trip is paid"
if [ "$DAY2" = "$DAY" ]; then
  is "$(share "$TRIP2" amount_due)" 306.00 "due: 231.00 + 75.00, the parking was paid this morning"
  is "$(share "$TRIP2" dcott_ticket_fee)/$(field parking_fee)" 75.00/0.00 \
     "its lines: its own P75 ticket and no parking, which sits on the first trip"
else
  is "$(share "$TRIP2" amount_due)" 356.00 "due: 231.00 + 75.00 + that day's parking (past midnight)"
  is "$(share "$TRIP2" dcott_ticket_fee)/$(field parking_fee)" 75.00/50.00 \
     "its lines: the P75 ticket and that day's P50 parking, as its first trip"
fi

# ═══════════════════════════════════════════════ 5. the setting
hdr "5. The rule is a setting, kept on each statement"
is "$(code PUT /config/policies/fee_basis '{"policy_value":"per_seat"}' "$OT")" 409 \
   "fee_basis takes only full_van or fares"
field detail | grep -q "must be one of" && ok "and says which values it takes" || bad "wording: $(field detail)"
is "$(code PUT /config/policies/fee_basis '{"policy_value":"fares"}' "$OT")" 200 "the office switches to 'fares'"
is "$(stmt fee_basis)" full_van "today's statement keeps the rule it opened under"
code PUT /config/policies/fee_basis '{"policy_value":"full_van"}' "$OT" >/dev/null

printf '\n%s passed, %s failed\n' "$PASS_N" "$FAIL_N"
[ "$FAIL_N" -eq 0 ]
