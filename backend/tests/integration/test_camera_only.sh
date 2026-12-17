#!/usr/bin/env bash
# A trip with the camera and no Dispatcher (A2Z's interview, 17 Dec 2026;
# migration 049, application/operations/guards.py and trip_lifecycle.py).
#
#   ./tests/integration/test_camera_only.sh
#
# With none of A2Z's dispatchers free, the office marks the trip "camera
# only". It starts only while the van's camera is live, and the Cashier
# takes the cash: marks Paid, lists, cancels, explains a boarding and marks
# Arrived there -- and gets 403 for the same acts on any other trip.
#
# Needs: ./db/reset-dev.sh --soon, and the backend running. Sends
# TRIP-DEMO-00000001 out, so run it last or reset after.
set -uo pipefail
cd "$(dirname "$0")/../.."

API="${SABAYGO_API:-http://127.0.0.1:8000/api/v1}"
BACKEND="$PWD"
TRIP="TRIP-DEMO-00000001"     # runs without a Dispatcher
OTHER="TRIP-DEMO-00000002"    # keeps one
NEAR='"pickup_latitude":6.900126,"pickup_longitude":125.476224'
STAMP=$(date +%s)
P=0; F=0
j() { python3 -c "import json,sys;d=json.load(sys.stdin);print(d$1)" 2>/dev/null; }
hdr() { printf '\n\033[1m── %s ─────────────────────\033[0m\n' "$1"; }
ok()  { printf '  \033[32mPASS\033[0m  %s\n' "$1"; P=$((P+1)); }
bad() { printf '  \033[31mFAIL\033[0m  %s\n' "$1"; F=$((F+1)); }
is()  { [ "$1" = "$2" ] && ok "$3" || bad "$3 (got $1)"; }
field() { j "['$1']" < /tmp/co.json; }
says() { field detail | grep -q "$1" && ok "$2" || bad "$2 (got $(field detail))"; }
code() {
  local m=$1 p=$2 d=${3:-} t=${4:-}
  local a=(-s -o /tmp/co.json -w "%{http_code}" -X "$m" "$API$p")
  [ -n "$t" ] && a+=(-H "Authorization: Bearer $t")
  [ -n "$d" ] && a+=(-H "Content-Type: application/json" -d "$d")
  curl "${a[@]}"
}
edge() {
  local a=(-s -o /tmp/co.json -w "%{http_code}" -X "$1" "$API$2" -H "X-Device-Token: $TOK")
  [ -n "${3:-}" ] && a+=(-H "Content-Type: application/json" -d "$3")
  curl "${a[@]}"
}
login() {
  code POST /auth/login "{\"email\":\"$1@sabaygo.dev\",\"password\":\"sabaygo123\"}" >/dev/null
  field access_token
}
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
beat() {  # LENS_BLOCKED: one report, now
  edge POST /edge/heartbeats "$(python3 -c "
import datetime as d, json
print(json.dumps({'reports': [{'recorded_at': d.datetime.now().isoformat(), 'camera_ok': True, 'gps_ok': True, 'lens_blocked': $1}]}))")" >/dev/null
}
boards() {  # COUNT: door events a second apart, ending now
  edge POST /edge/events "$(python3 -c "
import datetime as d, json, uuid
n = $1
print(json.dumps({'events': [{'event_id': str(uuid.uuid4()), 'event_type': 'board',
  'event_at': (d.datetime.now() - d.timedelta(seconds=n - i)).isoformat()} for i in range(n)]}))")" >/dev/null
}
assign() { code PUT "/trips/$1/assignment" "$2" "${3:-$OT}"; }
walk_in() {  # TRIP TOKEN [MORE]
  code POST /bookings/walk-in "{\"trip_id\":\"$1\",\"boarding_stop\":1,\"alighting_stop\":2${3:-}}" "$2"; }
notes() {  # TOKEN TITLE: its notices with that title
  code GET "/notifications?limit=100" "" "$1" >/dev/null
  python3 -c "import json,sys;[print(n['message']) for n in json.load(open('/tmp/co.json'))['items'] if n['title']==sys.argv[1]]" "$2"
}
row() {  # TRIP EXPR over its row (t) on the Trips page
  code GET "/config/trips?date=$DAY" "" "$CT" >/dev/null
  python3 -c "
import json, sys
t = next(x for x in json.load(open('/tmp/co.json')) if x['trip_id'] == '$1')
print(eval(sys.argv[1]))" "$2"
}

# ═══════════════════════════════════════════════ 0. setup
hdr "0. Accounts, two reservations"
OT=$(login manager); CT=$(login cashier); DT=$(login dispatcher); D3=$(login dispatcher3)
[ -n "$OT" ] && [ -n "$CT" ] && [ -n "$DT" ] && [ -n "$D3" ] && ok "signed in" || { bad "login"; exit 1; }
DAY=$(sql "SELECT service_date FROM trips WHERE trip_id = '$TRIP'")
PLATE=$(sql "SELECT plate_number FROM vans WHERE van_id = 'VAN-0001'")
PT=$(curl -s -X POST "$API/auth/register" -H "Content-Type: application/json" \
  -d "{\"email\":\"cam${STAMP}@sabaygo.dev\",\"phone_number\":\"0918${STAMP: -7}\",\"password\":\"sabaygo123\",\"first_name\":\"Cam\",\"last_name\":\"Only\"}" | j "['access_token']")
reserve() { code POST /bookings/reserve "{\"trip_id\":\"$1\",\"boarding_stop\":1,\"alighting_stop\":2}" "$PT" >/dev/null; field booking_id; }
assign $OTHER '{"van_id":"VAN-0002","dispatcher_id":"USER-DISPATCHER-0003"}' >/dev/null
MINE=$(reserve $TRIP); THEIRS=$(reserve $OTHER)
[ -n "$MINE" ] && [ -n "$THEIRS" ] && ok "a passenger holds a seat on each trip" || bad "reserve: $(cat /tmp/co.json)"

# ═══════════════════════════════════════════════ 1. the assignment
hdr "1. No Dispatcher is free"
is "$(assign $TRIP '{"van_id":"VAN-0001","dispatcher_id":"USER-DISPATCHER-0001","camera_only":true}')" 409 "a Dispatcher and the camera only: one or the other"
is "$(assign $TRIP '{"van_id":"VAN-0001"}')" 200 "a van alone is still a trip waiting for its Dispatcher"
code POST /devices '{"device_model":"camera only phone"}' "$OT" >/dev/null
PHONE=$(field device_id); TOK=$(field device_token)
is "$(code POST /devices/$PHONE/checkout "{\"trip_id\":\"$TRIP\"}" "$CT")" 409 "so no phone goes out with it"
is "$(code POST /trips/$TRIP/start "" "$CT")" 409 "and it does not start"
says "Assign a van and a Dispatcher" "for want of a Dispatcher"
is "$(assign $TRIP '{"van_id":"VAN-0001","camera_only":true}' "$CT")/$(field camera_only)/$(field dispatcher_id)" 200/True/None \
   "the Cashier marks it camera only"
notes "$OT" "Assignment by Cashier" | grep -q "$PLATE and the camera only (no Dispatcher)" \
  && ok "and the Terminal Manager is told" || bad "notice: $(notes "$OT" "Assignment by Cashier" | head -2)"
is "$(row $TRIP "(t['camera_only'], t['dispatcher_name'])")/$(row $OTHER "t['camera_only']")" "(True, None)/False" "Trips shows which is which"
code PUT /config/policies/home_pickup_max_route_m '{"policy_value":"500"}' "$OT" >/dev/null
code POST /home-pickups "{\"trip_id\":\"$TRIP\",\"alighting_stop\":2,\"beneficiary_name\":\"Lola\",\"beneficiary_contact\":\"09171234567\",$NEAR}" "$PT" >/dev/null
says "no Dispatcher to fetch a passenger" "no home pickup on it: there is nobody to fetch the passenger"
code GET "/bookings/mine" "" "$PT" >/dev/null
is "$(python3 -c "import json;b={x['booking_id']:x['camera_only'] for x in json.load(open('/tmp/co.json'))};print(b['$MINE'],b['$THEIRS'])")" "True False" \
   "the passenger's app knows whom to pay"

# ═══════════════════════════════════════════════ 2. the Cashier's counter
hdr "2. The Cashier takes the cash"
read -r LAT LNG <<< "$(sql "SELECT CONCAT(t.latitude, ' ', t.longitude) FROM terminals t JOIN route_stops s ON s.terminal_id = t.terminal_id AND s.stop_sequence = 1 JOIN trips x ON x.route_id = s.route_id WHERE x.trip_id = '$TRIP'")"
is "$(code POST /bookings/$MINE/check-in "{\"latitude\":$LAT,\"longitude\":$LNG}" "$PT")" 200 "the passenger is here to pay"
notes "$CT" "Here to pay" | grep -q "take the cash and mark the seat Paid on Trips" \
  && ok "the Cashier is told, and that it is theirs to take" || bad "notice: $(notes "$CT" "Here to pay")"
is "$(code GET /bookings/trip/$TRIP/seats "" "$CT")/$(python3 -c "import json;print([s['payment_status'] for s in json.load(open('/tmp/co.json'))])")" "200/['unpaid']" \
   "the Cashier sees the trip's seats"
is "$(code POST /bookings/$MINE/mark-paid '{}' "$CT")/$(field payment_status)" 200/paid "marks it Paid"
notes "$PT" "Paid: your seat is confirmed" | grep -q "in cash to the Cashier" && ok "the passenger's receipt says the Cashier" || bad "receipt"
is "$(code GET /trips/$TRIP/fares "" "$CT")" 200 "sees the fare before taking it"
is "$(walk_in $TRIP "$CT")/$(field payment_status)" 201/paid "lists a walk-in"
EXTRA=$(reserve $TRIP)
is "$(code POST /bookings/$EXTRA/dispatcher-cancel '{"reason":"forgot_to_cancel"}' "$CT")" 200 "and cancels a reservation nobody came for"
is "$(code POST /bookings/$MINE/mark-paid '{}' "$DT")/$(walk_in $TRIP "$DT")" 403/403 "a Dispatcher who is not on the trip takes nothing for it"

hdr "3. On a trip with a Dispatcher the Cashier takes nothing"
is "$(code GET /bookings/trip/$OTHER/seats "" "$CT")/$(code POST /bookings/$THEIRS/mark-paid '{}' "$CT")" 403/403 "not its seats, not its cash"
says "The trip's Dispatcher takes its cash" "and is told whose it is"
is "$(walk_in $OTHER "$CT")/$(code POST /bookings/$THEIRS/dispatcher-cancel '{"reason":"forgot_to_cancel"}' "$CT")" 403/403 "no walk-in, no cancelling"
is "$(code GET /trips/$OTHER/door-check "" "$CT")/$(code POST /trips/$OTHER/arrive "" "$CT")" 403/403 "not its door check, not its arrival"
is "$(walk_in $OTHER "$DT")/$(walk_in $OTHER "$D3")" 403/201 "nor another Dispatcher: only the trip's own lists a walk-in"
is "$(sql "SELECT payment_status FROM bookings WHERE booking_id = '$THEIRS'")" unpaid "the seat there is as it was"

# ═══════════════════════════════════════════════ 4. the camera
hdr "4. It starts only while its camera is on"
code GET "/trips/$TRIP/share" "" "$CT" >/dev/null
is "$(code POST /trips/$TRIP/payment "{\"amount\":\"$(field amount_due)\"}" "$CT")" 200 "the terminal fees are recorded"
is "$(code POST /trips/$TRIP/start "" "$CT")" 409 "no phone in the van"
says "no phone is out with $PLATE" "refused, and told why"
is "$(code POST /devices/$PHONE/checkout "{\"trip_id\":\"$TRIP\"}" "$CT")" 200 "the phone goes out with the van alone"
is "$(python3 -c "import json;c=json.load(open('/tmp/co.json'))['device'];print(c['checkout']['dispatcher_name'], c['counting_for']['camera_only'])")" "None True" \
   "with no Dispatcher on its record"
is "$(edge GET /edge/session)/$(field plate_number)/$(field dispatcher_name)/$(field counting)" "200/$PLATE/None/True" "the phone knows its van and counts"
is "$(code POST /trips/$TRIP/start "" "$CT" >/dev/null; field detail | grep -c "is not reporting")" 1 "a phone that has not reported is not a camera"
beat True
is "$(code POST /trips/$TRIP/start "" "$CT" >/dev/null; field detail | grep -c "blocked or not working")" 1 "nor is one that sees nothing"
beat False
is "$(code POST /trips/$TRIP/start "" "$CT")/$(field status)/$(field audit_status)" 200/boarding/audited "live: the trip starts"

# ═══════════════════════════════════════════════ 5. the door
hdr "5. The camera sees one more than the list"
# The van has been boarding a while: the phone was out before the first one.
sql "UPDATE device_checkouts SET checked_out_at = NOW() - INTERVAL 10 MINUTE WHERE device_id = '$PHONE'"
boards 3
is "$(code GET /trips/$TRIP/door-check "" "$CT")/$(field aboard)/$(field listed)/$(field excess)" 200/3/2/1 "3 aboard, 2 on the list"
EV=$(python3 -c "import json;print(next(u['event_id'] for u in json.load(open('/tmp/co.json'))['unlisted'] if u['resolution_status']=='pending'))")
is "$(code POST /door-events/$EV/explain '{"note":"mine now"}' "$DT")" 404 "a Dispatcher of another trip cannot answer for it"
is "$(walk_in $TRIP "$CT" ",\"for_event_id\":\"$EV\"")" 201 "the Cashier takes that fare and lists the person"
boards 1; code GET /trips/$TRIP/door-check "" "$CT" >/dev/null
EV=$(python3 -c "import json;print(next(u['event_id'] for u in json.load(open('/tmp/co.json'))['unlisted'] if u['resolution_status']=='pending'))")
is "$(code POST /door-events/$EV/explain '{"note":"A helper loading bags"}' "$CT")/$(field resolution_status)" 200/explained "and gives a reason for the next"
code GET "/trips/$TRIP/share" "" "$CT" >/dev/null
[ "$(field amount_due)" != "0.00" ] && code POST /trips/$TRIP/payment "{\"amount\":\"$(field amount_due)\"}" "$CT" >/dev/null
is "$(code POST /trips/$TRIP/depart "" "$CT")/$(code POST /trips/$TRIP/arrive "" "$CT")/$(field status)" 200/200/completed "the Cashier sends it off and marks it arrived"

# ═══════════════════════════════════════════════ 6. a Dispatcher again
hdr "6. A Dispatcher is free after all"
is "$(assign $OTHER '{"van_id":"VAN-0002","camera_only":true}')/$(assign $OTHER '{"van_id":"VAN-0002","dispatcher_id":"USER-DISPATCHER-0003"}')/$(field camera_only)" \
   200/200/False "naming one ends the camera only"
is "$(code POST /bookings/$THEIRS/mark-paid '{}' "$CT")/$(code POST /bookings/$THEIRS/mark-paid '{}' "$D3")" 403/200 "and the cash is the Dispatcher's again"

printf '\n%d passed, %d failed\n' "$P" "$F"
[ "$F" -eq 0 ]
