#!/usr/bin/env bash
# Run every role journey and write a plain-text report.
#
#   ./tests/integration/run_all_journeys.sh
#   ./tests/integration/run_all_journeys.sh --quiet     (file only, no console)
#
# Output goes to docs/test-reports/journeys_<timestamp>.txt with ANSI colour
# stripped -- escape codes written literally into a file turn every PASS into
# "^[[32mPASS^[[0m", which is unreadable in a manuscript appendix. The
# console still gets colour, via tee.
set -uo pipefail
cd "$(dirname "$0")/../.."

REPORT_DIR="../docs/test-reports"
mkdir -p "$REPORT_DIR"
# The scripts read the same variable, so a suite pointed at a scratch server
# (with SABAYGO_DB naming its database) never reaches the live one.
API="${SABAYGO_API:-http://127.0.0.1:8000/api/v1}"
STAMP=$(date +%Y%m%d_%H%M%S)
REPORT="$REPORT_DIR/journeys_${STAMP}.txt"
QUIET=0
[ "${1:-}" = "--quiet" ] && QUIET=1

strip_ansi() { sed -r 's/\x1B\[[0-9;]*[mGKHfJ]//g'; }

# ── header ────────────────────────────────────────────────────────────
{
  echo "==================================================================="
  echo "  SabayGo - Role Journey Test Report"
  echo "==================================================================="
  echo
  echo "  Generated : $(date '+%Y-%m-%d %H:%M:%S %Z')"
  echo "  Host      : $(hostname)"
  echo "  Git       : $(git rev-parse --short HEAD 2>/dev/null || echo n/a) on $(git branch --show-current 2>/dev/null || echo n/a)"
  echo "  API       : ${API%/api/v1}"
  echo
  echo "  Legend"
  echo "    PASS  assertion held"
  echo "    FAIL  regression - something that worked is now broken"
  echo "    GAP   endpoint not built yet (a checklist item, not a defect)"
  echo
  echo "-------------------------------------------------------------------"
} | tee "$REPORT"

# ── preflight ─────────────────────────────────────────────────────────
{
  echo
  echo "PREFLIGHT"
  if curl -sf "${API%/api/v1}/health" >/dev/null 2>&1; then
    echo "  ok    API responding"
  else
    echo "  STOP  API not running - start: uvicorn app.main:app --reload"
  fi
} | tee -a "$REPORT"

if grep -q "STOP" "$REPORT"; then
  echo
  echo "Aborted. See $REPORT"
  exit 1
fi

# ── journeys ──────────────────────────────────────────────────────────
# Each journey gets a clean database: the dispatcher script departs the
# trip and the passenger script consumes seats, so shared state produces
# failures that look like bugs but are really ordering.
for journey in passenger dispatcher office; do
  label=$(echo "$journey" | tr '[:lower:]_' '[:upper:] ')
  {
    echo
    echo "==================================================================="
    echo "  ${label} JOURNEY"
    echo "==================================================================="
  } | tee -a "$REPORT"

  ( cd .. && ./db/reset-dev.sh --soon >/dev/null 2>&1 ) || \
  ( cd .. && ./db/reset-dev.sh >/dev/null 2>&1 )

  if [ "$QUIET" = "1" ]; then
    ./tests/integration/test_${journey}_journey.sh 2>&1 | strip_ansi >> "$REPORT"
  else
    ./tests/integration/test_${journey}_journey.sh 2>&1 \
      | tee >(strip_ansi >> "$REPORT")
  fi
done

# E.1: an alert reaches the roles it names and mark-read is scoped to its
# owner (a rev 603 trip alert; until 16 Oct the retired YOLOv8 variance).
{
  echo
  echo "==================================================================="
  echo "  NOTIFICATIONS (E.1)"
  echo "==================================================================="
} | tee -a "$REPORT"
( cd .. && ./db/reset-dev.sh --soon >/dev/null 2>&1 ) || \
( cd .. && ./db/reset-dev.sh >/dev/null 2>&1 )
if [ "$QUIET" = "1" ]; then
  python tests/integration/test_notifications.py 2>&1 | strip_ansi >> "$REPORT"
else
  python tests/integration/test_notifications.py 2>&1 | tee >(strip_ansi >> "$REPORT")
fi

# SOS emergency alerts. No database reset: the script closes whatever it
# finds open first, and the state left by the journeys above is exactly
# the state a real alert would be raised against.
{
  echo
  echo "==================================================================="
  echo "  SOS EMERGENCY ALERTS (2.3.5)"
  echo "==================================================================="
} | tee -a "$REPORT"
if [ "$QUIET" = "1" ]; then
  ./tests/integration/test_sos.sh 2>&1 | strip_ansi >> "$REPORT"
else
  ./tests/integration/test_sos.sh 2>&1 | tee >(strip_ansi >> "$REPORT")
fi

# Rev 468 step 3. Makes only new, stamped records, so it needs no reset.
{
  echo
  echo "==================================================================="
  echo "  SETTINGS, MEMBER ROSTER AND PHONE POOL (rev 468 step 3)"
  echo "==================================================================="
} | tee -a "$REPORT"
if [ "$QUIET" = "1" ]; then
  ./tests/integration/test_roster.sh 2>&1 | strip_ansi >> "$REPORT"
else
  ./tests/integration/test_roster.sh 2>&1 | tee >(strip_ansi >> "$REPORT")
fi

# Rev 468 step 4. Starts, departs and voids trips, so it gets a clean
# database with the fixture trips inside the start window.
{
  echo
  echo "==================================================================="
  echo "  TRIP LIFECYCLE (rev 468 step 4)"
  echo "==================================================================="
} | tee -a "$REPORT"
( cd .. && ./db/reset-dev.sh --soon >/dev/null 2>&1 )
if [ "$QUIET" = "1" ]; then
  ./tests/integration/test_trip_lifecycle.sh 2>&1 | strip_ansi >> "$REPORT"
else
  ./tests/integration/test_trip_lifecycle.sh 2>&1 | tee >(strip_ansi >> "$REPORT")
fi

# Rev 468 step 5. Plays four phones; moves trips in time with SQL, so it
# gets its own clean database.
{
  echo
  echo "==================================================================="
  echo "  EDGE PHONE INGESTION (rev 468 step 5)"
  echo "==================================================================="
} | tee -a "$REPORT"
( cd .. && ./db/reset-dev.sh --soon >/dev/null 2>&1 )
if [ "$QUIET" = "1" ]; then
  ./tests/integration/test_edge_ingestion.sh 2>&1 | strip_ansi >> "$REPORT"
else
  ./tests/integration/test_edge_ingestion.sh 2>&1 | tee >(strip_ansi >> "$REPORT")
fi

# Rev 603 R2: boarding only at the starting terminal.
{
  echo
  echo "==================================================================="
  echo "  BOARDING POINT (rev 603)"
  echo "==================================================================="
} | tee -a "$REPORT"
( cd .. && ./db/reset-dev.sh --soon >/dev/null 2>&1 )
if [ "$QUIET" = "1" ]; then
  ./tests/integration/test_roadside.sh 2>&1 | strip_ansi >> "$REPORT"
else
  ./tests/integration/test_roadside.sh 2>&1 | tee >(strip_ansi >> "$REPORT")
fi

# Rev 603 R3b: special trips, a whole van rented.
{
  echo
  echo "==================================================================="
  echo "  SPECIAL TRIPS (rev 603)"
  echo "==================================================================="
} | tee -a "$REPORT"
( cd .. && ./db/reset-dev.sh --soon >/dev/null 2>&1 )
if [ "$QUIET" = "1" ]; then
  ./tests/integration/test_special_trips.sh 2>&1 | strip_ansi >> "$REPORT"
else
  ./tests/integration/test_special_trips.sh 2>&1 | tee >(strip_ansi >> "$REPORT")
fi

# Rev 721 S5: the terminal fees and the operator's share, on the sample
# trip of brief 12.1 (T1, T64-T69). It voids the two fixture trips, so it
# takes its own reset.
{
  echo
  echo "==================================================================="
  echo "  TERMINAL FEES (rev 721)"
  echo "==================================================================="
} | tee -a "$REPORT"
( cd .. && ./db/reset-dev.sh --soon >/dev/null 2>&1 )
if [ "$QUIET" = "1" ]; then
  ./tests/integration/test_terminal_fees.sh 2>&1 | strip_ansi >> "$REPORT"
else
  ./tests/integration/test_terminal_fees.sh 2>&1 | tee >(strip_ansi >> "$REPORT")
fi

# 1 Dec: the 15 % on a full van (042): 14 seats at the full-route fare,
# owed with nobody aboard, unchanged by passengers; the setting it reads.
{
  echo
  echo "==================================================================="
  echo "  THE 15 % ON A FULL VAN (1 Dec)"
  echo "==================================================================="
} | tee -a "$REPORT"
( cd .. && ./db/reset-dev.sh --soon >/dev/null 2>&1 )
if [ "$QUIET" = "1" ]; then
  ./tests/integration/test_full_van_fee.sh 2>&1 | strip_ansi >> "$REPORT"
else
  ./tests/integration/test_full_van_fee.sh 2>&1 | tee >(strip_ansi >> "$REPORT")
fi

# 10 Nov: the Money chart's history (GET /statements/history): its
# shape, today's figures against today's statements, and a true zero.
{
  echo
  echo "==================================================================="
  echo "  FEE HISTORY (Money chart)"
  echo "==================================================================="
} | tee -a "$REPORT"
( cd .. && ./db/reset-dev.sh >/dev/null 2>&1 )
if [ "$QUIET" = "1" ]; then
  ./tests/integration/test_fee_history.sh 2>&1 | strip_ansi >> "$REPORT"
else
  ./tests/integration/test_fee_history.sh 2>&1 | tee >(strip_ansi >> "$REPORT")
fi

# 12 Nov: create/read/update/delete in Messages (migration 040: edit and
# delete one's own text message) and in Trip Schedules (edit, delete, a
# clash refused in words).
{
  echo
  echo "==================================================================="
  echo "  MESSAGES AND TRIP SCHEDULES (edit, delete)"
  echo "==================================================================="
} | tee -a "$REPORT"
( cd .. && ./db/reset-dev.sh >/dev/null 2>&1 )
if [ "$QUIET" = "1" ]; then
  ./tests/integration/test_messages_schedules.sh 2>&1 | strip_ansi >> "$REPORT"
else
  ./tests/integration/test_messages_schedules.sh 2>&1 | tee >(strip_ansi >> "$REPORT")
fi

# 12 Nov, the group's decision C5: a van's position and trail need a
# sign-in; a passenger sees only a trip they hold a seat on, while it is
# boarding or on the road; the office and crew see every van.
{
  echo
  echo "==================================================================="
  echo "  WHO MAY SEE WHERE A VAN IS (C5)"
  echo "==================================================================="
} | tee -a "$REPORT"
( cd .. && ./db/reset-dev.sh >/dev/null 2>&1 )
if [ "$QUIET" = "1" ]; then
  ./tests/integration/test_van_location_access.sh 2>&1 | strip_ansi >> "$REPORT"
else
  ./tests/integration/test_van_location_access.sh 2>&1 | tee >(strip_ansi >> "$REPORT")
fi

# 17 Nov: delete a terminal added by mistake; one in use is closed instead.
{
  echo
  echo "==================================================================="
  echo "  DELETE A TERMINAL ADDED BY MISTAKE"
  echo "==================================================================="
} | tee -a "$REPORT"
( cd .. && ./db/reset-dev.sh >/dev/null 2>&1 )
if [ "$QUIET" = "1" ]; then
  ./tests/integration/test_terminal_delete.sh 2>&1 | strip_ansi >> "$REPORT"
else
  ./tests/integration/test_terminal_delete.sh 2>&1 | tee >(strip_ansi >> "$REPORT")
fi

# Rev 721 S3: release of unpaid reservations, and the Paid mark that
# arrives after it (T53-T56, T61-T63). It fills the van to prove T63, so
# it takes the reset before it rather than after.
{
  echo
  echo "==================================================================="
  echo "  UNPAID RELEASE (rev 721)"
  echo "==================================================================="
} | tee -a "$REPORT"
( cd .. && ./db/reset-dev.sh --soon >/dev/null 2>&1 )
if [ "$QUIET" = "1" ]; then
  ./tests/integration/test_unpaid_release.sh 2>&1 | strip_ansi >> "$REPORT"
else
  ./tests/integration/test_unpaid_release.sh 2>&1 | tee >(strip_ansi >> "$REPORT")
fi

# Rev 603 R5a: door events against the passenger list.
{
  echo
  echo "==================================================================="
  echo "  DOOR CHECK (rev 603)"
  echo "==================================================================="
} | tee -a "$REPORT"
( cd .. && ./db/reset-dev.sh --soon >/dev/null 2>&1 )
if [ "$QUIET" = "1" ]; then
  ./tests/integration/test_door_check.sh 2>&1 | strip_ansi >> "$REPORT"
else
  ./tests/integration/test_door_check.sh 2>&1 | tee >(strip_ansi >> "$REPORT")
fi

# Rev 603 R6a: home pickup, booking to the stop at the pin.
{
  echo
  echo "==================================================================="
  echo "  HOME PICKUP (rev 603)"
  echo "==================================================================="
} | tee -a "$REPORT"
( cd .. && ./db/reset-dev.sh --soon >/dev/null 2>&1 )
if [ "$QUIET" = "1" ]; then
  ./tests/integration/test_home_pickup.sh 2>&1 | strip_ansi >> "$REPORT"
else
  ./tests/integration/test_home_pickup.sh 2>&1 | tee >(strip_ansi >> "$REPORT")
fi

# Rev 603 R7: operator disputes, recorded at the counter, decided by the
# Terminal Manager.
{
  echo
  echo "==================================================================="
  echo "  DISPUTES (rev 603)"
  echo "==================================================================="
} | tee -a "$REPORT"
( cd .. && ./db/reset-dev.sh --soon >/dev/null 2>&1 )
if [ "$QUIET" = "1" ]; then
  ./tests/integration/test_disputes.sh 2>&1 | strip_ansi >> "$REPORT"
else
  ./tests/integration/test_disputes.sh 2>&1 | tee >(strip_ansi >> "$REPORT")
fi

# Rev 603 R8: evidence retention (stills, GPS readings, chat images).
{
  echo
  echo "==================================================================="
  echo "  RETENTION (rev 603)"
  echo "==================================================================="
} | tee -a "$REPORT"
( cd .. && ./db/reset-dev.sh --soon >/dev/null 2>&1 )
if [ "$QUIET" = "1" ]; then
  ./tests/integration/test_retention.sh 2>&1 | strip_ansi >> "$REPORT"
else
  ./tests/integration/test_retention.sh 2>&1 | tee >(strip_ansi >> "$REPORT")
fi

# Rev 603 R9: driving flags -- the rules on the paper's sample trip
# (pure), then the pipeline from the phone's GPS readings.
{
  echo
  echo "==================================================================="
  echo "  DRIVING FLAGS (rev 603)"
  echo "==================================================================="
} | tee -a "$REPORT"
( cd .. && ./db/reset-dev.sh --soon >/dev/null 2>&1 )
if [ "$QUIET" = "1" ]; then
  python tests/test_driving_flags.py 2>&1 | strip_ansi >> "$REPORT"
  ./tests/integration/test_driving_flags.sh 2>&1 | strip_ansi >> "$REPORT"
else
  python tests/test_driving_flags.py 2>&1 | tee >(strip_ansi >> "$REPORT")
  ./tests/integration/test_driving_flags.sh 2>&1 | tee >(strip_ansi >> "$REPORT")
fi

# Rev 603 R10a: the Van Status Board.
{
  echo
  echo "==================================================================="
  echo "  VAN STATUS BOARD (rev 603)"
  echo "==================================================================="
} | tee -a "$REPORT"
( cd .. && ./db/reset-dev.sh --soon >/dev/null 2>&1 )
if [ "$QUIET" = "1" ]; then
  ./tests/integration/test_van_board.sh 2>&1 | strip_ansi >> "$REPORT"
else
  ./tests/integration/test_van_board.sh 2>&1 | tee >(strip_ansi >> "$REPORT")
fi

# A2Z's interview, 17 Dec 2026: one price per route, the missing 15 % by the
# camera, the 2 h 30 waiting limit, and trips with no Dispatcher.
for rule in one_price missing_share waiting_limit camera_only; do
  {
    echo
    echo "==================================================================="
    echo "  $(echo "$rule" | tr '[:lower:]_' '[:upper:] ') (interview, 17 Dec)"
    echo "==================================================================="
  } | tee -a "$REPORT"
  ( cd .. && ./db/reset-dev.sh --soon >/dev/null 2>&1 )
  if [ "$QUIET" = "1" ]; then
    ./tests/integration/test_${rule}.sh 2>&1 | strip_ansi >> "$REPORT"
  else
    ./tests/integration/test_${rule}.sh 2>&1 | tee >(strip_ansi >> "$REPORT")
  fi
done

sleep 1   # let the tee subshells finish flushing before counting

# 10 Nov alpha run: A2Z trip ticket Nº 0012223 replayed on the Day 1 data,
# five trips checked to the peso (docs/ALPHA_TEST_CASE_TRIP_TICKET.md).
{
  echo
  echo "==================================================================="
  echo "  TRIP TICKET (alpha test case, Day 1 data)"
  echo "==================================================================="
} | tee -a "$REPORT"
( cd .. && ./db/load-day1.sh >/dev/null 2>&1 )
if [ "$QUIET" = "1" ]; then
  python tests/integration/test_trip_ticket.py 2>&1 | strip_ansi >> "$REPORT"
else
  python tests/integration/test_trip_ticket.py 2>&1 | tee >(strip_ansi >> "$REPORT")
fi

# ── totals ────────────────────────────────────────────────────────────
P=$(grep -c '^  PASS' "$REPORT" || true)
F=$(grep -c '^  FAIL' "$REPORT" || true)
G=$(grep -c '^  GAP'  "$REPORT" || true)

{
  echo
  echo "==================================================================="
  echo "  TOTALS"
  echo "==================================================================="
  printf "    passed   %3d\n" "$P"
  printf "    failed   %3d\n" "$F"
  printf "    gaps     %3d\n" "$G"
  echo
  if [ "$F" -eq 0 ]; then
    echo "  No regressions. A failure-free run means role boundaries, policy"
    echo "  enforcement and state transitions all held."
  else
    echo "  ${F} regression(s) - review the FAIL lines above."
  fi
  if [ "$G" -gt 0 ]; then
    echo
    echo "  Unbuilt endpoints flagged this run:"
    grep '^  GAP' "$REPORT" | sed 's/^  GAP  /    - /' | sort -u
  fi
  echo
} | tee -a "$REPORT"

echo "Report written to: $(cd "$REPORT_DIR" && pwd)/$(basename "$REPORT")"
