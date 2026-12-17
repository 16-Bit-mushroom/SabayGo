#!/usr/bin/env bash
# The waiting limit (A2Z's interview, 17 Dec 2026; migration 048,
# application/operations/waiting.py).
#
#   ./tests/integration/test_waiting_limit.sh
#
# A van waits 2 h 30 at most and the trip's own time is the end of it:
# loading opens 150 minutes before, the van may start early once all 14
# seats are PAID (a reserved, unpaid one keeps it waiting), and a van still
# at the terminal at its trip time is alerted once, "Must leave now".
#
# Needs: ./db/reset-dev.sh --soon, and the backend running. Voids the two
# fixture trips.
set -uo pipefail
cd "$(dirname "$0")/../.."

API="${SABAYGO_API:-http://127.0.0.1:8000/api/v1}"
BACKEND="$PWD"
ROUTE="ROUTE-ECO-DIG-0001"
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
sweep() {  # the job the server runs every 60 s
  (cd "$BACKEND" && venv/bin/python -c "
import asyncio
from app.core.db import SessionFactory
from app.application.operations.waiting import alert_vans_past_their_time
asyncio.run(alert_vans_past_their_time(SessionFactory))" 2>/dev/null)
}
new_trip() {  # MINUTES_FROM_NOW [VAN DISPATCHER] -> $TRIP_ID
  code POST /config/trips/special "{\"route_id\":\"$ROUTE\",
    \"departure_datetime\":\"$(date -d "+$1 minutes" '+%Y-%m-%dT%H:%M:00')\"}" "$OT" >/dev/null
  TRIP_ID=$(field trip_id)
  [ -z "${2:-}" ] || code PUT "/trips/$TRIP_ID/assignment" "{\"van_id\":\"$2\",\"dispatcher_id\":\"$3\"}" "$OT" >/dev/null
}
walk_ins() {  # TRIP COUNT TOKEN
  local i; for i in $(seq 1 "$2"); do
    code POST /bookings/walk-in "{\"trip_id\":\"$1\",\"boarding_stop\":1,\"alighting_stop\":3}" "$3" >/dev/null
  done
}
board() {  # TRIP EXPR over its row (t) on the Trips page; minutes(x) = minutes before the trip time
  code GET "/config/trips?date=$(sql "SELECT service_date FROM trips WHERE trip_id = '$1'")" "" "$CT" >/dev/null
  python3 -c "
import datetime as d, json, sys
t = next(x for x in json.load(open('/tmp/dc.json')) if x['trip_id'] == '$1')
at = lambda k: d.datetime.fromisoformat(t[k])
minutes = lambda k: int((at('departure_datetime') - at(k)).total_seconds() // 60)
print(eval(sys.argv[1]))" "$2"
}
start() { code POST "/trips/$1/start" "" "$CT"; }
told() {  # TOKEN TRIP: its "must leave" alerts
  code GET "/notifications?limit=100" "" "$1" >/dev/null
  python3 -c "import json;[print(n['title'], '|', n['message']) for n in json.load(open('/tmp/dc.json'))['items'] if n['type']=='must_leave' and n['related_entity_id']=='$2']"
}

# ═══════════════════════════════════════════════ 0. setup
hdr "0. Accounts and the setting"
OT=$(login manager); CT=$(login cashier); DT=$(login dispatcher3)
[ -n "$OT" ] && [ -n "$CT" ] && [ -n "$DT" ] && ok "signed in" || { bad "login"; exit 1; }
code GET /config/policies "" "$OT" >/dev/null
is "$(python3 -c "import json;print({p['policy_key']:p['policy_value'] for p in json.load(open('/tmp/dc.json'))}['max_wait_minutes'])")" 150 \
   "the limit ships as 150 minutes, 2 h 30"
is "$(code PUT /config/policies/max_wait_minutes '{"policy_value":"0"}' "$OT")" 409 "and cannot be 0"
for t in TRIP-DEMO-00000001 TRIP-DEMO-00000002; do code POST /trips/$t/void '{"reason":"Fixture: frees the vans"}' "$OT" >/dev/null; done
PT=$(curl -s -X POST "$API/auth/register" -H "Content-Type: application/json" \
  -d "{\"email\":\"wait${STAMP}@sabaygo.dev\",\"phone_number\":\"0917${STAMP: -7}\",\"password\":\"sabaygo123\",\"first_name\":\"Wait\",\"last_name\":\"Limit\"}" | j "['access_token']")

# ═══════════════════════════════════════════════ 1. leaving early when full
hdr "1. A trip in 90 minutes: early only when every seat is paid"
new_trip 90 VAN-0002 USER-DISPATCHER-0003; T=$TRIP_ID
is "$(board $T "(minutes('loading_opens_at'), minutes('start_opens_at'), t['paid'])")" "(150, 30, 0)" \
   "loading opens 150 minutes before the trip time, Start 30"
walk_ins $T 13 "$DT"
is "$(board $T "(minutes('start_opens_at'), t['paid'], t['booked'])")" "(30, 13, 13)" "13 paid: Start still opens 30 minutes before"
is "$(start $T)" 409 "and is refused now"
field detail | grep -q "or earlier once all 14 seats are paid: 13 are now" && ok "told why: all 14 have to be paid, 13 are" || bad "reason: $(field detail)"
code POST /bookings/reserve "{\"trip_id\":\"$T\",\"boarding_stop\":1,\"alighting_stop\":3}" "$PT" >/dev/null
BID=$(field booking_id)
is "$(board $T "(t['booked'], t['paid'])")/$(start $T)" "(14, 13)/409" "a passenger reserves the 14th but has not paid: the van waits for them"
is "$(code POST /bookings/$BID/mark-paid '{}' "$DT")" 200 "they arrive and pay"
is "$(board $T "(minutes('start_opens_at'), t['paid'])")" "(150, 14)" "14 paid: Start is open now"
code GET /trips/assigned "" "$DT" >/dev/null
is "$(python3 -c "import json;t=next(x for x in json.load(open('/tmp/dc.json')) if x['trip_id']=='$T');print(t['paid'], t['seat_capacity'], t['loading_opens_at'] is not None)")" "14 14 True" \
   "the Dispatcher's app knows it too"
is "$(start $T)" 409 "the terminal fees still come first"
code GET "/trips/$T/share" "" "$CT" >/dev/null
code POST "/trips/$T/payment" "{\"amount\":\"$(field amount_due)\"}" "$CT" >/dev/null
is "$(start $T)/$(code POST /trips/$T/depart "" "$DT")" 200/200 "recorded: the van starts and leaves, 90 minutes early"

hdr "2. Full before loading opens"
new_trip 200 VAN-0001 USER-DISPATCHER-0001; T2=$TRIP_ID; D1=$(login dispatcher)
walk_ins $T2 14 "$D1"
is "$(start $T2)" 409 "a trip in 200 minutes, all 14 paid: its loading has not opened"
field detail | grep -q "All 14 seats are paid. Loading opens at" && ok "told when it does" || bad "reason: $(field detail)"

# ═══════════════════════════════════════════════ 3. must leave
hdr "3. The trip time comes and the van is still there"
new_trip 5; T3=$TRIP_ID     # no van
sql "UPDATE trips SET departure_datetime = NOW() - INTERVAL 1 MINUTE WHERE trip_id IN ('$T','$T2','$T3')"
sweep; sweep
told "$OT" $T2 | grep -q "Must leave now | .*the waiting time is up, with 14 of 14 seats paid. The van leaves now, full or not" \
  && ok "the Terminal Manager is told: must leave now" || bad "alert: $(told "$OT" $T2)"
is "$(told "$OT" $T2 | wc -l)/$(told "$CT" $T2 | wc -l)/$(told "$D1" $T2 | wc -l)" 1/1/1 "and the Cashier and its Dispatcher, once each over two sweeps"
is "$(told "$DT" $T2 | wc -l)" 0 "another van's Dispatcher is not"
is "$(told "$OT" $T | wc -l)" 0 "nothing for the van that has left"
is "$(told "$OT" $T3 | wc -l)" 0 "nor for a trip with no van: there is nothing to send off"
is "$(sql "SELECT status FROM trips WHERE trip_id = '$T2'")" scheduled "the clock alone marks nothing departed"
is "$(start $T2 >/dev/null; field detail | grep -c "terminal fees")" 1 "Start is open; only the terminal fees are left to record"

printf '\n%d passed, %d failed\n' "$P" "$F"
[ "$F" -eq 0 ]
