# SabayGo: the system as built, for correcting the paper

*Written 30 Nov 2026 from the code only, read-only. Secrets in `.env` were not read or copied.*

**Which code this describes.** Branch `beta-run-fixes` at commit `66e1e5f` (pull request #34). That is `main` (`53705fa`) plus the two commits of 30 Nov. Items marked **[PR #34]** exist only on that branch until the pull request is merged. Everything else is also on `main`.

> **Update, 1 Dec 2026 (branch `fixed-fee-road-seats`, built on PR #34; migrations 042 and 043).** Three of the owner's decisions change what this summary says. Where they conflict with a section below, this box wins.
> - **Section 9, the 15 %.** A route trip's 15 % is now rate × seat capacity (14) × the full-route fare, owed with nobody aboard. Ecoland–Cotabato at its ₱363 fare gives ₱762.30, the most the operator pays. Passengers are income only, and route-trip fare lines can't be disputed. Rentals keep 15 % of their fee. The rule is the `fee_basis` setting, and earlier statements keep 'fares'.
> - **Section 6, road pickups.** These are now allowed. The passenger pays the driver, and each boarding after departure alerts the Terminal Manager. Nothing is priced.
> - **Section 8, live tracking.** Only the Terminal Manager (and admin) sees every van; the Cashier and Dispatcher no longer do. Every signed-in passenger sees the vans on the road with their seats left (`GET /tracking/road`, the app's "Vans on the road" screen). The trail stays with seat holders.
> - **Disputes.** Driving flags only: no fare line can be disputed any more (old fare-line disputes keep their records). The Dispatcher app's and the Money page's line dispute buttons are gone.
> - **Section 4, the data model.** Migration 044 removed what nothing used: the tables `cash_remittances`, `van_photos` and `yolov8_audit_logs` (39 tables now), the push columns, old list values and three unread settings.
> - Paper wording: `docs/MANUSCRIPT_CORRECTIONS.md` §25 and §26.

**Labels.** IMPLEMENTED: built and running. PARTIAL: built, but with a condition or gap stated. NOT IMPLEMENTED: absent from the code. DESIGNED ONLY: written down, not built. Paths are relative to the repository root.

---

## 1. Overview

SabayGo books seats on UV Express vans that run fixed routes out of a terminal, for A2Z Transport Cooperative in Davao City. A passenger reserves a seat in an Android app and receives a booking code. Payment is in cash only: the passenger pays the Dispatcher at the terminal, and the Dispatcher marks the seat Paid in the app. A reservation nobody pays for is released 30 minutes before departure. The cooperative's office works in a web console. There, the Terminal Manager sets up terminals, routes, fares, vans, staff and the timetable, assigns vans and Dispatchers, and reviews records, while the Cashier records the terminal fees each van owes and starts trips. A trip cannot start until its terminal fees are recorded: A2Z's 15 %, the ₱75 DCOTT ticket, and the ₱50 daily parking. A phone fixed in each van, with a door camera, counts people crossing the door with a pretrained person detector. Those counts are checked against the passenger list before departure, and the van is held to its 14 seats. The same phone sends GPS readings, which give each van's place on its route, arrival estimates and driving flags. A trip whose phone could not watch it is marked Unaudited and never given an invented count. SOS alerts, chat, special trips (a whole van rented) and home pickups for elderly or disabled passengers are included.

| Part | Folder | What it is | Status |
|---|---|---|---|
| Backend API | `backend/` | FastAPI (Python), MySQL 8 | IMPLEMENTED |
| Passenger and Dispatcher app | `mobile/` | Flutter, Android (also runs in a browser for tests) | IMPLEMENTED |
| Office console | `operator_console/` | Flutter Web, for the Terminal Manager and Cashier | IMPLEMENTED |
| In-van phone app | `edge_app/` | Native Kotlin, Android | IMPLEMENTED |
| Model evaluation | `ai_service/` | Python harness only; no server since 16 Oct | IMPLEMENTED |

---

## 2. Roles and screens

**How accounts are made.**
- **Passengers** register themselves in the app (`POST /auth/register`, `backend/app/api/v1/auth.py:96`). The role is fixed to passenger in `backend/app/application/identity/register_passenger.py:89`.
- **Staff** (Dispatcher, Cashier, Terminal Manager) are created by the Terminal Manager in the console's Setup › Staff (`POST /fleet/crew`, guard `MANAGER`, `backend/app/api/v1/fleet.py:601`). The role must be one of those three (`fleet.py:546`).
- **Admin:** the role exists (`backend/app/domain/enums.py:19`) and passes every office guard (`backend/app/api/v1/deps.py:70-75`). No endpoint creates one, and no seed file contains one. An admin account can only be made directly in the database.
- **Operator** (the van owner, who always drives): a row in `operators` with **no login**. Created in Setup › Operators & vans, or by file import.

| Role | Where | Can | Cannot |
|---|---|---|---|
| Passenger | App: Home, Trips, Chat, Updates, Profile, SOS (`mobile/lib/views/passenger_main_screen.dart:199-224`) | Search and book seats; press "I'm here to pay"; cancel an unpaid seat; rent a van (special trip); book a home pickup for someone else; see the van of their own trip on a map; chat with the Dispatcher; raise an SOS | Pay in the app; cancel a paid seat; reschedule; see other vans |
| Dispatcher | App: trips, passenger list, walk-in, Messages, Alerts, End shift (`mobile/lib/views/dispatcher/`) | Find a reservation by name or code and mark it Paid; list walk-ins; cancel a seat at the passenger's request or clear a no-show's unpaid seat; tap Depart and Arrived; fix or explain an unlisted boarding; add themselves as crew; record a dispute; place the door line on the phone | Set fares or rules; record terminal fees; start a trip |
| Terminal Manager | Console, every page (`operator_console/lib/core/layout/operator_shell.dart:94-132`) | Set up terminals, routes, fares, trip schedules and rules (manager-only Setup steps, `operator_console/lib/modules/setup/setup_status.dart:11-19`); validate operators, vans and staff; post trips; assign vans and Dispatchers; override the fee block with a reason; void a trip; review starts, boarding audit and driving flags; decide disputes; see door stills; manage phones | Record the Cashier's receipt of the 15 % (guard `CASHIER`, `deps.py:73-75`) |
| Cashier | Console, minus the manager-only pages (Door cameras, Trip Schedules, Review Starts, Boarding Audit, and the Terminals, Route, Fares, Trip Schedules and Rules steps of Setup) | Record terminal-fee payments; start trips; assign a van and Dispatcher as backup (the Terminal Manager is alerted); record a dispute; check phones out and back in; see the Van Status Board, Money, Special Trips | Override, void, decide disputes, edit rules or validate records |
| Admin | Console | Everything the office roles can | No screen of its own |

---

## 3. Workflows as the code runs them

**Booking and the reservation lock — IMPLEMENTED.**
- The passenger picks a trip and a destination. The server reserves one of the trip's seat slots in one transaction.
- `seat_repository.allocate_seat()` locks the whole candidate window with `SELECT … FOR UPDATE` (deliberately coarse; see its docstring), so the same seat cannot be reserved twice.
- The reservation is `confirmed` and `unpaid`, has a booking code, and is not yet on the passenger list.
- Passengers can book only `advance_booking_open_days` (7) days ahead (`backend/app/application/booking/reserve_seat.py:229`).
- Seat numbers are internal slots and never shown.
- *Technical detail:* capacity 14 (`default_seat_capacity`). `advance_booking_seat_cap` defaults to the trip's capacity (migration 007).

**Cancellation and rescheduling — IMPLEMENTED (cancellation); NOT IMPLEMENTED by design (rescheduling).**
- The passenger cancels in the app, and only while the seat is unpaid.
- The Dispatcher cancels at the passenger's request in chat, returning any cash already taken, or clears an unpaid seat whose passenger never came.
- Both close when the trip's list locks: the Cashier records the payment, or the van departs, whichever is first.
- There is no refund, credit or reschedule: an unpaid seat is cancelled and booked again (`backend/app/application/booking/cash.py`, module docstring; route `POST /bookings/{id}/cancel`, `bookings.py:508`).
- No "reschedule" exists anywhere in `backend/app`.
- *Technical detail:* `cancel_reason` is one of `passenger`, `passenger_asked_dispatcher`, `forgot_to_cancel` or `auto_release`.

**Release of unpaid reservations — IMPLEMENTED.**
- A job runs every 60 s (`backend/app/main.py:62`).
- At `unpaid_cutoff_min` (30) minutes before departure, it cancels each unpaid seat with `auto_release` and no person named, and tells the passenger.
- Each passenger is reminded once, one cutoff-length earlier (60 minutes before departure).
- A paid seat is never touched, and pressing "I'm here to pay" does not save a seat (`backend/app/application/booking/unpaid_release.py`).

**"I'm here to pay" and cash payment — IMPLEMENTED.**
- **"I'm here to pay"** (`mobile/lib/views/reservations/reservation_screen.dart:397`): the passenger taps it at the terminal.
  - The app sends the phone's position (`POST /bookings/{id}/check-in`). The server computes the distance itself and stores a `check_ins` row with both the coordinate and the distance.
  - The Dispatcher's list shows that passenger first.
  - It is a heads-up, not a gate (`backend/app/application/operations/check_in.py`).
  - *Technical detail:* the terminal's `geofence_radius_m`, or `default_geofence_radius_m` (150 m); window `checkin_window_minutes` (45) before the passenger's own stop time.
- **Mark Paid:** the Dispatcher finds the seat by name or booking code and taps Mark Paid. In the database:
  - `bookings.payment_status` becomes `paid`, with `paid_at` and `paid_by`;
  - `status` becomes `checked_in`, because paying is the check-in;
  - the passenger receives "Paid: your seat is confirmed".
  - The seat now counts as Booked income (`cash.py:225-262`).
  - A Paid mark that syncs after the release restores the seat if one is free, and otherwise alerts the Terminal Manager.

**Walk-in passengers — IMPLEMENTED.** The Dispatcher lists a passenger who pays at the van, with a destination (`mobile/lib/views/dispatcher/walk_in_screen.dart`). The row is a `bookings` row of type `walk_in`, already paid when it is created. A name is optional.

**Special trips (renting a whole van) — IMPLEMENTED.**
- A passenger requests one in the app (date, pickup, destination, up to 14 people), or the office enters a counter request.
- Approving it agrees the fee, with a note, and creates a trip with no route.
- The fee must be recorded before Start, and no override lifts that (`backend/app/application/operations/special_trips.py`).
- The only driving flag on a rental is overspeed against `special_trip_speed_kmh`, which ships unset, so no rental is flagged.

**Home pickups — PARTIAL (off until configured).**
- A relative books two seats, theirs and the passenger's, with a pin and a note, and pays both fares in cash at the terminal. The van stops at the pin (`backend/app/application/booking/home_pickup.py`).
- The pin is accepted only within `home_pickup_max_route_m` of the route. That setting ships empty, so home pickup is not offered until A2Z sets it.
- The wait allowed at the pickup is `home_pickup_wait_minutes` (10).

**Trip creation — IMPLEMENTED.**
- **From the timetable:** trips are made from `schedule_templates` (route, time, days of the week) some days ahead, with no van and no Dispatcher. A unique key per template and day prevents duplicates (`backend/app/application/scheduling/generate_trips.py`; `days_ahead` up to 30, `config.py:813`).
- **Post a trip:** the Terminal Manager posts a single departure (`POST /config/trips/special`, `config.py:846`). The server refuses only a past departure.
  - [PR #34] The day comes from a calendar running from today to a year ahead, with past days greyed out.
  - [PR #34] A trip more than 7 days away shows when booking opens (`operator_console/lib/modules/trip_monitor/post_trip_box.dart`).
- Settings are copied onto each trip when it is made, so later changes do not alter terms already booked.

**Assignment and Start — IMPLEMENTED** (`backend/app/application/operations/trip_lifecycle.py`, docstring).
- **Assign:** the Terminal Manager, or the Cashier as backup, at the van's turn. Only a validated van, operator and Dispatcher can be assigned. It is refused while the van owes terminal fees on any statement.
- **Start:** the Cashier or the Terminal Manager.
  - Opens `start_opens_minutes` (30) before departure.
  - Needs a van and a Dispatcher assigned, and the trip's statement owing nothing, unless the trip was overridden.
  - Copies the operator's name, licence and the plate onto the trip.
  - Warns, without blocking, on an expired licence or a missing phone.

**Departure — IMPLEMENTED (by a person); PARTIAL (by GPS).**
- The Dispatcher, Cashier or Terminal Manager taps Depart. This locks the list and marks every paid seat `boarded` and every unpaid one `no_show`.
- Depart is refused while more people are aboard than listed (section 6).
- **GPS fall-back:** when the van leaves the terminal zone with a boarding counted and nobody started it, the system starts and departs the trip and holds it for review. This needs `depart_zone_radius_m` and `depart_readings`, which ship empty, so automatic departure is off until a site survey sets them.

**Arrival — IMPLEMENTED.** The Dispatcher taps Arrived. Alternatively, after departure, the phone counts the last person off, which completes the trip (`backend/app/application/edge/capacity.py`).

**Terminal fees and the statement — IMPLEMENTED.** One statement per van per day (section 9). The Dispatcher hands the fees to the Cashier, who records them as a payment (`POST /statements/{remittance_id}/payments`). The operator's share is recorded beside them and blocks nothing.

**Terminal-fee override — IMPLEMENTED.**
- Only the Terminal Manager can override, and must write a reason (`payment_override_by`, `_at`, `_note`). The override lifts this one trip's fee block, for both assignment and Start. The trip's `payment_status` becomes `overridden`.
- [PR #34] Once the van's statement is paid, it becomes `paid`, and the override stays on record. The console's trip panel shows "Let go before its fees by {name}, {time}: '{reason}'" (`backend/app/application/finance/statement.py`, settle loop; migration 041).

**Voiding a trip — IMPLEMENTED.**
- Only the Terminal Manager can void a trip, with a reason (`POST /trips/{id}/void`, `operations.py:485`). A rental's request closes with its trip.
- A voided trip owes no DCOTT ticket. Its van still pays the day's ₱50 parking (the owner's decision of 30 Nov; no code change was needed).
- [PR #34] A passenger holding a seat on a voided trip sees "Trip cancelled by the cooperative" and is directed to the terminal office (`mobile/lib/views/reservations/reservation_screen.dart`).

**Phone check-out and return — IMPLEMENTED.**
- Phones come from a pool kept in the office (`edge_devices`: `in_office`, `checked_out`, `retired`). Check-out creates a `device_checkouts` row with the van and the Dispatcher; return stamps it (`POST /devices/{id}/return`, `devices.py:305`).
- [PR #34] The office picks the **trip**, and the van and Dispatcher come from it. Each phone card shows the trip it is counting for, with a warning when the trip's Dispatcher is not the person who took the phone.
- On `main`, the van and the Dispatcher are chosen separately.

---

## 4. Data model

**39 tables** since migration 044 (1 Dec; 42 before): 38 for data, plus `schema_migrations`, which records the migrations. This was counted from `information_schema` on a database built by all 41 migrations (`001` to `041_override_paid`); there are no views. "Links to" lists each table's foreign-key targets.

| Table | Purpose | Links to | ENUM values / notes |
|---|---|---|---|
| `users` | Every sign-in account | — | role `passenger, dispatcher, terminal_manager, cashier, admin`; account_status `active, suspended, inactive` |
| `passenger_profiles` | A passenger's details | users | gender `male, female, other, undisclosed` |
| `passenger_settings` | Notification choices | users | |
| `saved_destinations` | A passenger's saved places | users, terminals | |
| `staff_profiles` | Staff details, validation | users, terminals, data_transfers | employment_status `active, suspended, inactive` (shown Active / Suspended / Inactive [PR #34]); validation_status `pending, validated, rejected, suspended` |
| `operators` | Van owners (no login) | users, data_transfers | membership and validation status |
| `vans` | Fleet; photos as four URL columns | operators, routes, edge_devices, users, data_transfers | operational_status `active, maintenance, inactive` |
| `terminals` | Terminals with coordinates and geofence radius | — | `geofence_radius_m` NULL means the default |
| `routes` | LTFRB routes | — | |
| `route_stops` | A terminal's position on a route | routes, terminals | |
| `route_stretches` | Per stretch: speed limit, expected time, stop zone | route_stops | `stop_zone_radius_m` default 100 |
| `fare_matrix` | Fare from one stop to a later stop, with effective date | routes | |
| `schedule_templates` | Timetable (Trip Schedules) | routes | |
| `trips` | One dated departure | routes, schedule_templates, vans, users | status `scheduled, boarding, departed, completed, cancelled`; payment_status `unpaid, paid, left_unpaid, overridden`; audit_status `audited, unaudited`; unaudited_reason `no_phone, silent_at_start, lost_en_route, lens_blocked`; departure_source `dispatcher, staff, gps`; start_mode, start_review_status |
| `trip_legs` | Legs of a trip | trips | Written when a trip is made, and read at once to build its seat slots (`generate_trips.py`) |
| `seat_inventory` | Seat slots per leg | trips, bookings | status `available, held, booked` (`held` is the reservation lock's claim step) |
| `bookings` | Seats: app reservations and walk-ins | trips, users | booking_type `app, walk_in`; status `confirmed, checked_in, boarded, completed, cancelled, no_show`; payment_status `unpaid, paid` |
| `check_ins` | "I'm here to pay" positions and distances | bookings, terminals | |
| `assisted_pickups` | Home pickups | bookings, trips, users, messages | status `requested, activated, arrived, boarded, no_show, cancelled` |
| `special_trip_requests` | Van rentals | trips, users | status `requested, approved, rejected, completed, cancelled` |
| `remittances` | The van's statement for a day | operators, vans, users | status `open, settled` |
| `remittance_lines` | Fare lines of a statement | remittances, trips, terminals, special_trip_requests | income_group `booked, walk_in` |
| `disputes` | Operator disputes | trips, remittances, remittance_lines, driving_events, users | subject `fare_line, driving_flag`; outcome `upheld, rejected, adjusted` |
| `edge_devices` | The phone pool | users | status `in_office, checked_out, retired` |
| `device_checkouts` | Who has which phone, on which van | edge_devices, vans, users | |
| `device_heartbeats` | Phone status reports | edge_devices | |
| `passenger_events` | Door events and their hash chain | trips, bookings, edge_devices, users | match_status `matched_booking, matched_log, unlisted`; resolution `not_needed, pending, listed, explained` |
| `held_door_events` | Door events of a van with no trip waiting | edge_devices, vans | |
| `non_passenger_moves` | "Not a passenger trip" moves | trips, vans, edge_devices, users | reason `errand, fuel_or_repair, other` |
| `trip_location_pings` | GPS readings | trips, vans | |
| `driving_events` | Driving flags | trips, users | flag_type `overspeed, slow_stretch, unscheduled_stop, en_route_stop` |
| `notifications` | In-app notices (polled; no push) | users | |
| `conversations`, `messages` | Chat | trips, users | kind `passenger_dispatcher, office` |
| `sos_alerts`, `sos_alert_dispatches` | SOS and one row per text-message attempt | trips, users | dispatch status `sent, failed, skipped` |
| `cooperative_policies` | Rules & Settings, with history | users | |
| `data_transfers` | Import/export log | users | |
| `schema_migrations` | Which migrations ran | — | Bookkeeping |

---

## 5. Edge app and door camera

**What it does, plainly.** A phone mounted in the van watches the door, either through its own camera or through a Tapo camera above the door. Each time a person crosses a line drawn across the doorway, the phone records "boarded" or "alighted" with a pixelated photo, and sends it to the server when it has signal. No video leaves the van.

- **Detector — IMPLEMENTED.**
  - The model is YOLOv8n with Ultralytics' COCO weights, not retrained, and only the person class counts.
  - A box counts at a person score of 0.45 or more, and overlapping boxes merge at an IoU of 0.50 (`edge_app/.../vision/Detector.kt`; the same rule as `ai_service/inference.py`).
  - Input is 320 px by default (the first entry of `Link.MODELS`, `edge_app/.../link/Link.kt:57`), with 416 selectable. It runs on the CPU in half precision (`count/Pipeline.kt:156`).
  - *Technical detail:* LiteRT files `yolov8n_320.tflite` and `yolov8n_416.tflite`, exported by `edge_app/tools/export_models.sh`.
  - [PR #34] The person-only files `yolov8n_person_*.tflite` are in the app and on its Benchmark screen, but counting does not use them. They give identical counts (`docs/benchmarks/person_only_2026-11-30.md`).
- **Tracker — IMPLEMENTED.** ByteTrack follows each person across frames; the track number is never an identity (`track/ByteTrack.kt:66-71`).
  - *Technical detail:* high and new-track thresholds 0.45, low 0.1, match cost 0.8, a lost track kept 1.0 s.
- **Camera — IMPLEMENTED.**
  - **Tapo C110:** the camera joins the phone's hotspot. The phone finds it by trying its ONVIF (2020) and RTSP (554) ports, reads the H.264 stream at 1280 × 720 and 15 fps, and analyses frames at 640 × 360 (`count/TapoCamera.kt`).
  - A stream that errors, or sends no frame for 15 s, is closed and reopened 5 s later; no frames are invented meanwhile.
  - **Phone-camera fallback:** still in the code (CameraX, `count/Pipeline.kt`, `CountingService.kt`).
- **Door line and seat mask — IMPLEMENTED.**
  - The Dispatcher places the line on the phone's screen. A crossing is a change of side (`track/DoorLine.kt`).
  - A box centred inside the driver's-seat mask is ignored. The default mask is the top-left 30 % × 40 % of the frame.
- **Pixelated stills — IMPLEMENTED.** Every person box is pixelated (12-pixel blocks, JPEG quality 75), and the door line and the crossing box are drawn on top. The still's SHA-256 is sent with the event (`count/Stills.kt:17-55`).
- **Hash chain — IMPLEMENTED (computed by the server).**
  - Each event's hash covers its fields, the still's hash and the previous event's hash. The first event chains from SHA-256 of "sabaygo:" + the trip id.
  - The chain still verifies after a still is deleted (`backend/app/application/edge/chain.py`).
  - Signing events on the phone is NOT IMPLEMENTED.
- **Offline queue — IMPLEMENTED.**
  - Everything waits in an SQLite outbox on the phone and is sent every 5 s.
  - A row the server refuses for good is set aside, not deleted (`link/Outbox.kt`).
  - Uploads are idempotent (`backend/app/application/edge/ingestion.py`).
- **Status report — IMPLEMENTED.** Sent every 30 s: battery, temperature, charging, camera, GPS, detection rate and covered lens (`count/CountingService.kt:88-89, 203`).
- **Silent phone — IMPLEMENTED.**
  - A phone with no report within `heartbeat_gap_seconds` (120) is silent. A server job checks every 60 s and alerts at once (`main.py:68`).
  - The trip is marked only when the gap is final (`edge/evidence.py`).
- **Covered camera — IMPLEMENTED.**
  - The frame is sampled every 0.5 s. The lens counts as covered after 15 s of a near-black and nearly even picture: mean brightness below 0.04 and spread below 0.02 (`count/Stills.kt:61-80`).
  - Both conditions are required, so a dark cabin at night with lit windows is not taken for a covered lens.
- **Foreground service — IMPLEMENTED.**
  - The phone's work runs as a foreground service of the camera and location types, so it keeps going behind the lock screen. It must be started visibly, because Android 14 forbids starting a camera service from the background.
  - When the server says not to count, the model runs only while the screen is on, so the door line can be placed (`CountingService.kt:43-60`, `Pipeline.kt`).
  - GPS is read every second (`CountingService.kt:158`).

---

## 6. Before departure, and capacity

- **The check that can hold Depart — IMPLEMENTED.**
  - Before departure, each boarding the phone saw uses up one paid seat or one listed walk-in, oldest first. A boarding left over is *unlisted*.
  - "Aboard" is boardings minus alightings, minus the Dispatcher once they mark themselves crew. "Listed" is the paid seats, minus home-pickup seats not yet boarded, plus explained boardings.
  - More aboard than listed stops Depart. Fewer is a no-show and needs nothing.
  - There is no time window for matching (`backend/app/application/edge/checking.py`).
- **What the Dispatcher can do — IMPLEMENTED.** List the extra person with a destination, which makes them a walk-in, or type a reason. Either releases Depart.
- **If the van leaves anyway — IMPLEMENTED.** By GPS, or when an offline phone uploads later, the system raises "Departed with more aboard than listed".
- **The 15th person — IMPLEMENTED.**
  - Each time the door count rises above the trip's `seat_capacity` (14), the crossing event raises a "Capacity Alert" to the Terminal Manager, the Cashier and the trip's Dispatcher. That is once per crossing, before or after departure, with the time and the general place on the route (`backend/app/application/edge/capacity.py`).
  - It alerts and does not block.
  - The camera's count prices nothing.
- **Unaudited — IMPLEMENTED.** The trip is marked Unaudited for one of four reasons (`edge/evidence.py`):
  - `no_phone`: no phone out with the van at Start;
  - `silent_at_start`: last report older than 120 s, or none;
  - `lens_blocked`: covered lens or camera not working;
  - `lost_en_route`: a gap in reports during the trip that the phone's stored reports don't cover.
  - The statement then counts only the passenger list. Nothing the camera says is held against the trip, and service always continues.
- **A roadside pickup after the terminal zone** is neither flagged nor priced. This is a disclosed limitation (CLAUDE.md, domain invariants).

---

## 7. NAHGM (GPS monitoring)

- **GPS readings — IMPLEMENTED.** The in-van phone reads GPS every 1 s while it is out with a van, and uploads the readings through its outbox every 5 s.
  - There is no tracking-interval setting: the one that existed was never read, and migration 044 removed it.
  - The map calls a van stale after `tracking_stale_after_seconds` (120) (`nahgm.py:204`).
- **Place on the route — IMPLEMENTED.** The nearest terminal by haversine distance gives the van's position along the route (`backend/app/application/tracking/nahgm.py`, docstring).
- **Stop zone, and "reached" — IMPLEMENTED.** A van is at a stop while inside its zone. The radius is chosen in this order:
  - the route's `stop_zone_radius_m` once its stretches are set (column default 100 m);
  - otherwise the terminal's own radius;
  - otherwise `default_geofence_radius_m` (150 m) (`nahgm.py:302-321`).
- **Driving flags — IMPLEMENTED; overspeed and slow stretch PARTIAL.** Rules are in `backend/app/application/tracking/driving.py` and the thresholds in `flags.py:192-200`. A flag is "for review, not proof of misconduct".
  - **overspeed:** above the stretch's speed limit for `overspeed_seconds` (10) or more.
  - **slow_stretch:** a stretch took more than 1 + `slow_tolerance_pct` (25 %) = **1.25 ×** its expected time, less any declared home-pickup wait.
  - **unscheduled_stop:** at or below `standstill_kmh` (2 km/h) for more than `stop_seconds` (120 s), away from every stop zone.
  - **en_route_stop:** the same, but 120 s or shorter; recorded, not flagged.
  - Readings more than 120 s apart break an episode.
  - Overspeed and slow stretch need the route's stretches (speed limits, expected times), which the Terminal Manager has to set. Until then only stops are flagged.
- **Who is told — IMPLEMENTED.** A new flag alerts the Terminal Manager and the trip's Dispatcher once, with its general place. An en-route stop alerts nobody.
- **Overload alerts come from the camera count, not from NAHGM.** NAHGM only supplies the general place written on the alert (`capacity.py`).

---

## 8. Live tracking and ETA

- **Who can see a van — IMPLEMENTED** (`backend/app/application/tracking/access.py`):
  - the office and crew (Dispatcher, Terminal Manager, Cashier, admin) are allowed to see every van, live and afterwards (`GET /tracking/fleet`, guard `CREW`, `backend/app/api/v1/tracking.py:23, 136`). On screen, only the console's Overview map shows them. **The Dispatcher's app has no map:** the only live map, `mobile/lib/views/tracking/live_map_screen.dart`, opens from the passenger's reservation screen (`reservation_screen.dart:445`). For the Dispatcher, this is PARTIAL: allowed by the server, not offered in the app;
  - a passenger sees only the van of a trip they hold a seat on, and only while it is boarding or on the road;
  - nobody who is signed out sees any van.
  - A share link for family is NOT IMPLEMENTED. A relative who booked a home pickup holds the seats, so they qualify as a passenger.
  - **The owner's decision (1 Dec): only the Terminal Manager and passengers see the live map.** The code does not follow it yet. The Cashier sees the console's Overview map, and the server would also give the Dispatcher and the admin every van's position.
- **ETA — IMPLEMENTED, with a known limitation.**
  - `GET /trips/{id}/position` returns `etas` per stop ahead (`backend/app/api/v1/tracking.py:59-61, 101`). The passenger's live map and the console's fleet map show them.
  - The estimate sums straight-line hops between stops, so with an accurate speed it runs early by about a quarter of the remaining time. The next stop drops out once the van is past half the straight-line distance to it (`docs/benchmarks/nahgm_2026-11-16_1527.txt`; `docs/KNOWN_ISSUES.md`).
  - Brief rev 721 places the passenger's ETA out of scope (`docs/MANUSCRIPT_CORRECTIONS.md` §18).

---

## 9. Remittance and terminal fees

**In plain words.** From the cash a van's trips collect in a day, the cooperative takes three terminal fees: 15 % of the fares, a ₱75 DCOTT ticket for each trip, and ₱50 parking once a day. The rest is the operator's share. The Cashier records what is handed over. A trip cannot start, and the van gets no next trip, while terminal fees are owed. Disputed amounts are left out of what blocks.

- **Formula — IMPLEMENTED** (`backend/app/application/finance/statement.py`, `recompute`):
  - Terminal fees owed = rate × (B + W) + DCOTT ticket × trips counted + parking (once per van per day).
  - Operator share owed = max(B + W − terminal fees, 0).
  - Due = terminal fees + held share − settled − disputed.
  - Here B is the fares of paid app seats and W is the fares of listed walk-ins.
- **Rate — IMPLEMENTED, configurable.** `remittance_rate_pct` is 15.00, editable in the console's Rules & Settings and copied onto each trip when it is made.
- **Fee types — IMPLEMENTED.** `dcott_ticket_fee` ₱75.00 per trip with a van; `parking_fee` ₱50.00 per van per day, charged when the statement opens, including on a day whose only trip is voided.
- **Statement — IMPLEMENTED.** One per van per day (`remittances`, status `open` or `settled`), with fare lines (`remittance_lines`, income group `booked` or `walk_in`), the operator's share given and returned, and disputes.
- **Trip `payment_status` values:** `unpaid`, `paid`, `left_unpaid` (the system started a trip whose fees were not recorded) and `overridden`. Since 20 Nov a `left_unpaid` trip becomes `paid` when its statement is paid; [PR #34] `overridden` does the same.

---

## 10. Requirements as built

| Item | Value | Evidence |
|---|---|---|
| Flutter / Dart | Flutter 3.47.9 used; Dart SDK `^3.12.1` | `flutter --version`; `mobile/pubspec.yaml:8` |
| Key app packages | flutter_map ^8.3.2, latlong2 ^0.10.1, geolocator ^13.0.2, http ^1.6.0, provider ^6.1.2, flutter_secure_storage ^9.2.2, sqflite ^2.4.1, connectivity_plus ^6.1.0, image_picker ^1.2.3 | `mobile/pubspec.yaml` |
| Backend | Python 3.14.10 (venv); fastapi ≥0.115, uvicorn ≥0.32, SQLAlchemy[asyncio] ≥2.0.36, asyncmy ≥0.2.9, pydantic ≥2.9, PyJWT ≥2.9, bcrypt ≥4.2, httpx ≥0.27 (minimums, not pinned) | `backend/requirements.txt` |
| Database | MySQL 8.0.46 (Docker image `mysql:8.0`); times stored as Manila local time | `docker-compose.yml:3`; `SELECT VERSION()` |
| Edge app | Kotlin, JVM 17; compileSdk 36, **minSdk 29 (Android 10)**, targetSdk 35; CameraX 1.6.2; LiteRT 2.3.0 (+GPU); Media3 1.11.1 (RTSP) | `edge_app/app/build.gradle.kts` |
| Passenger/Dispatcher app | minSdk = Flutter's default, 24 (Android 7.0) | `mobile/android/app/build.gradle*:22`; Flutter's `FlutterExtension.kt:26` |
| Model tooling | Ultralytics 8.4.215 (evaluation); 8.4.157 with litert-torch (export) | `ai_service/venv`; `edge_app/tools/export_models.sh` |
| What the in-van phone needs | Android 10+, GPS, a camera or a Tapo C110 on its hotspot, mobile data, vehicle power; foreground-service camera and location permissions | `CountingService.kt`; `edge_app/README.md` |
| Measured phone | realme 8 5G (Dimensity 700, 8 GB) | `docs/benchmarks/edge_sweep_2026-10-18.md` |

---

## 11. External services and costs

| Service | Used? | Account / key / cost | Evidence |
|---|---|---|---|
| OpenStreetMap tiles | **Yes**, both maps | No key; OSM's tile usage policy applies; ODbL attribution shown | `tile.openstreetmap.org` in both apps |
| Twilio SMS | **Optional**, for SOS only if `SMS_PROVIDER=twilio` | Account, key and paid plan (a trial texts only verified numbers) | `backend/app/infrastructure/clients/sms_client.py`; `config.py:53` (default `disabled`) |
| Android SMS gateway | **Optional**, `SMS_PROVIDER=android_gateway` | The cooperative's own phone and SIM; no per-message charge from the code's side | `sms_client.py` |
| Firebase / FCM | **No.** No SDK in either app, and since migration 044 no push columns | — | `backend/app/application/notifications/service.py` |
| Google Maps | **No** | — | no dependency |
| PayMongo / online payment | **Removed** (migration 032) | — | no reference in code |
| Ultralytics weights | Downloaded once at export or evaluation | No account. The Ultralytics licence (AGPL-3.0 unless an enterprise licence is bought) is a question for the team (end of file) | `export_models.sh` |

---

## 12. Security and privacy as coded

- **Sign-in — IMPLEMENTED.** Email and password, for every role.
  - The server issues a signed JSON Web Token (HS256) that lasts **12 hours** by default (`backend/app/config.py:34-35`). Nothing in `.env` changes that.
  - No refresh token was found in `app/core/security.py`. The apps keep the token in secure storage.
- **Passwords — IMPLEMENTED.** bcrypt hashing with 12 rounds (`backend/app/core/security.py:16-21`).
- **Role checks — IMPLEMENTED.** Each endpoint names who may call it; for example `MANAGER`, `OFFICE` and `CASHIER` in `backend/app/api/v1/deps.py:70-75`.
- **Retention — IMPLEMENTED.** An hourly job (`main.py:71`) deletes pixelated door stills and raw GPS readings after `retention_days` (30). That value shipped empty in migration 021 and was set to 30 in 024.
  - Kept longer, until a person has looked: a still of an unresolved unlisted boarding; everything of a trip with an open dispute; the readings behind an unreviewed driving flag.
  - A deleted still keeps its hash.
  - Chat images have their own period, `chat_image_retention_days` (30) (`backend/app/application/edge/retention.py`).
  - **CANNOT DETERMINE FROM CODE:** any retention for notifications, bookings or statements; no deletion job was found for them.
- **What leaves the van:**
  - door events (type, time, GPS, occupancy, track number, still hash);
  - pixelated stills;
  - GPS readings;
  - status reports.
  - No video.
- **Who sees stills:** only the Terminal Manager (`GET /door-events/{id}/snapshot`, `edge/boarding_audit.py`).

---

## 13. Deployment and testing

- **Where it runs today:** one laptop on the local network runs MySQL, the backend and the console (`./run.sh`). Phones type the laptop's address at sign-in, or connect over USB with `usb_phones.sh`.
  - A cloud deployment is **DESIGNED ONLY** (`docs/DEPLOYMENT.md`). Nothing is deployed.
- **Journey tests:** these are counts of **assertions** ("checks"), not of journeys. Each PASS line in the report is one assertion. The full suite, `backend/tests/integration/run_all_journeys.sh`, runs 21 scripts: three role journeys plus 18 feature scripts. One more script exists outside it, `test_group_f`; the three older ones were deleted on 1 Dec.

| Report | Passed | Failed | Gaps |
|---|---|---|---|
| `journeys_20261103_154759.txt` (3 Nov) | **1,070** | 0 | 0 |
| `journeys_20261110_104043.txt` (10 Nov) | **1,149** | 0 | 0 |
| `journeys_20261120_192956.txt` (20 Nov, newest on `main`) | 1,283 | 0 | 0 |
| `journeys_20261130_192903.txt` (30 Nov, [PR #34]) | **1,295** | 0 | 0 |

- **How to reproduce:** run `./db/reset-dev.sh --soon`, then `backend/tests/integration/run_all_journeys.sh` against a running backend. The totals are at the end of the report in `docs/test-reports/`.
  - The 30 Nov run used the scratch database, `SABAYGO_DB=sabaygo_t` with a backend on port 8001.
- **Other tests:**
  - passenger/Dispatcher app `flutter test`: 169 passed (30 Nov);
  - console `flutter test`: 1 passed;
  - edge app `./gradlew :app:testDebugUnitTest`: 15 passed (30 Nov);
  - backend `tests/test_driving_flags.py` and `ai_service/eval/test_*.py` exist, but were not run for this summary.

---

## 14. Implemented vs not implemented

| Feature | Status | Evidence |
|---|---|---|
| Seat reservation with reservation lock, booking code | IMPLEMENTED | `seat_repository.py`, `reserve_seat.py` |
| Cash payment marked by the Dispatcher | IMPLEMENTED | `booking/cash.py` |
| Online payment, QR ticket | NOT IMPLEMENTED (removed, migration 032) | — |
| "I'm here to pay" (location-checked) | IMPLEMENTED | `operations/check_in.py` |
| Release of unpaid seats, reminder | IMPLEMENTED | `booking/unpaid_release.py` |
| Reschedule, refund | NOT IMPLEMENTED (by design) | `cash.py` docstring |
| Walk-ins | IMPLEMENTED | `walk_in_screen.dart` |
| Special trips (rentals) | IMPLEMENTED | `operations/special_trips.py` |
| Home pickups | PARTIAL (off until `home_pickup_max_route_m` is set) | `booking/home_pickup.py` |
| Timetable trips; Post a trip | IMPLEMENTED; calendar [PR #34] | `generate_trips.py`, `post_trip_box.dart` |
| Start blocked until terminal fees are recorded; override | IMPLEMENTED; override → Paid [PR #34] | `trip_lifecycle.py`, `statement.py` |
| GPS automatic departure | PARTIAL (off until `depart_zone_radius_m` and `depart_readings` are set) | `trip_lifecycle.py` |
| Door counting (YOLOv8n + ByteTrack + door line) | IMPLEMENTED | `edge_app/.../count/Pipeline.kt` |
| Tapo C110 over the hotspot; phone-camera fallback | IMPLEMENTED | `TapoCamera.kt` |
| Accuracy above a real van door | NOT MEASURED (desk tests only) | `docs/MANUSCRIPT_CORRECTIONS.md` §15 |
| Person-only model in counting | DESIGNED ONLY (files built, counting not switched) [PR #34] | `Link.kt:57` |
| Pixelated stills, hash chain | IMPLEMENTED (chain computed by the server) | `Stills.kt`, `edge/chain.py` |
| Signing events on the phone | NOT IMPLEMENTED | `MANUSCRIPT_CORRECTIONS.md` §12 |
| Pre-departure hold, capacity alert | IMPLEMENTED | `edge/checking.py`, `edge/capacity.py` |
| Unaudited trips (4 reasons) | IMPLEMENTED | `edge/evidence.py` |
| NAHGM position and driving flags | IMPLEMENTED; overspeed and slow stretch need stretches set | `tracking/` |
| ETA | IMPLEMENTED, with a limitation | `api/v1/tracking.py` |
| Family share link | NOT IMPLEMENTED | `tracking/access.py` |
| SOS, recorded before any text message | IMPLEMENTED; SMS off by default | `safety/sos.py`, `config.py:53` |
| Push notifications (FCM) | NOT IMPLEMENTED (polling) | `notifications/service.py` |
| Chat | IMPLEMENTED | `messaging/` |
| Disputes | IMPLEMENTED for driving flags; fare lines no longer disputed (1 Dec) | `finance/disputes.py` |
| Phone pool, check-out by trip | IMPLEMENTED; by trip [PR #34] | `api/v1/devices.py` |
| Cloud deployment | DESIGNED ONLY | `docs/DEPLOYMENT.md` |

---

## Answers to the specific claims

| Claim | Answer | Real value and evidence |
|---|---|---|
| Passengers "check in" on arrival vs only pay | **PARTIAL** | The button is "I'm here to pay": a location-checked heads-up stored in `check_ins`, and optional. Mark Paid also sets the seat `checked_in`. There is no separate required check-in step (`cash.py:228-233`). |
| Only the Terminal Manager follows the live van | **NO** | The Terminal Manager and Cashier see every van on the console's Overview map. A seat-holding passenger sees their own trip's van while boarding or on the road. The server would also let a Dispatcher see every van, but the Dispatcher's app has no map screen. There is no family link (`tracking/access.py`, `api/v1/tracking.py:23`). |
| ETA implemented | **YES** | `etas` in `GET /trips/{id}/position`; runs early (section 8). |
| Admin accounts only through the development environment | **YES** | No endpoint or seed creates an admin; only a direct database insert (`fleet.py:546`). |
| Overload alerts from the camera count, not NAHGM | **YES** | `edge/capacity.py`; NAHGM gives only the place. |
| 14 seats; the 15th person raises an alert | **YES** | Alert when aboard rises above `seat_capacity` (14), once per crossing; it does not block. |
| YOLOv8n, COCO-pretrained, not retrained; person only; 0.45; IoU 0.50; ByteTrack; 320 default, 416 selectable | **YES** | `Detector.kt`, `ByteTrack.kt:66-71`, `Link.kt:57`. |
| Status every 30 s; silent after 2 min; covered after 15 s dark and even | **YES** | `CountingService.kt:89`; `heartbeat_gap_seconds` 120; `LensCheck` 15 000 ms, mean < 0.04 and spread < 0.02. |
| GPS every 1–2 s | **YES (1 s)** | `CountingService.kt:158`. |
| 100 m stop zone | **PARTIAL** | 100 m only once a route's stretches are set; otherwise the terminal's radius or 150 m (`nahgm.py:302-321`). |
| Overspeed for 10 s | **YES, once speed limits are set** | `overspeed_seconds` 10; per-stretch limits must be entered. |
| Slow stretch above 1.25 × expected | **YES** | `slow_tolerance_pct` 25. |
| Unscheduled stop at ≤ 2 km/h for > 120 s | **YES** | `standstill_kmh` 2, `stop_seconds` 120. |
| Remittance rate 0.15 | **YES**, configurable | `remittance_rate_pct` 15.00. |
| Snapshot and GPS retention 30 days | **YES**, with holds | `retention_days` 30 (set in migration 024); kept longer in three cases. |
| 42 tables | **No longer: 39** since migration 044 | 38 data tables plus `schema_migrations`; the three unused tables were dropped on 1 Dec. |
| "Walk-up" wording | **Removed** | 0 occurrences in code; migration 039. |
| Firebase | **Not in code** | Unused columns only. |
| Twilio | **In code, optional, off by default** | `sms_client.py`; `SMS_PROVIDER` default `disabled`. |
| 1,149 vs 1,070 test journeys | **Both real, different dates; neither is "journeys"** | Assertion totals: 1,070 on 3 Nov, 1,149 on 10 Nov. The newest are 1,283 on `main` (20 Nov) and 1,295 on PR #34 (30 Nov). |

---

## Where the code disagrees with the paper

| Paper claim | What the code does | Evidence |
|---|---|---|
| "1,149 test journeys" | 1,149 was the number of passing **assertions** on 10 Nov, across 21 scripts. Today it is 1,295 (PR #34) or 1,283 (`main`, 20 Nov). | `docs/test-reports/journeys_*.txt` |
| Passengers check in on arrival | Optional "I'm here to pay" notice; paying at the terminal is the check-in | `check_in.py`, `cash.py:228` |
| GPS stop zone 100 m | 100 m only once stretches are set; otherwise the terminal radius or 150 m | `nahgm.py:302-321` |
| Overspeed and slow-stretch flags in operation | Not raised until the Terminal Manager enters per-stretch speed limits and expected times | `flags.py` docstring |
| Automatic departure by GPS | Off until `depart_zone_radius_m` and `depart_readings` are set | `trip_lifecycle.py` |
| Home pickup available | Off until `home_pickup_max_route_m` is set | `home_pickup.py` |
| Passenger live position and ETA out of scope (rev 721) | Built: a seat holder sees their own van and ETAs | `access.py`, `tracking.py` |
| A setting of a 10-second tracking ping | Removed (044); the phone sends GPS every 1 s | `CountingService.kt:158` |
| (Older export) Google Maps, Firebase Auth/FCM, PayMongo, QR ticket, Orange Pi, "Python running the model at the edge", "Conductor" | OpenStreetMap; JWT; polling; cash only; realme phone with Tapo; Kotlin app runs the model; "Dispatcher" | `docs/MANUSCRIPT_CORRECTIONS.md` §1–6, 15, 22 |
| The detector named only as "pretrained YOLOv8" | YOLOv8n, COCO weights, person only, 0.45 / 0.50, 320 px | `MANUSCRIPT_CORRECTIONS.md` §22 |
| An override's trip stays "Overridden" | [PR #34] becomes Paid once the statement is paid; the override stays on record | `statement.py`; migration 041 |
| Phone checked out "to a Dispatcher and van" | [PR #34] checked out for a trip | `devices.py` |

## Questions only the team can answer

1. Should the paper describe `main` or `main` with PR #34 merged? This file assumes the latter.
2. Should counting switch to the person-only model after a phone Sweep, or should the paper describe only the 80-class files?
3. ~~Should the unused tables, legacy values and unread settings stay?~~ Decided 1 Dec: removed (migration 044).
4. How will admin accounts be created on a deployed server?
5. Should the passenger ETA stay in the paper, or stay out of scope as rev 721 says?
6. What are A2Z's numbers for the depart zone, per-stretch speed limits and expected times, the home-pickup distance, the rental speed limit and the SOS contacts? All are unset.
7. Which stop-zone radius should the paper state: 100 m or 150 m?
8. Which test figure should the paper quote, and should it be called "assertions" with its date?
9. Is the Ultralytics licence (AGPL-3.0) acceptable for a deployed system, or is a commercial licence needed?
10. What should retention be for bookings, statements and notifications? The code sets none.
