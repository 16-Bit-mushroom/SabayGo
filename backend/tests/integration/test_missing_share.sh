#!/usr/bin/env bash
# The missing 15 %: people the camera saw who are not on the paid list
# (A2Z's interview, 17 Dec 2026; migration 047, edge/missing_share.py).
#
#   ./tests/integration/test_missing_share.sh
#
# One trip on Ecoland - Digos - Kidapawan - Cotabato (one price, P500, so
# one passenger's 15 % is P75), three hours long and uploaded late. Paid:
# 2 to Digos, 1 to Cotabato. The camera sees:
#
#   at the terminal   the Dispatcher, the 3 paid, 1 explained, 1 nobody listed
#   on the road       1 picked up between stops                      missing
#   a rest stop       3 step out, 3 come back ten minutes later       nobody
#   another stop      1 steps out; 35 minutes later 1 boards there    missing
#   Digos             3 get off (2 live there), 2 board: 1 is new     missing
#
# 1 at the departure + 3 on the road = 4 people, P300, which the Terminal
# Manager bills or clears. A trip with no camera is "not known", never 0.
#
# Needs: ./db/reset-dev.sh --soon, and the backend running.
set -uo pipefail
cd "$(dirname "$0")/../.."

API="${SABAYGO_API:-http://127.0.0.1:8000/api/v1}"
BACKEND="$(cd "$(dirname "$0")/../.." && pwd)"
TRIP=TRIP-DEMO-00000001
STAMP=$(date +%s)
P=0; F=0
j() { python3 -c "import json,sys;d=json.load(sys.stdin);print(d$1)" 2>/dev/null; }
hdr() { printf '\n\033[1m── %s ─────────────────────\033[0m\n' "$1"; }
ok()  { printf '  \033[32mPASS\033[0m  %s\n' "$1"; P=$((P+1)); }
bad() { printf '  \033[31mFAIL\033[0m  %s\n' "$1"; F=$((F+1)); }
is()  { [ "$1" = "$2" ] && ok "$3" || bad "$3 (got $1)"; }
field() { j "['$1']" < /tmp/dc.json; }
code() {
  local m=$1 p=$2 d=${3:-} t=${4:-}
  local a=(-s -o /tmp/dc.json -w "%{http_code}" -X "$m" "$API$p")
  [ -n "$t" ] && a+=(-H "Authorization: Bearer $t")
  [ -n "$d" ] && a+=(-H "Content-Type: application/json" -d "$d")
  curl "${a[@]}"
}
edge() {
  local a=(-s -o /tmp/dc.json -w "%{http_code}" -X "$1" "$API$2" -H "X-Device-Token: $TOK")
  [ -n "${3:-}" ] && a+=(-H "Content-Type: application/json" -d "$3")
  curl "${a[@]}"
}
login() {
  code POST /auth/login "{\"email\":\"$1@sabaygo.dev\",\"password\":\"sabaygo123\"}" >/dev/null
  field access_token
}
uuid() { python3 -c "import uuid;print(uuid.uuid4())"; }
# board ID OFFSET_S [alight]: one door event, OFFSET seconds from now
sql() {
  (cd "$BACKEND" && venv/bin/python -c "
import asyncio, sys
from sqlalchemy import text
from app.core.db import engine
async def m():
    async with engine.begin() as c:
        r = await c.execute(text(sys.argv[1]))
        if r.returns_rows:
            for row in r: print(row[0])
    await engine.dispose()
asyncio.run(m())" "$1")
}
# doors TYPE COUNT MINUTES_AGO [LAT LON]: COUNT door events, a second apart
doors() {
  edge POST /edge/events "$(python3 -c "
import datetime as d, json, sys, uuid
t, n, ago = sys.argv[1], int(sys.argv[2]), float(sys.argv[3])
at = [{'latitude': float(sys.argv[4]), 'longitude': float(sys.argv[5])}] if len(sys.argv) > 5 else [{}]
print(json.dumps({'events': [{'event_id': str(uuid.uuid4()), 'event_type': t,
  'event_at': (d.datetime.now() - d.timedelta(minutes=ago, seconds=-i)).isoformat(), **at[0]} for i in range(n)]}))" "$@")"
}
beats() {  # beats FROM_MIN TO_MIN: a report every 100 s, camera and GPS fine
  edge POST /edge/heartbeats "$(python3 -c "
import datetime as d, json, sys
a, b = float(sys.argv[1]) * 60, float(sys.argv[2]) * 60
out, s = [], a
while s >= b:
    out.append({'recorded_at': (d.datetime.now() - d.timedelta(seconds=s)).isoformat(), 'camera_ok': True, 'gps_ok': True}); s -= 100
print(json.dumps({'reports': out}))" "$1" "$2")"
}
audit() {  # audit TRIP EXPR: EXPR on the trip's missing 15 % (m) and its row (t), or NONE
  code GET "/boarding-audit?date=$DAY" "" "$OT" >/dev/null
  python3 -c "
import json, sys
t = next((x for x in json.load(open('/tmp/dc.json')) if x['trip_id'] == '$1'), None)
m = t and t['missing']
print('NONE' if t is None else eval(sys.argv[1]))" "$2"
}
stmt() {  # PLATE FIELD
  code GET "/statements?date=$DAY" "" "$CT" >/dev/null
  python3 -c "import json;print({s['plate_number']:s for s in json.load(open('/tmp/dc.json'))}['$1']['$2'])"
}
roads() {  # TOKEN TRIP: its road alerts, one message per line
  code GET "/notifications?limit=100" "" "$1" >/dev/null
  python3 -c "
import json
ids = set('''$(sql "SELECT event_id FROM passenger_events WHERE trip_id = '$2'")'''.split())
[print(n['message']) for n in json.load(open('/tmp/dc.json'))['items'] if n['type'] == 'road_pickup' and n['related_entity_id'] in ids]"
}
decide() { code POST /trips/$1/missing-share "$2" "${3:-$OT}"; }
walk_in() { code POST /bookings/walk-in "{\"trip_id\":\"$1\",\"boarding_stop\":1,\"alighting_stop\":$2}" "$3"; }
pay_due() {  # TRIP: the Cashier records what is due
  code GET "/trips/$1/share" "" "$CT" >/dev/null
  code POST "/trips/$1/payment" "{\"amount\":\"$(field amount_due)\",\"reference\":\"OR-$RANDOM\"}" "$CT"
}

# ═══════════════════════════════════════════════ 0. setup
hdr "0. A trip with 3 paid and a camera"
OT=$(login manager); CT=$(login cashier); DT=$(login dispatcher)
[ -n "$OT" ] && [ -n "$CT" ] && [ -n "$DT" ] && ok "signed in" || { bad "login"; exit 1; }
# The second fixture trip goes to another Dispatcher, so that the van's
# next trip below is refused for its balance alone.
code PUT /trips/TRIP-DEMO-00000002/assignment '{"van_id":"VAN-0002","dispatcher_id":"USER-DISPATCHER-0003"}' "$OT" >/dev/null
DAY=$(sql "SELECT service_date FROM trips WHERE trip_id = '$TRIP'")
PLATE=$(sql "SELECT plate_number FROM vans WHERE van_id = 'VAN-0001'")
code POST /devices '{"device_model":"missing share phone"}' "$OT" >/dev/null
PHONE=$(field device_id); TOK=$(field device_token)
is "$(code POST /devices/$PHONE/checkout "{\"trip_id\":\"$TRIP\"}" "$CT")" 200 "the phone goes out with the trip's van"
sql "UPDATE device_checkouts SET checked_out_at = NOW() - INTERVAL 300 MINUTE WHERE device_id = '$PHONE'"
is "$(code GET /devices "" "$OT" >/dev/null; python3 -c "import json;print(next(d for d in json.load(open('/tmp/dc.json')) if d['device_id']=='$PHONE')['counting_for']['route_name'])")" \
   "Ecoland - Cotabato City" "the office sees the camera named after its trip's route"
is "$(edge GET /edge/session)/$(field route_name)" "200/Ecoland - Cotabato City" "and so does the phone"
for s in 2 2 4; do walk_in $TRIP $s "$DT" >/dev/null; done
code GET "/trips/$TRIP/share" "" "$CT" >/dev/null
is "$(field amount_due)" 350.00 "3 paid at P500: 15 % P225 + P75 + P50 = P350"
is "$(pay_due $TRIP)" 200 "the Cashier records it"
beats 240 0 >/dev/null
is "$(code POST /trips/$TRIP/start "" "$CT")/$(sql "SELECT audit_status FROM trips WHERE trip_id='$TRIP'")" 200/audited "started, with a live camera"
code PUT /trips/$TRIP/crew '{"aboard":true}' "$DT" >/dev/null
doors board 5 175 >/dev/null
code GET /trips/$TRIP/door-check "" "$DT" >/dev/null
is "$(field aboard)/$(field listed)/$(field excess)" 4/3/1 "the Dispatcher and 4 more board: 1 is not on the list"
EXTRA=$(python3 -c "import json;print(next(u['event_id'] for u in json.load(open('/tmp/dc.json'))['unlisted'] if u['resolution_status']=='pending'))")
is "$(code POST /door-events/$EXTRA/explain '{"note":"A baby on her mother'"'"'s lap"}' "$DT")" 200 "the Dispatcher explains that one"
is "$(code POST /trips/$TRIP/depart "" "$DT")" 200 "the van departs"
sql "UPDATE trips SET started_at = NOW() - INTERVAL 180 MINUTE, departed_at = NOW() - INTERVAL 170 MINUTE WHERE trip_id = '$TRIP'"
is "$(audit $TRIP "(m['watched'], m['people'], m['listed_passengers'], m['listed_share'])")" "('all', 0, 3, '225.00')" \
   "Boarding Audit lists the trip: 3 on the list, P225.00, nobody missing"

# ═══════════════════════════════════════════════ 1. the camera's count
hdr "1. What the camera saw, uploaded late"
doors board 1 172 >/dev/null
is "$(audit $TRIP "(m['at_departure'], m['on_the_road'], m['explained'])")" "(1, 0, 1)" \
   "a boarding from before the van left: 1 more than listed; the explained one is not counted"
doors board 1 150 6.90 125.47 >/dev/null
is "$(audit $TRIP "m['on_the_road']")" 1 "one picked up between Ecoland and Digos"
doors alight 3 130 6.85 125.43 >/dev/null; doors board 3 120 6.8505 125.4302 >/dev/null
is "$(audit $TRIP "m['on_the_road']")" 1 "a rest stop: 3 step out and 3 come back, nobody is missing"
doors alight 1 115 6.82 125.41 >/dev/null; doors board 1 80 6.82 125.41 >/dev/null
is "$(audit $TRIP "m['on_the_road']")" 2 "one boards where another got off 35 minutes before: too long to be the same person"
doors alight 3 60 6.7495 125.3572 >/dev/null; doors board 2 58 6.7495 125.3572 >/dev/null
is "$(audit $TRIP "m['on_the_road']")" 3 "at Digos 3 get off, 2 of them for good, and 2 board: 1 is new"
is "$(audit $TRIP "(m['people'], m['fare'], m['amount'])")" "(4, '500.00', '300.00')" "4 people missing x P500 x 15 % = P300.00"
is "$(roads "$OT" $TRIP | wc -l)" 3 "the Terminal Manager was alerted for the 3 road pickups, not for those coming back"
roads "$OT" $TRIP | grep -q "Not on the passenger list: ₱75.00 of A2Z's 15 % is missing" \
  && ok "each says what is missing: P75.00" || bad "alert: $(roads "$OT" $TRIP | head -n 1)"
is "$(roads "$CT" $TRIP | wc -l)/$(roads "$DT" $TRIP | wc -l)" 0/0 "nobody else was told: not the Cashier, not the Dispatcher"
is "$(stmt "$PLATE" missing_share)/$(stmt "$PLATE" amount_due)" 0.00/0.00 "and the camera charged nothing"

# ═══════════════════════════════════════════════ 2. the decision
hdr "2. The Terminal Manager decides, after the trip"
is "$(decide $TRIP '{"bill":true}')" 409 "not while the van is on the road"
doors alight 5 10 7.2217 124.2467 >/dev/null
is "$(sql "SELECT status FROM trips WHERE trip_id = '$TRIP'")" completed "everyone gets off: the trip has arrived"
is "$(audit $TRIP "(m['watched'], m['can_decide'], m['payment_status'])")" "('all', True, 'paid')" "the camera watched all of it; it waits for a decision"
is "$(decide $TRIP '{"bill":true}' "$CT")/$(decide $TRIP '{"bill":true}' "$DT")" 403/403 "not the Cashier's to decide, nor the Dispatcher's"
is "$(decide $TRIP '{"bill":false}')" 409 "clearing it needs a reason"
BEFORE=$(stmt "$PLATE" operator_share_owed)
is "$(decide $TRIP '{"bill":true}')/$(field decision)/$(field decided_amount)" 200/billed/300.00 "billed: P300.00"
is "$(stmt "$PLATE" missing_share)/$(stmt "$PLATE" terminal_fees_owed)/$(stmt "$PLATE" amount_due)" 300.00/650.00/300.00 \
   "on the van's statement: P350 + P300 = P650, P300 still to pay"
is "$(stmt "$PLATE" remittance_owed)" 225.00 "beside the 15 % of the list, which stays P225"
is "$(stmt "$PLATE" operator_share_owed)" "$BEFORE" "the operator's share is not cut: that cash was never on the list (P$BEFORE)"
is "$(decide $TRIP '{"bill":false,"reason":"changed my mind"}')" 409 "one decision per trip"
doors board 1 40 6.90 125.40 >/dev/null
is "$(audit $TRIP "(m['decision'], m['decided_people'], m['decided_amount'])")" "('billed', 4, '300.00')" "a later upload does not change it"
code POST /config/trips/special "{\"route_id\":\"ROUTE-ECO-DIG-0001\",\"departure_datetime\":\"$(date -d '+3 hours' '+%Y-%m-%dT%H:%M:00')\"}" "$OT" >/dev/null
NEXT=$(field trip_id)
give() { code PUT /trips/$NEXT/assignment '{"van_id":"VAN-0001","dispatcher_id":"USER-DISPATCHER-0001"}' "$OT"; }
is "$(give)" 409 "the van gets no next trip until it is paid"
field detail | grep -q "still owes ₱300.00" && ok "told why: it still owes P300.00" || bad "reason: $(field detail)"
RID=$(stmt "$PLATE" remittance_id)
is "$(code POST /statements/$RID/payments '{"amount":"300.00","reference":"OR-MISSING"}' "$CT")/$(field status)" 200/settled "the Cashier records P300: settled"
is "$(give)" 200 "and the van takes its next trip"

# ═══════════════════════════════════════════════ 3. no camera
hdr "3. A trip with no camera: not known, never zero"
T2=TRIP-DEMO-00000002; P2=$(sql "SELECT plate_number FROM vans WHERE van_id = 'VAN-0002'")
D3=$(login dispatcher3)
walk_in $T2 4 "$D3" >/dev/null; pay_due $T2 >/dev/null
is "$(code POST /trips/$T2/start "" "$CT")/$(code POST /trips/$T2/depart "" "$D3")/$(code POST /trips/$T2/arrive "" "$D3")" 200/200/200 "$P2 runs with nobody watching"
is "$(audit $T2 "(m['watched'], m['people'], m['amount'], m['can_decide'])")" "('none', None, None, False)" "what is missing is not known"
is "$(audit $T2 "(m['listed_passengers'], m['listed_share'])")" "(1, '75.00')" "its list is still shown: 1 passenger, P75.00"
is "$(decide $T2 '{"bill":true}')" 409 "and there is nothing to bill"
sql "UPDATE remittances SET fee_basis = 'full_van' WHERE van_id = 'VAN-0002' AND service_date = '$DAY'"
is "$(audit $T2 "m")" NONE "a trip paid on a full van has no missing 15 %"
sql "UPDATE remittances SET fee_basis = 'fares' WHERE van_id = 'VAN-0002' AND service_date = '$DAY'"

# ═══════════════════════════════════════════════ 4. cleared
hdr "4. Cleared with a reason: nothing is charged"
code POST /devices/$PHONE/return '{}' "$CT" >/dev/null
code POST /config/trips/special "{\"route_id\":\"ROUTE-ECO-DIG-0001\",\"departure_datetime\":\"$(date -d '+10 minutes' '+%Y-%m-%dT%H:%M:00')\"}" "$OT" >/dev/null
T3=$(field trip_id)
code PUT /trips/$T3/assignment '{"van_id":"VAN-0002","dispatcher_id":"USER-DISPATCHER-0003"}' "$OT" >/dev/null
code POST /devices/$PHONE/checkout "{\"trip_id\":\"$T3\"}" "$CT" >/dev/null
is "$(edge GET /edge/session)/$(field route_name)" "200/Ecoland - Digos City" "the same phone on another route: the camera takes its name"
beats 0 0 >/dev/null; pay_due $T3 >/dev/null
is "$(code POST /trips/$T3/start "" "$CT")/$(code POST /trips/$T3/depart "" "$D3")" 200/200 "a second trip of $P2, empty"
doors board 1 -0.05 6.90 125.47 >/dev/null; doors alight 1 -0.1 6.75 125.36 >/dev/null
is "$(audit $T3 "(m['people'], m['amount'], m['can_decide'])")" "(1, '16.50', True)" "1 picked up on the road: P16.50 missing"
is "$(decide $T3 '{"bill":false,"reason":"The operator'"'"'s own child"}')/$(field decision)/$(field reason)" "200/cleared/The operator's own child" \
   "the Terminal Manager clears it, with the reason"
is "$(stmt "$P2" missing_share)/$(stmt "$P2" amount_due)" 0.00/0.00 "nothing is added to the van"

code POST /devices/$PHONE/return '{}' "$CT" >/dev/null
printf '\n%d passed, %d failed\n' "$P" "$F"
[ "$F" -eq 0 ]
