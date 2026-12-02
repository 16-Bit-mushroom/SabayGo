---
name: run-sabaygo
description: "How to start and test SabayGo on this machine: ./run.sh and its flags, demo vs Day 1 data, one component at a time, the console web build, handset and camera-phone install, the live-trip seed scripts, and the journey test commands."
---

# Running SabayGo

Moved here from CLAUDE.md's "Running it" (the /doctor cleanup, 20 Nov; redone on
25 Nov's text), so it loads only when needed. The dev accounts and the fish-shell rule
stay in CLAUDE.md.

On a machine that is not set up yet, `./setup.sh` does the whole thing and
`docs/SETUP.md` explains it. Everything below assumes it has been run.

**`./run.sh` starts the whole system in one command** and is what the demo
uses. It resolves this machine's LAN address once and hands the same
address to every process — backend CORS, console, handset — because
four hand-maintained copies of an IP address is what broke the last demo.

```fish
./run.sh                      # db + backend + console
./run.sh --mobile             # also the passenger/Dispatcher app, on an attached device
./run.sh --mobile --edge      # and the camera phone: edge app over USB, then it reports over Wi-Fi
./run.sh --host 10.0.52.117   # force the address, when detection picks the wrong NIC
./run.sh --soon               # rebuild demo data, trip departs in 20 min
./run.sh --reset-db           # rebuild demo data; live trips dated from now
./db/load-day1.sh             # instead of the demo: A2Z's Day 1 setup (@a2z.dev accounts)
backend/venv/bin/python backend/scripts/seed_alpha.py   # then: ticket fares, TST-1023, more staff and passengers, 7 days of trips
backend/venv/bin/python backend/scripts/seed_live_now.py  # then: two trips on the road now, an audit case, a review case; GPS + phone left running
```

`002_demo_dataset.sql` seeds three **live trips dated from the moment of
the reset**, so reset shortly before a demo: `TRIP-A2Z-LIVE-BOARD`
(boarding, the dev dispatcher@, passenger@ holds a ticket; its list is
5),
`TRIP-A2Z-LIVE-DEPART` (departed, a no-show) and
`TRIP-A2Z-LIVE-SOON` (scheduled in 2 h, bookable). They are special trips
(template `NULL`) because `uq_trip_instance` is (template, date).

Ctrl-C stops everything it started; MySQL is left up. Each process logs to
`logs/`, so grep the log, never stream it.

The console is **built** (`flutter build web --release --pwa-strategy=none`)
and served from `operator_console/build/web` by `operator_console/tool/serve_web.py`
on port 3001 (it sends `Cache-Control: no-cache`, so a rebuild reaches every
browser on its next load), not started with `flutter run`. On this machine `flutter run
-d chrome` finds no Chrome (only `/usr/bin/chromium`) and `-d web-server`
opens the port but never accepts a connection. The build takes ~3.5 min
and is skipped on later runs unless `lib/` or `pubspec.yaml` changed. No
address is compiled in: the console dials port 8000 on the host its page
came from, so a new network needs no rebuild (25 Nov). Run `./run.sh`
once before a demo so the build is not on stage.

The handset app (`--mobile`) is built with `flutter build apk --debug`,
installed with `adb install -r` (keeps app data, so the Dispatcher stays
signed in) and launched before the launcher reports "up". It is not left
under `flutter run`: two of those at one phone queued on Flutter's
startup lock, and stopping the launcher killed both mid-Gradle with
nothing installed. An installed app outlives the launcher. When the
venue's network changes, type the laptop's new address on the phone
(Sign in > Server; `ServerAddress`) instead of rebuilding; the build's
address is only the starting value.

Piece by piece, when one component is being worked on:

```fish
# database
docker compose up -d
./db/reset-dev.sh              # clean state, trip departs tomorrow 05:30
./db/reset-dev.sh --soon       # departs in 20 min, so check-in is testable

# backend — 0.0.0.0, not localhost, or the phone cannot reach it
cd backend && source venv/bin/activate.fish
uvicorn app.main:app --host 0.0.0.0 --port 8000 --reload

# mobile, on a physical device over wireless adb
cd mobile
flutter run -d 192.168.1.2:5555 --dart-define=API_BASE_URL=http://192.168.1.8:8000/api/v1

# operator console
cd operator_console
flutter run -d chrome --dart-define=API_BASE_URL=http://localhost:8000/api/v1

# The live map needs no key or extra flag -- OpenStreetMap tiles via
# flutter_map. Internet access for the tiles is the only requirement.

# tests
cd backend && ./tests/integration/run_all_journeys.sh
python tests/integration/test_concurrency.py --requests 50
python scripts/tracking_simulator.py --trip TRIP-DEMO-00000001 --speed 30
```

Journey tests need the backend venv on `PATH` and `backend/.env`
exported: `test_notifications.py` and the release sweep in
`test_unpaid_release.sh` are run as plain `python` against the backend
package.
