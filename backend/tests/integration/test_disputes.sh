#!/usr/bin/env bash
# Rev 603 R7: operator disputes (change brief 2.1, Table 39; T10), driving
# flags only since 1 Dec 2026: the 15 % is fixed on a full van, so a fare
# line changes nothing and can no longer be disputed (the owner's
# decision). Fare-line disputes recorded before then keep their records.
#
#   ./db/reset-dev.sh --soon && ./tests/integration/test_disputes.sh
#
# A fare line is made by a cash walk-in on TRIP-DEMO-00000001 (ABC-1234,
# dispatcher@). Driving flags are written with SQL, since R9 computes
# them: three on a completed trip of dispatcher2@ given one GPS reading,
# one on a trip with none.
set -uo pipefail

API="${SABAYGO_API:-http://127.0.0.1:8000/api/v1}"
BACKEND="$(cd "$(dirname "$0")/../.." && pwd)"
TRIP1=TRIP-DEMO-00000001; TRIP2=TRIP-DEMO-00000002
DONE=TRIP-A2Z-TAG-P1-0600   # completed yesterday, VAN-0003, dispatcher2@
P=0; F=0
j() { python3 -c "import json,sys;d=json.load(sys.stdin);print(d$1)" 2>/dev/null; }
hdr() { printf '\n\033[1m── %s ─────────────────────\033[0m\n' "$1"; }
ok()  { printf '  \033[32mPASS\033[0m  %s\n' "$1"; P=$((P+1)); }
bad() { printf '  \033[31mFAIL\033[0m  %s\n' "$1"; F=$((F+1)); }
is()  { [ "$1" = "$2" ] && ok "$3" || bad "$3 (got $1, wanted $2)"; }
field() { j "$1" < /tmp/dp.json; }
code() {
  local m=$1 p=$2 d=${3:-} t=${4:-}
  local a=(-s -o /tmp/dp.json -w "%{http_code}" -X "$m" "$API$p")
  [ -n "$t" ] && a+=(-H "Authorization: Bearer $t")
  [ -n "$d" ] && a+=(-H "Content-Type: application/json" -d "$d")
  curl "${a[@]}"
}
login() {
  code POST /auth/login "{\"email\":\"$1@sabaygo.dev\",\"password\":\"sabaygo123\"}" >/dev/null
  field "['access_token']"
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
add() { python3 -c "from decimal import Decimal as D;import sys;print(sum((D(x) for x in sys.argv[2:]), D(sys.argv[1])))" "$@"; }
sub() { python3 -c "from decimal import Decimal as D;import sys;print(D(sys.argv[1])-D(sys.argv[2]))" "$1" "$2"; }
share() { code GET "/trips/$1/share" "" "$CT" >/dev/null; field "['$2']"; }
stmt() {  # stmt PLATE FIELD [DATE]
  code GET "/statements${3:+?date=$3}" "" "$CT" >/dev/null
  python3 -c "import json;print({s['plate_number']:s for s in json.load(open('/tmp/dp.json'))}['$1']['$2'])"
}
pay() { code POST "/trips/$1/payment" "{\"amount\":\"$2\",\"reference\":\"OR-$RANDOM\"}" "$CT"; }
walkin() { code POST /bookings/walk-in "{\"trip_id\":\"$1\",\"boarding_stop\":1,\"alighting_stop\":$2}" "$DT"; }
lines() { code GET "/trips/$1/share" "" "$CT" >/dev/null; python3 -c "import json;print(' '.join(l['line_id'] for l in json.load(open('/tmp/dp.json'))['lines']))"; }
newline() {  # newline TRIP "IDS BEFORE" -> the one new line in NL, its share NS, seats NC
  code GET "/trips/$1/share" "" "$CT" >/dev/null
  read -r NL NS NC < <(python3 -c "import json,sys;old=set(sys.argv[1].split());n=[l for l in json.load(open('/tmp/dp.json'))['lines'] if l['line_id'] not in old];print(*((n[0]['line_id'],n[0]['share_amount'],n[0]['passenger_count']) if len(n)==1 else ('-','-',len(n))))" "$2")
}
dispute() {  # dispute TOKEN SUBJECT ITEM WORDS
  local key=line_id; [ "$2" = driving_flag ] && key=driving_event_id
  code POST /disputes "{\"subject\":\"$2\",\"$key\":\"$3\",\"operator_statement\":\"$4\"}" "$1"
}
decide() {  # decide TOKEN DISPUTE OUTCOME NOTE [ADJUSTED]
  code POST "/disputes/$2/decide" "{\"outcome\":\"$3\",\"note\":\"$4\"${5:+,\"adjusted_amount\":\"$5\"}}" "$1"
}
notes() {
  code GET "/notifications?limit=100" "" "$1" >/dev/null
  python3 -c "import json;print(sum(1 for n in json.load(open('/tmp/dp.json'))['items'] if n['type']=='$2' and n['related_entity_id']=='$3'))"
}
count() { python3 -c "import json;print(len(json.load(open('/tmp/dp.json'))))"; }

OT=$(login manager); CT=$(login cashier); DT=$(login dispatcher); D2T=$(login dispatcher2)
PT=$(login passenger)
[ -n "$OT" ] && [ -n "$CT" ] && [ -n "$DT" ] && [ -n "$D2T" ] && [ -n "$PT" ] \
  && ok "manager, cashier, dispatchers and passenger signed in" || { bad "login"; exit 1; }

# ╔═══════════════════════════════════════════════════════════════╗
hdr "1. A fare line is no longer disputed (1 Dec)"
BEFORE=$(lines $TRIP1)
is "$(walkin $TRIP1 2)" 201 "the Dispatcher lists a cash passenger to stop 2"
newline $TRIP1 "$BEFORE"; A=$NL
is "$(code POST /disputes '{"subject":"fare_line","operator_statement":"x"}' "$CT")" 422 \
   "a fare-line dispute still has to name its line"
is "$(dispute "$PT" fare_line "$A" "Not mine")" 403 "a passenger records no dispute"
is "$(dispute "$CT" fare_line "$A" "No such passenger.")" 409 "the Cashier cannot record a dispute of a fare line"
field "['detail']" | grep -q "Only a driving flag can be disputed" && ok "told why: the list is corrected before the fees are paid; only a driving flag" \
  || bad "wording: $(field "['detail']")"
is "$(dispute "$DT" fare_line "$A" "No such passenger.")" 409 "nor the trip's Dispatcher"

hdr "2. A driving flag, after the trip (T10)"
YDAY=$(sql "SELECT service_date FROM trips WHERE trip_id = '$DONE'")
sql "INSERT INTO trip_location_pings (trip_id, van_id, latitude, longitude, recorded_at) SELECT trip_id, van_id, 7.0731, 125.6128, departure_datetime FROM trips WHERE trip_id = '$DONE'"
for n in 1 2 4; do
  sql "INSERT INTO driving_events (driving_event_id, trip_id, flag_type, start_at, end_at, duration_s) SELECT 'FLAG-DSP-$n', trip_id, 'unscheduled_stop', departure_datetime + INTERVAL 20 MINUTE, departure_datetime + INTERVAL 24 MINUTE, 240 FROM trips WHERE trip_id = '$DONE'"
done
sql "INSERT INTO driving_events (driving_event_id, trip_id, flag_type, start_at, max_speed_kmh, limit_kmh) SELECT 'FLAG-DSP-3', trip_id, 'overspeed', departure_datetime, 92.0, 80.0 FROM trips WHERE trip_id = '$TRIP1'"
is "$(dispute "$DT" driving_flag FLAG-DSP-1 "A child ran across.")" 403 "only that trip's Dispatcher records it"
is "$(code POST /disputes "{\"subject\":\"driving_flag\",\"line_id\":\"$A\",\"driving_event_id\":\"FLAG-DSP-1\",\"operator_statement\":\"x\"}" "$CT")" 422 \
   "a dispute names one item"
is "$(dispute "$D2T" driving_flag FLAG-DSP-1 "A child ran across the road at Toril.")" 201 \
   "T10 the operator disputes a driving flag after the trip"
DF1=$(field "['dispute_id']")
is "$(field "['subject']")/$(field "['amount_disputed']")" driving_flag/0.00 \
   "Driving_Flag, AmountDisputed 0.00"
is "$(sql "SELECT CONCAT_WS('/', r.van_id, r.service_date) FROM disputes d JOIN remittances r ON r.remittance_id = d.remittance_id WHERE d.dispute_id = '$DF1'")" \
   "VAN-0003/$YDAY" "on the van's statement for that day"
is "$(sql "SELECT CONCAT_WS('/', status, terminal_fees_owed + held_share - settled_amount) FROM remittances r WHERE van_id = 'VAN-0003' AND service_date = '$YDAY'")" \
   "settled/0.00" "nothing is withheld: the statement stays settled"
is "$(dispute "$CT" driving_flag FLAG-DSP-1 "Again")" 409 "one flag carries one dispute"
is "$(decide "$OT" "$DF1" adjusted "Half" 0.00)" 409 "a driving flag cannot be adjusted"
is "$(decide "$D2T" "$DF1" upheld "ok")" 403 "the Dispatcher cannot decide it"
is "$(decide "$CT" "$DF1" upheld "ok")" 403 "nor the Cashier: only the Terminal Manager decides"
is "$(decide "$OT" "$DF1" upheld "  ")" 422 "a decision needs its reason"
is "$(decide "$OT" "$DF1" upheld "Stopping for a child is safe driving.")" 200 "the Terminal Manager upholds it"
is "$(sql "SELECT review_status FROM driving_events WHERE driving_event_id = 'FLAG-DSP-1'")" dismissed \
   "the flag is dismissed"
is "$(dispute "$CT" driving_flag FLAG-DSP-2 "I was waiting for my cousin.")" 201 "the Cashier records another"
DF2=$(field "['dispute_id']")
is "$(decide "$OT" "$DF2" rejected "A stop for a relative is not a passenger stop.")" 200 "it is rejected"
is "$(sql "SELECT review_status FROM driving_events WHERE driving_event_id = 'FLAG-DSP-2'")" reviewed \
   "the flag stands, reviewed"
is "$(dispute "$DT" driving_flag FLAG-DSP-3 "I was not speeding.")" 409 \
   "a flag whose trip has no GPS readings kept cannot be disputed"

# ╔═══════════════════════════════════════════════════════════════╗
hdr "3. Withdrawn by the operator"
is "$(dispute "$D2T" driving_flag FLAG-DSP-4 "I stopped for a flat tyre.")" 201 "the operator disputes a third flag"
DW=$(field "['dispute_id']")
is "$(code POST /disputes/$DW/withdraw '{"note":"The tyre was fine after all."}' "$DT")" 403 \
   "another trip's Dispatcher cannot withdraw it"
is "$(code POST /disputes/$DW/withdraw '{"note":"The tyre was fine after all."}' "$D2T")" 200 \
   "the operator withdraws it, through the trip's Dispatcher"
is "$(field "['status']")/$(field "['outcome']")" withdrawn/None "Withdrawn, no outcome"
is "$(decide "$OT" "$DW" upheld "ok")" 409 "a withdrawn dispute is not decided"
is "$(dispute "$CT" driving_flag FLAG-DSP-4 "Second thoughts: it was the tyre.")" 201 \
   "a withdrawn dispute does not block a new one"
DW2=$(field "['dispute_id']")
is "$(code POST /disputes/$DW2/withdraw '{"note":"Withdrawn at the counter."}' "$CT")" 200 \
   "and the Cashier records its withdrawal"

# ╔═══════════════════════════════════════════════════════════════╗
hdr "4. Reading disputes"
is "$(code GET "/disputes?trip_id=$DONE" "" "$D2T")" 200 "the Dispatcher lists their trip's disputes"
is "$(count)" 4 "all four: two decided, two withdrawn"
is "$(code GET /disputes "" "$DT")" 422 "a Dispatcher names the trip"
is "$(code GET "/disputes?trip_id=$DONE" "" "$DT")" 403 "not another Dispatcher's trip"
code GET "/disputes?trip_id=$DONE&status=withdrawn" "" "$OT" >/dev/null
is "$(count)" 2 "the office filters by trip and status"
code GET "/disputes?status=open" "" "$CT" >/dev/null
is "$(count)" 0 "nothing is left open"

printf '\n\033[1m%d passed, %d failed\033[0m\n' "$P" "$F"
[ "$F" -eq 0 ]
