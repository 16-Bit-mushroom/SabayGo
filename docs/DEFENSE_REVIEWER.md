# SabayGo: Defense Reviewer

A study guide to the code, for the group. Written on 17 December 2026 from the code itself, not from the older documents, so where an older document disagrees with this one, check the code at the link.

Every blue link opens the file at the exact line in VS Code (open the preview with `Ctrl+Shift+V`, then `Ctrl+click`).

## Contents

- [How to study this](#how-to-study-this)
- [Read these three warnings first](#read-these-three-warnings-first)
- [Part 1. The system on one page](#part-1-the-system-on-one-page)
- [Part 2. Architecture](#part-2-architecture)
- [Part 3. Folders, libraries and database](#part-3-folders-libraries-and-database)
- [Part 4. The code that matters most](#part-4-the-code-that-matters-most)
- [Part 5. The formulas, worked by hand](#part-5-the-formulas-worked-by-hand)
- [Part 6. Every other file, in one line each](#part-6-every-other-file-in-one-line-each)
- [Part 7. Tests, results and limits](#part-7-tests-results-and-limits)
- [Part 8. Questions the panel may ask](#part-8-questions-the-panel-may-ask)
- [Part 9. "Show me where" and "change it now"](#part-9-show-me-where-and-change-it-now)
- [Part 10. Glossary](#part-10-glossary)

## How to study this

**If you have one hour:** Part 1, sections 4.1, 4.4 and 4.6, then Part 7 (limits) and Part 8.

**If you have a week:** everyone reads Parts 1, 2, 7 and 8. Split the rest three ways, then teach each other.

| Member | Owns | Must be able to do at the board |
|---|---|---|
| A | 4.1 to 4.4: reservations, cash, trips, fees | Draw the reservation lock with two passengers; compute one van's statement by hand |
| B | 4.5 and 4.6: the camera phone and what the server does with it; the model's accuracy | Draw frame → box → track → door line → event; explain the missing 15 % |
| C | 4.7 to 4.10: GPS tracking, driving flags, login, the two Flutter apps; the database | Compute a distance and an ETA; draw the login and the main tables |

**How to study one section.** Open the linked file beside this guide. Read the section, then find each function it names. Close the guide and explain the file out loud in two minutes. Then answer "Check yourself" without looking. If you can only repeat the sentences here, you do not know it yet.

## Read these three warnings first

1. **The money rules changed on 17 December, and the paper does not say so yet.** After A2Z's interview the code charges **15 % of each passenger's fare**, every passenger pays **one price per route**, and the camera shows the **missing 15 %**. `CLAUDE.md` and `MANUSCRIPT_CORRECTIONS.md` section 25 still describe the 1 December rule (15 % of a full van). Agree on one rule, make the paper match it, and use only that one at the defense.
2. **Your development database is behind your code.** The database is at migration `044`. The code now needs `045`, `046` and `047`, which are not applied (and not committed). Until they are, searching for a trip fails because the setting `fare_rule` does not exist. Section 9.3 has the commands.
3. **Some older study notes describe parts that were removed.** `STUDY_GUIDE_ALGORITHMS.md` explains `ai_service/app.py`, a camera server that no longer exists. `MODEL_EVALUATION_EXPLAINED.md` explains the metrics correctly, but its opening idea (one photo of the whole cabin compared with the tickets) is the old design. Today a phone counts people **crossing a line at the door**.

---

## Part 1. The system on one page

### The problem

A2Z Transport Cooperative runs UV Express vans from Davao City. Three things go wrong on paper:

- **Overbooking.** Two people are promised the same seat.
- **Missing money.** A passenger rides, pays cash, and never appears on the list, so A2Z's 15 % of that fare is never handed over.
- **No visibility.** Nobody outside the van knows where it is.

### The answer, one per problem

| Problem | What SabayGo does | Where |
|---|---|---|
| Overbooking | Locks the trip's seats in the database while one reservation is saved | Section 4.1 |
| Missing money | A phone at the door counts people in and out; the server compares that with the paid list | Sections 4.5, 4.6 |
| No visibility | The phone's GPS is matched to the route to show the van and its arrival times | Section 4.7 |

### The programs

| Program | Folder | Written in | Who uses it |
|---|---|---|---|
| **Backend** (the server, all rules) | `backend/` | Python, FastAPI | Every other program talks to it |
| **Database** | `db/` | MySQL 8 | Only the backend |
| **Phone app** | `mobile/` | Flutter (Dart) | Passenger and Dispatcher; the role decides the screens |
| **Office console** | `operator_console/` | Flutter Web | Terminal Manager and Cashier |
| **Camera phone app** | `edge_app/` | Kotlin (Android) | Sits in the van; nobody operates it during a trip |
| **Model evaluation** | `ai_service/` | Python | Us only. It measures the model. It does not run in the live system |

### The five roles

| Role | Can do | Cannot do |
|---|---|---|
| **Passenger** | Reserve, cancel an unpaid seat, see the van, press SOS | Mark their own seat Paid |
| **Dispatcher** | Find a reservation by name or code, mark it Paid, list walk-ins, Depart, Arrived | Set a fare; act on a trip that is not theirs |
| **Cashier** | Record the terminal fees, start a trip | Change a rule; lift a payment block |
| **Terminal Manager** | Set rules, fares and routes; validate vans; review the camera; lift a block with a reason | Record the payment (that is the Cashier's) |
| **Admin** | Everything above; this is us, the developers | |

The **operator** (the van owner, who always drives) has **no account**. They are a record with a name, licence and plate.

### Say it in one minute

> "SabayGo is a booking and fleet system for A2Z's UV Express vans. A passenger reserves a seat in the app and gets a booking code. At the terminal they pay cash, and the Dispatcher marks the seat Paid. The database locks the trip's seats while a reservation is saved, so the same seat cannot be reserved twice. Before the van leaves, the Cashier records A2Z's 15 percent, the DCOTT ticket and the parking. A phone at the van door counts people getting on and off using YOLOv8, and the server compares that count with the paid list. If more people are aboard than paid, the office is told. The same phone sends GPS, so the passenger and the manager can see where the van is."

---

## Part 2. Architecture

### 2.1 The picture

```
  Passenger / Dispatcher          Terminal Manager / Cashier
  phone app (mobile/)             web console (operator_console/)
          |                                  |
          |  HTTP + JSON, Bearer token (JWT) |
          +----------------+-----------------+
                           v
                 +--------------------+
                 |  Backend (FastAPI) |      every rule lives here
                 |  backend/app/      |----> SMS gateway (SOS only, optional)
                 +---------+----------+
                           | SQL
                           v
                 +--------------------+
                 |  MySQL 8 (Docker)  |
                 +--------------------+
                           ^
                           |  HTTP + JSON, X-Device-Token
  +------------------------+-------------------------+
  |  Camera phone in the van (edge_app/)             |
  |  camera -> YOLOv8n -> ByteTrack -> door line     |
  |  + GPS + status reports + offline queue          |
  +--------------------------------------------------+
```

Three facts to remember from the picture:

1. **Every rule is in the backend.** The apps show what the server says. An app never decides that a seat is paid or that a passenger is inside the geofence.
2. **The camera phone does not know about passengers or money.** It reports "one person went in at 5:12". The server decides what that means.
3. **The video never leaves the van.** Only the event, and one still photo with each person pixelated.

### 2.2 The backend's layers

The backend is split into layers. Each layer may only call the ones below it.

| Layer | Folder | Its one job | Example |
|---|---|---|---|
| **API** | `backend/app/api/v1/` | Read the request, check the role, call a use case, shape the reply | `bookings.py` |
| **Application** | `backend/app/application/` | The use cases: one business action, one transaction | `booking/reserve_seat.py` |
| **Domain** | `backend/app/domain/` | Rules that need no database and no web framework | `value_objects.py` |
| **Infrastructure** | `backend/app/infrastructure/` | The database tables, the queries, the SMS client | `repositories/seat_repository.py` |
| **Core** | `backend/app/core/` | Shared tools: database session, security, timezone, errors | `security.py` |

**Why layers?** So that a rule is written once. The fare is read only through `FareRepository`, so the search screen cannot show one price while the booking charges another.

### 2.3 One request, from tap to database

A passenger taps **Reserve**. Follow it once with the files open:

| Step | What happens | Where |
|---|---|---|
| 1 | The app sends `POST /api/v1/bookings/reserve` with the trip and the two stops | [`reserve()`](../mobile/lib/data/repositories/booking_repository.dart#L259) |
| 2 | The one HTTP class attaches the login token | [`_send()`](../mobile/lib/core/network/api_client.dart#L95) |
| 3 | The backend finds who is calling from the token | [`get_current_user()`](../backend/app/api/v1/deps.py#L22) |
| 4 | The endpoint checks the shape of the request and calls the use case | [`reserve()`](../backend/app/api/v1/bookings.py#L85) |
| 5 | The use case checks the trip, the date and the fare | [`reserve()`](../backend/app/application/booking/reserve_seat.py#L103) |
| 6 | The seats are locked and the lowest free one is taken | [`allocate_seat()`](../backend/app/infrastructure/repositories/seat_repository.py#L85) |
| 7 | The booking row is written and the transaction commits; the lock is released | [`execute()`](../backend/app/application/booking/reserve_seat.py#L91) |
| 8 | The reply has the booking code, the fare and `payment_status: unpaid` | `BookingResponse` in `bookings.py` |

If something is refused, the use case raises an error such as `NoSeatAvailableError`. One handler turns every such error into an HTTP reply: [`domain_error_handler()`](../backend/app/main.py#L105). The apps show the sentence as it is.

| Code | Meaning in SabayGo |
|---|---|
| 401 | Not signed in, or the token expired |
| 403 | Signed in, but not your role or not your trip |
| 404 | Does not exist (or you may not know that it does) |
| 409 | The state forbids it: no seat left, already cancelled, fees still due |
| 422 | A rule or a format forbids it: too far from the terminal, bad plate number |
| 503 | Could not get the seat lock within 5 seconds; try again |

### 2.4 Jobs that run by themselves

Started when the server starts, in [`lifespan()`](../backend/app/main.py#L52). Each runs on a timer inside the server process ([`PeriodicJob`](../backend/app/core/periodic.py#L19)).

| Job | Every | What it does |
|---|---|---|
| Unpaid release | 60 s | Reminds, then frees, seats nobody paid for |
| Phone silence | 60 s | Alerts the office when a trip's camera phone stops reporting |
| Evidence retention | 1 hour | Deletes photos and GPS readings older than 30 days |

**Limit to state:** because they run inside the server, the system must run with **one** server process. With two, each job would run twice.

### 2.5 Why these choices

| Choice | Why | What we gave up |
|---|---|---|
| **One backend for everything** (not microservices) | One van line, one office, three developers. One program is easier to run and to prove correct | It cannot be scaled in parts |
| **MySQL** (not Firebase or MongoDB) | Seats and money need transactions and row locks | More setup than a hosted service |
| **The model runs on the phone** (not on the server) | No video leaves the van, so less mobile data and better privacy; it works with no signal | A phone is slower than a server, so a smaller input size is used |
| **The apps ask every few seconds** (polling, not push) | Simple, and no Google account is needed | Changes appear up to 10 to 30 seconds late |
| **Flutter for two apps** | One language for phone and web | The web console loads more slowly than plain HTML |
| **Kotlin for the camera phone** | It needs the camera, GPS and the model running behind the lock screen, which Flutter does not do well | A third language in the project |
| **OpenStreetMap** (not Google Maps) | No key, no billing | We must credit OpenStreetMap on the map |

**Check yourself.** Where would you look if the app shows the wrong price? (The server: `FareRepository`. The app only displays it.)

---

## Part 3. Folders, libraries and database

### 3.1 Top-level folders

| Folder or file | What it is |
|---|---|
| `backend/` | The server. `app/` is the code, `tests/` the tests, `scripts/` helpers, `storage/` private photos, `media/` van photos |
| `mobile/` | The passenger and Dispatcher app |
| `operator_console/` | The office web console |
| `edge_app/` | The camera phone's app |
| `ai_service/` | Measures the YOLOv8 model. Not part of the live system |
| `db/` | `migrations/` creates the tables in order, `migrations/down/` undoes them, `seed/` is demo data |
| `docs/` | Documents, `benchmarks/` (measured results), `test-reports/` (test runs) |
| `ux_eval/` | A tool that counts taps and time for each task, for the redesign. Not part of the system |
| `docker-compose.yml` | Starts MySQL (port 3307) and Adminer, a database viewer (port 8080) |
| `run.sh` | Starts the whole system with one command |
| `setup.sh` | Prepares a new computer, once |
| `usb_phones.sh` | Connects phones over a USB cable |
| `.env` | Passwords and keys. Never committed to Git |

### 3.2 Libraries, and what each is for

**Backend** (`backend/requirements.txt`)

| Library | What we use it for |
|---|---|
| `fastapi` | Receives HTTP requests; checks their shape; makes the API page at `/docs` |
| `uvicorn` | The web server that runs FastAPI |
| `sqlalchemy` | Writes SQL from Python and maps tables to classes |
| `asyncmy` | The MySQL driver. It is asynchronous, so one slow query does not freeze the server |
| `pydantic`, `pydantic-settings` | Checks every field of a request; reads `.env` and refuses to start if a value is missing |
| `PyJWT` | Makes and checks login tokens |
| `bcrypt` | Hashes passwords |
| `httpx` | Sends the SOS text to the SMS gateway |
| `python-multipart` | Receives uploaded photos and files |
| `email-validator` | Checks email addresses |
| `openpyxl` | Reads and writes Excel for the member roster |
| `fpdf2` | Writes the roster as PDF |
| `cryptography` | Needed by the MySQL driver for MySQL 8's password method |

**Phone app** (`mobile/pubspec.yaml`)

| Library | What we use it for |
|---|---|
| `http` | Calls the backend |
| `provider` | Tells screens to redraw when data changes |
| `flutter_secure_storage` | Keeps the login token encrypted on the phone |
| `sqflite` | A small database on the phone: the Dispatcher's offline queue |
| `connectivity_plus` | Notices when the connection returns |
| `geolocator`, `permission_handler` | The phone's location, for "I'm here to pay" and the SOS |
| `flutter_map`, `latlong2` | The map, with OpenStreetMap pictures |
| `image_picker` | The landmark photo for a home pickup |
| `intl` | Dates and peso amounts |

**Console** uses `http`, `provider`, `flutter_secure_storage`, `flutter_map`, `latlong2` and `intl` the same way, plus `web` (file upload and download in the browser).

**Camera phone** (`edge_app/app/build.gradle.kts`)

| Library | What we use it for |
|---|---|
| `litert` (Google LiteRT, the new name of TensorFlow Lite) | Runs YOLOv8n on the phone |
| `androidx.camera` (CameraX) | Frames from the phone's own camera |
| `media3` (ExoPlayer with RTSP) | Video from the Tapo camera over the phone's hotspot |
| `lifecycle-service` | Keeps counting behind the lock screen |
| `junit` | Tests of the tracker |

ByteTrack, the Kalman filter and the matching step are **not** a library. They are written out in Kotlin in `edge_app/.../track/`.

**Model evaluation**: `ultralytics` (YOLOv8), `torch`, `opencv`, `numpy`.

### 3.3 The database

40 tables once migration 047 is applied (39 now). Learn the groups, then the six main tables.

| Group | Tables |
|---|---|
| People | `users`, `passenger_profiles`, `staff_profiles`, `passenger_settings`, `saved_destinations` |
| Places and prices | `terminals`, `routes`, `route_stops`, `route_stretches` (speed limits), `fare_matrix` |
| Fleet | `operators`, `vans`, `data_transfers` (roster imports and exports) |
| Trips and seats | `schedule_templates`, `trips`, `trip_legs`, `seat_inventory` |
| Reservations | `bookings`, `check_ins`, `assisted_pickups` (home pickup), `special_trip_requests` (van rental) |
| Camera phone | `edge_devices`, `device_checkouts`, `device_heartbeats`, `passenger_events`, `held_door_events` |
| Tracking | `trip_location_pings`, `driving_events`, `non_passenger_moves` |
| Money | `remittances` (a van's daily statement), `remittance_lines`, `missing_shares`, `disputes` |
| Messages and alerts | `notifications`, `conversations`, `messages`, `sos_alerts`, `sos_alert_dispatches` |
| System | `cooperative_policies` (the settings), `schema_migrations` |

**The six to know well**

| Table | One row is | Columns to remember |
|---|---|---|
| `trips` | One departure on one date | `status`, `van_id`, `dispatcher_id`, `departed_at`, `payment_status`, `list_locked_at`, `audit_status` |
| `seat_inventory` | One seat on one leg of one trip | `trip_id`, `seat_number`, `leg_sequence`, `status`, `booking_id` |
| `bookings` | One passenger's seat | `booking_code`, `status`, `payment_status`, `paid_at`, `paid_by`, `fare_amount` |
| `remittances` | One van on one day | `rate_pct`, `remittance_owed`, `dcott_fees`, `parking_fee`, `missing_share`, `settled_amount` |
| `passenger_events` | One person crossing the door line | `event_type` (board or alight), `event_at`, `match_status`, `snapshot_hash`, `event_hash` |
| `trip_location_pings` | One GPS reading | `latitude`, `longitude`, `speed_kph`, `nearest_stop_sequence`, `recorded_at` |

**How they connect**

```
routes --< route_stops >-- terminals
  |
  +--< trips >-- vans >-- operators        (one operator, one van)
         |
         +--< seat_inventory               (14 seats x number of legs)
         +--< bookings >-- users
         +--< passenger_events             (the door count)
         +--< trip_location_pings          (the GPS trail)
         +--< remittance_lines >-- remittances   (one per van per day)
```

**Rules the database itself enforces**, even if the code is wrong:

- `UNIQUE (trip_id, seat_number, leg_sequence)` on `seat_inventory`: one row for each seat on each leg.
- `UNIQUE (trip_id, client_request_id)` on `bookings`: an offline walk-in sent twice is saved once.
- `UNIQUE (van_id, service_date)` on `remittances`: one statement per van per day.
- A `CHECK` on `remittances`: terminal fees must equal 15 % + tickets + parking + missing share.
- `CHECK (seat_number BETWEEN 1 AND 14)`.

**Migrations.** Each numbered file in `db/migrations/` changes the schema once. `schema_migrations` remembers which have run. `db/apply.sh` runs the new ones; `db/rollback.sh <name>` undoes one (from 017 on). The Python classes in `backend/app/infrastructure/models/__init__.py` **describe** the tables; they never create them.

**Settings live in the database.** `cooperative_policies` keeps every value a setting has ever had, with the date it took effect. Changing 15 % to 16 % is a new row, so last month's statements still show 15 %.

| Setting | Ships as | What it controls |
|---|---|---|
| `fare_rule` | `one_price` | One price per route, or price by drop-off |
| `fee_basis` | `fares` | 15 % of each fare, or of a full van |
| `remittance_rate_pct` | 15.00 | The 15 % |
| `dcott_ticket_fee`, `parking_fee` | 75.00, 50.00 | The two fixed fees |
| `unpaid_cutoff_min` | 30 | Minutes before departure when unpaid seats are freed |
| `start_opens_minutes` | 30 | How early a trip can be started |
| `checkin_window_minutes`, `default_geofence_radius_m` | 45, 150 | When and how near "I'm here to pay" works |
| `heartbeat_gap_seconds` | 120 | Silence that counts as a lost camera phone |
| `overspeed_seconds`, `stop_seconds`, `slow_tolerance_pct` | 10, 120, 25 | Driving flags |
| `retention_days` | 30 | How long photos and GPS are kept |
| `depart_zone_radius_m`, `depart_readings` | empty | Automatic departure by GPS. **Empty means off** |
| `home_pickup_max_route_m` | empty | Home pickup. **Empty means off** |
| `special_trip_speed_kmh` | empty | Speed limit for rentals. **Empty means off** |
| `sos_contact_numbers` | empty | Who is texted in an emergency |

Your development database shows `unpaid_cutoff_min` as **5**, not 30, because `db/reset-dev.sh` sets it for testing. Set it back to 30 before the demo, or be ready to explain it.

**Check yourself.** A route has 4 stops and the van 14 seats. How many `seat_inventory` rows does one trip have? (3 legs × 14 = 42.)

---
## Part 4. The code that matters most

### 4.0 One trip, from posting to arrival

Learn this first. Sections 4.1 to 4.8 are each one part of it.

| # | What happens | Who | Trip status | Function |
|---|---|---|---|---|
| 1 | The timetable makes the day's trips, each with its seats | Terminal Manager | `scheduled` | [`_generate_for_date()`](../backend/app/application/scheduling/generate_trips.py#L80) |
| 2 | A passenger reserves a seat and gets a code | Passenger | | [`reserve()`](../backend/app/application/booking/reserve_seat.py#L103) |
| 3 | A van and a Dispatcher are assigned | Terminal Manager or Cashier | | [`assign()`](../backend/app/application/operations/trip_lifecycle.py#L130) |
| 4 | The camera phone is checked out and starts counting | Office | | [`check_out()`](../backend/app/api/v1/devices.py#L241) |
| 5 | The passenger presses "I'm here to pay" | Passenger | | [`execute()`](../backend/app/application/operations/check_in.py#L81) |
| 6 | The cash is handed over; the seat is marked Paid | Dispatcher | | [`mark_paid()`](../backend/app/application/booking/cash.py#L197) |
| 7 | Unpaid seats are freed 30 minutes before departure | The system | | [`run()`](../backend/app/application/booking/unpaid_release.py#L65) |
| 8 | Walk-ins are listed and pay | Dispatcher | | [`log_walk_in()`](../backend/app/api/v1/bookings.py#L120) |
| 9 | The terminal fees are recorded; the list locks | Cashier | | [`pay_trip()`](../backend/app/application/finance/statement.py#L710) |
| 10 | The trip is started | Cashier or Terminal Manager | `boarding` | [`start()`](../backend/app/application/operations/trip_lifecycle.py#L195) |
| 11 | The van departs | Dispatcher | `departed` | [`execute()`](../backend/app/application/operations/boarding.py#L120) |
| 12 | GPS is tracked; road pickups are counted | Camera phone | | [`fixes()`](../backend/app/application/edge/ingestion.py#L308), [`follow()`](../backend/app/application/edge/capacity.py#L58) |
| 13 | The van arrives | Dispatcher, or the camera sees nobody left | `completed` | [`arrive()`](../backend/app/application/operations/trip_lifecycle.py#L536) |
| 14 | The manager bills or clears the missing 15 % | Terminal Manager | | [`decide()`](../backend/app/application/edge/missing_share.py#L206) |

A trip that will not run is **voided** by the Terminal Manager (`cancelled`), only before it departs.

A booking has two separate facts. Do not mix them up:

- `status`: `confirmed` → `checked_in` → `boarded`, or `cancelled`, or `no_show`
- `payment_status`: `unpaid` → `paid`

A booking stays `boarded` after the trip ends. The value `completed` exists in the list of statuses, but no code writes it; the app reads the **trip's** status to know the ride is over.

---

### 4.1 The reservation lock

**File:** [seat_repository.py](../backend/app/infrastructure/repositories/seat_repository.py) (225 lines). This is the heart of the thesis.

**The problem.** One seat is left. Two passengers tap Reserve at the same moment. Without a lock:

| Time | Passenger A | Passenger B |
|---|---|---|
| 1 | Reads: seat 14 is free | |
| 2 | | Reads: seat 14 is free |
| 3 | Writes: seat 14 is mine | |
| 4 | | Writes: seat 14 is mine. **Overbooked** |

**The idea: pessimistic locking.** Take the lock *before* reading, so nobody else can read the same seats and decide on them until you finish.

| Time | Passenger A | Passenger B |
|---|---|---|
| 1 | Locks the trip's seats | |
| 2 | Reads: seat 14 is free | Asks for the lock. **Waits** |
| 3 | Writes the booking, commits; the lock opens | |
| 4 | | Gets the lock. Reads: no seat free. Refused |

**The code**, in [`allocate_seat()`](../backend/app/infrastructure/repositories/seat_repository.py#L85), has three steps:

```python
# 1. LOCK every seat row of this trip, on the legs asked for
rows = SELECT * FROM seat_inventory
        WHERE trip_id = ? AND leg_sequence BETWEEN ? AND ?
        ORDER BY seat_number, leg_sequence
        FOR UPDATE                      # .with_for_update() in SQLAlchemy

# 2. CHOOSE: count each seat's free legs; keep seats free on EVERY leg
candidates = [seat for seat, free in free_legs_by_seat.items() if free == leg_count]
seat_number = min(candidates)           # none left -> NoSeatAvailableError (409)

# 3. CLAIM it
UPDATE seat_inventory SET status = 'held' WHERE trip, seat, legs
```

(Shortened. The real code uses SQLAlchemy, not raw SQL, for these steps.)

Then, in the **same transaction**, [`reserve()`](../backend/app/application/booking/reserve_seat.py#L103) writes the booking, [`bind_to_booking()`](../backend/app/infrastructure/repositories/seat_repository.py#L166) puts the booking's ID on the seat rows, and [`confirm()`](../backend/app/infrastructure/repositories/seat_repository.py#L181) turns them to `booked`. The commit opens the lock.

**Why lock all the seats and not just one?** The shorter way is one SQL query with `GROUP BY ... LIMIT 1 FOR UPDATE`. But which rows MySQL locks then depends on the plan it picks, so you could not prove it is right. Locking every row of the window is easy to reason about: at most 14 × 3 = 42 rows. The cost is that reservations on one trip go one at a time. That is fine for 14 seats. It would be wrong for a 400-seat plane.

**Two settings in `docker-compose.yml` matter here:**

- `innodb-lock-wait-timeout=5`: a request that waits more than 5 seconds gets "please try again" (503), instead of hanging for MySQL's default 50 seconds.
- `transaction-isolation=READ-COMMITTED`: after waiting for the lock, a request sees what the other one just saved, and not an old copy.

**What the UNIQUE key does and does not do.** The file's header calls `UNIQUE (trip_id, seat_number, leg_sequence)` a third layer of defense. Be careful how you say this. The key guarantees that each seat has exactly **one row per leg**, so there is exactly one row to lock. It does **not** by itself stop two bookings from claiming the same seat if the lock were removed, because claiming is an `UPDATE` that would simply overwrite the first booking's ID, and `bookings` has no unique key on the seat. **The lock is what prevents overbooking.**

**Where overbooking was tested.** `docs/benchmarks/locking_2026-08-24.txt`: 10, 25, 50 and 100 reservations fired at once, against a limit of 10 seats. Every run gave exactly **10 bookings on 10 different seats**, and refused the rest.

> **Trap.** The test script today prints "SEAT-LEGS SOLD TWICE: 0". That line can never show anything but 0, because of the UNIQUE key above. The real evidence is the line "Successful bookings", which must not pass the limit, and this query, which must return no rows:
>
> ```sql
> SELECT trip_id, seat_number, COUNT(*) FROM bookings
>  WHERE status NOT IN ('cancelled', 'no_show')
>  GROUP BY trip_id, seat_number HAVING COUNT(*) > 1;
> ```

**What is a leg, and why count legs?** A leg is the stretch between two neighboring stops. A passenger uses every leg from boarding to drop-off: [`Segment`](../backend/app/domain/value_objects.py#L122). Today everyone boards at stop 1, so one seat serves one paying passenger per trip. The per-leg design is older than that rule, and it still gives the right count.

**Check yourself**
1. At which line does the second passenger wait? (At `SELECT ... FOR UPDATE`, inside `allocate_seat`.)
2. What opens the lock? (The `commit()` in `execute`.)
3. What does the loser see if a seat was left but the wait was too long? (503, "The seat map is busy. Please try again.")

---

### 4.2 Cash, and freeing unpaid seats

**Files:** [cash.py](../backend/app/application/booking/cash.py), [unpaid_release.py](../backend/app/application/booking/unpaid_release.py)

**The rule:** a seat is Paid **only** when the Dispatcher says so. A2Z takes cash. The system never holds or moves money; it records who received it and when.

**[`mark_paid()`](../backend/app/application/booking/cash.py#L197)** does this, in order:

1. The trip must not have departed.
2. Already paid? Return without an error. The Dispatcher's phone may send the same mark twice after being offline.
3. Was the seat freed because it was unpaid? Go to step 6.
4. Write `payment_status = paid`, `paid_at`, `paid_by`.
5. Set the passenger to `checked_in` (paying in cash proves they are there) and notify them.
6. **The late mark**, [`_restore_released()`](../backend/app/application/booking/cash.py#L261): the Dispatcher took the cash while offline, and the seat was freed before the mark arrived. If a seat is still free, the passenger gets one. If the van is full, the Terminal Manager is alerted, because there is real cash to settle.

**[`run()`](../backend/app/application/booking/unpaid_release.py#L65)** is the job that runs every 60 seconds:

- 60 to 30 minutes before departure: one reminder to each unpaid passenger.
- 30 minutes before: cancel the seat with the reason `auto_release`, free it, tell the passenger.

**"I'm here to pay" does not save the seat.** It says where a phone is, not that money was paid. It only tells the Dispatcher who is waiting. The server measures the distance itself from the raw GPS position, because an app that decided "I am near" could lie: [`execute()`](../backend/app/application/operations/check_in.py#L81).

**Three ways to cancel**, all ending in [`cancel_seat()`](../backend/app/application/booking/cash.py#L94): the passenger (only while unpaid), the Dispatcher (and hands back the cash), or the release job. After the list locks, there is no cancelling and no refund.

**Check yourself.** Why is marking a paid seat again not an error? (So that resending after a lost connection is safe. This is called *idempotent*.)

---

### 4.3 The trip's life

**Files:** [trip_lifecycle.py](../backend/app/application/operations/trip_lifecycle.py), [boarding.py](../backend/app/application/operations/boarding.py)

```
 scheduled --start--> boarding --depart--> departed --arrive--> completed
     |                    |
     +------ void --------+---------> cancelled
```

**[`start()`](../backend/app/application/operations/trip_lifecycle.py#L195)** refuses unless all of these are true:

1. The trip is still `scheduled`.
2. It is 30 minutes or less before departure.
3. A validated van and a validated Dispatcher are assigned.
4. For a rental, its fee is paid.
5. The terminal fees are recorded, **or** the Terminal Manager lifted the block with a written reason.

On start it **copies** the operator's name, licence and plate onto the trip. If the van changes owner next year, last year's trip still shows who drove.

An expired licence, or no camera phone, gives a **warning** and does not stop the van.

**[`execute()`](../backend/app/application/operations/boarding.py#L120)** (Depart):

1. Lock the trip's row, so a tap and the GPS cannot both depart it.
2. Compare the door count with the list. More aboard than listed? Refuse, until the Dispatcher adds the person or types a reason.
3. Paid seats become `boarded`. Unpaid ones become `no_show`, and their seats are freed.
4. The list locks. If fees are still due, the trip becomes `left_unpaid` and the office is told.

**If nobody presses Start.** When the van's GPS has left the terminal and the phone counted a boarding, the server can start and depart the trip itself, and hold it for the manager's review: [`van_left_origin()`](../backend/app/application/operations/trip_lifecycle.py#L406). **This is off today**, because `depart_zone_radius_m` and `depart_readings` are empty until A2Z's terminal is measured.

**Can one van be on two trips?** [`find_conflicts()`](../backend/app/application/scheduling/conflicts.py#L59) refuses a van or a Dispatcher whose other trip overlaps. A trip occupies them from departure until its last stop's planned time, plus time to turn around.

**Check yourself.** Who can start a trip whose fees are not recorded? (Nobody, until the Terminal Manager writes a reason. Then the Cashier or the manager starts it. The fees are still owed.)

---

### 4.4 The terminal fees

**File:** [statement.py](../backend/app/application/finance/statement.py) (744 lines, the largest rule file). Read its long header comment; it is the rulebook.

**The rule in force since 17 December:**

```
15 %             = rate x (fares of the paid seats on the list)
terminal fees    = 15 %  +  P75 DCOTT ticket per trip  +  P50 parking per van per day
                   + any missing 15 % the manager billed
operator's share = cash on the list  -  (15 % + tickets + parking)
```

**Worked example.** The van's first trip today. The route's price is ₱650. Five passengers paid.

| | Amount |
|---|---|
| Cash on the list: 5 × 650 | ₱3,250.00 |
| 15 % of that | ₱487.50 |
| DCOTT ticket | ₱75.00 |
| Parking (first trip of the day only) | ₱50.00 |
| **Terminal fees** | **₱612.50** |
| **Operator's share** | **₱2,637.50** |

Later the camera shows 2 people who were not on the list, and the manager bills the van. Missing 15 % = 2 × 650 × 0.15 = **₱195.00**. The terminal fees become ₱807.50. The operator's share stays ₱2,637.50, because that cash was never on the list.

**One statement per van per day** (`remittances`), with one line per group of equal fares (`remittance_lines`).

| Function | What it does |
|---|---|
| [`listed()`](../backend/app/application/finance/statement.py#L205) | Reads the paid seats and groups them |
| [`sync()`](../backend/app/application/finance/statement.py#L250) | Makes the statement's lines match the passenger list |
| [`recompute()`](../backend/app/application/finance/statement.py#L473) | Adds everything up again from the lines. It never does "total + new", so a total cannot drift |
| [`due()`](../backend/app/application/finance/statement.py#L542) | What the Cashier should receive now |
| [`pay_trip()`](../backend/app/application/finance/statement.py#L710) | Records the payment and locks the list |
| [`van_balance()`](../backend/app/application/finance/statement.py#L549) | What the van still owes. Above zero blocks its next assignment |
| [`lock_at_departure()`](../backend/app/application/finance/statement.py#L734) | Closes the list when the van leaves |

**Two groups of income:** **Booked (B)**, reserved in the app, and **Walk-in (W)**, listed by the Dispatcher. Both are cash. The group says where the seat came from.

**Good points to mention**

- Money is `Decimal`, never `float`. A float cannot hold 0.10 exactly.
- The rate and the fees are **copied onto the statement** when it opens. Changing 15 % tomorrow does not touch today's.
- The statement's row is locked while it is changed, like the seats.
- The person who sets the rules (Terminal Manager) is not the one who records the money (Cashier).

**Fares** come only from [`FareRepository`](../backend/app/infrastructure/repositories/fare_repository.py#L40). Under `one_price`, [`full_route()`](../backend/app/infrastructure/repositories/fare_repository.py#L60) returns the fare from the first stop to the last, whatever the drop-off. A new price is a new row with a start date.

**Check yourself.** The same van makes a second trip with 10 passengers at ₱650. What are that trip's fees? (15 % = 975, plus 75. No parking again. ₱1,050.)

---

### 4.5 The camera phone

**Folder:** `edge_app/app/src/main/java/com/sabaygo/edge/`

**The path of one frame**, in [`onFrame()`](../edge_app/app/src/main/java/com/sabaygo/edge/count/Pipeline.kt#L51):

```
frame --> Detector --> ByteTrack --> DoorCounter --> record() --> Outbox --> server
          "where are   "is this the   "did they      event +      saved on
           people?"     same person?"  cross?"        photo        the phone
```

**Step 1. Detect: [`detect()`](../edge_app/app/src/main/java/com/sabaygo/edge/vision/Detector.kt#L116)**

- The model is **YOLOv8n**, trained by its makers on the COCO dataset. **We did not train it.**
- The frame is shrunk to 320 × 320 without stretching, with grey bars (*letterboxing*).
- The output is 2,100 candidate boxes, each with a position and a score for 80 kinds of object.
- A box is kept if its best kind is *person* and the score is high enough.
- Overlapping boxes of the same person are merged (*non-maximum suppression*, IoU above 0.50).

**Step 2. Track: [`update()`](../edge_app/app/src/main/java/com/sabaygo/edge/track/ByteTrack.kt#L83)**

Detection alone cannot count crossings, because it does not know that the person in frame 10 is the person in frame 11. ByteTrack gives each person a number.

1. The **Kalman filter** predicts where each tracked person should be now: [`predict()`](../edge_app/app/src/main/java/com/sabaygo/edge/track/Kalman.kt#L26).
2. Boxes with a score of **0.45 or more** are matched to the predictions by how much they overlap.
3. Boxes from **0.10 to 0.45** are matched to whoever is still unmatched. This is ByteTrack's special idea: a person half hidden by the door has a weak score, and should keep their number instead of vanishing.
4. An unmatched strong box becomes a new person, confirmed when seen in a second frame.
5. A person not seen for 1 second is dropped.

The best matching is found with the **Hungarian method**: [`assign()`](../edge_app/app/src/main/java/com/sabaygo/edge/track/Assignment.kt#L11).

The number is only a counter within the trip. It is **not** an identity, and no face is recognized.

**Step 3. Count: [`DoorCounter`](../edge_app/app/src/main/java/com/sabaygo/edge/track/DoorLine.kt#L59)**

The Dispatcher draws a line across the doorway and marks which side is the cabin. For each person the code checks which side of the line the middle of their box is on.

- Outside → cabin = **board**. Cabin → outside = **alight**.
- The middle must be **0.03** of the frame past the line before the side changes, so someone standing on the line is not counted again and again.
- Someone first seen already inside is not counted. They did not board in front of the camera.
- The driver's seat is masked, so the driver is never tracked: `masked()`.

**Step 4. Record: `record()` in the same file as `onFrame`**

- A random event ID is made **on the phone**, so sending twice is harmless.
- One still photo is saved with every person pixelated: [`make()`](../edge_app/app/src/main/java/com/sabaygo/edge/count/Stills.kt#L36).
- The photo's SHA-256 fingerprint goes with the event, so the photo cannot be swapped later.

**Step 5. Send: [`Outbox`](../edge_app/app/src/main/java/com/sabaygo/edge/link/Outbox.kt#L23) and [`round()`](../edge_app/app/src/main/java/com/sabaygo/edge/link/Outbox.kt#L93)**

Everything is written to a small SQLite database on the phone first, then sent every 5 seconds. No signal? It waits. Door events go first, then GPS, reports, and photos.

**What keeps it running: [`CountingService`](../edge_app/app/src/main/java/com/sabaygo/edge/count/CountingService.kt#L56)**, an Android *foreground service*. It also takes a GPS reading every second, and sends a status report every 30 seconds with battery, temperature, camera, GPS, and whether the lens is covered.

**The camera** is the phone's own, or a Tapo C110 that joins the phone's hotspot: [`TapoCamera`](../edge_app/app/src/main/java/com/sabaygo/edge/count/TapoCamera.kt#L57). If its video stops, nothing is invented: the report says the camera is not working.

**Which model setting is used?** YOLOv8n at 320 px, on the CPU with 16-bit numbers and 4 threads. It was the fastest of the eight combinations timed on the realme 8 5G: 26 ms a frame. The GPU was slower on that phone.

**Check yourself**
1. Why not simply count boxes in each photo? (The same person would be counted in every frame.)
2. Why keep boxes as weak as 0.10? (To keep following someone partly hidden. A weak box never starts a new person.)

---

### 4.6 What the server does with the camera's events

**Folder:** `backend/app/application/edge/`. The entry point is [`events()`](../backend/app/application/edge/ingestion.py#L201).

| Step | Question | Function |
|---|---|---|
| 1 | Is the phone's clock right? (Refuse events dated over 2 minutes ahead) | [`_check_clock()`](../backend/app/application/edge/ingestion.py#L123) |
| 2 | Have I seen this event ID? (Skip it) | `events` |
| 3 | Which van was this phone in **at that time**? | [`van_at()`](../backend/app/application/edge/ledger.py#L54) |
| 4 | Which trip was that van on **at that time**? | [`trip_for()`](../backend/app/application/edge/ledger.py#L65) |
| 5 | No trip? Hold the event until one is assigned | [`release_held()`](../backend/app/application/edge/ledger.py#L106) |
| 6 | Seal it into the trip's chain | [`append()`](../backend/app/application/edge/chain.py#L54) |
| 7 | Compare with the passenger list | [`recheck()`](../backend/app/application/edge/checking.py#L89) |
| 8 | More than 14 aboard? Picked up on the road? Empty? | [`follow()`](../backend/app/application/edge/capacity.py#L58) |

**Why "at that time" matters.** The phone may be offline for an hour. Events are filed by when they **happened**, not by when they arrived.

**The comparison before departure: [`recheck()`](../backend/app/application/edge/checking.py#L89)**

```
aboard = boardings - alightings - the Dispatcher (if they ride along)
excess = aboard - paid seats - people the Dispatcher explained
```

`excess` above 0 stops Depart. This is a comparison of **numbers**. The camera does not know who anyone is.

**The missing 15 %: [`of()`](../backend/app/application/edge/missing_share.py#L152)** (new on 17 December)

```
missing people = extra people at departure + people picked up on the road
missing 15 %   = missing people x the route's price x 15 %
```

Not everyone who boards on the road is new. [`picked_up_on_the_road()`](../backend/app/application/edge/missing_share.py#L106) leaves out:

- someone who got off at a rest stop and came back within **30 minutes** and **300 meters**;
- a home-pickup passenger, who has already paid.

When the position is unknown, the doubt goes to the driver.

**The camera never charges anyone.** The amount is only shown. After the trip arrives, the Terminal Manager **bills** it, or **clears** it with a written reason: [`decide()`](../backend/app/application/edge/missing_share.py#L206). The count, price and rate are saved with the decision.

**When the camera could not see: [`PhoneEvidence`](../backend/app/application/edge/evidence.py#L52)**

The trip is marked **Unaudited**, with one of four reasons: `no_phone`, `silent_at_start`, `lens_blocked`, `lost_en_route`. It is never counted as zero. An early prototype wrote "1 person" when the camera failed. A made-up number looks real and could accuse an honest driver, so this is now a firm rule.

**The hash chain: [`event_hash()`](../backend/app/application/edge/chain.py#L45)**

```
hash of event 3 = SHA-256( event 3's details + hash of event 2 )
```

Change, delete or reorder any event, and every hash after it stops matching. [`verify()`](../backend/app/application/edge/chain.py#L84) recomputes the chain and reports the first broken link.

> **Say its limit before they do.** The chain shows tampering by someone who edits a row. It does not stop someone with full control of the database, who could recompute every hash, because no secret key is involved and no copy is kept elsewhere. It is *tamper-evident*, not *tamper-proof*. Saving the last hash of each trip outside the database would close this.

**Check yourself.** The phone was offline, and reports at 7:00 a boarding that happened at 5:20. The 5:30 trip has already departed. Where does the event go? (To the 5:30 trip, as a boarding before departure. The list is checked again, and if there were more aboard than listed, the manager is alerted now.)

---

### 4.7 NAHGM: where is the van, and when will it arrive

**File:** [nahgm.py](../backend/app/application/tracking/nahgm.py). NAHGM means **Node-Aligned Haversine Geofenced Monitoring**.

| Word | Meaning | Code |
|---|---|---|
| Node-Aligned | The position is tied to the nearest terminal (a *node*) | [`_match_to_node()`](../backend/app/application/tracking/nahgm.py#L469) |
| Haversine | The formula for distance on the round Earth | [`haversine_m()`](../backend/app/application/tracking/geometry.py#L18) |
| Geofenced | Each terminal has a circle; inside it means "at the terminal" | [`stop_zones()`](../backend/app/application/tracking/nahgm.py#L302) |
| Monitoring | It runs on every GPS reading | [`record_ping()`](../backend/app/application/tracking/nahgm.py#L128) |

**It is not AI.** It is geometry. Haversine and nearest-point are textbook methods. What is ours is applying them to a fixed UV Express route.

**The steps**

1. [`record_ping()`](../backend/app/application/tracking/nahgm.py#L128) saves the reading with its nearest stop.
2. [`current_position()`](../backend/app/application/tracking/nahgm.py#L184) takes the last 5 readings.
3. [`_estimate_speed()`](../backend/app/application/tracking/nahgm.py#L481) picks a speed: the average reported speed, if 5 km/h or more; otherwise the route's planned pace; otherwise 40 km/h.
4. [`_compute_etas()`](../backend/app/application/tracking/nahgm.py#L512) adds up the distance stop by stop and divides by the speed.
5. A reading older than 120 seconds is marked **stale** and shown as old.

Part 5 has a worked example.

**What we measured** (`docs/benchmarks/nahgm_2026-11-16_1527.txt`, a simulated drive along the real road to Cotabato):

- Bad GPS hardly matters. An error of 30 meters and 30 % lost readings change almost nothing.
- The ETA itself has **two known errors**. (1) A stop disappears from the list once it becomes the *nearest* stop, about halfway there, which is 28 to 64 minutes before the van arrives. (2) Distances are straight lines, but the road is 1.26 times longer, so far-ahead ETAs come out too early.
- The average error is 34 minutes over all stops ahead. Do not claim the ETA is accurate. The **position** is reliable, because it comes straight from GPS. Say that, and say the causes of the ETA error are known.

**Who may see a van: [`ensure_can_see_van()`](../backend/app/application/tracking/access.py#L52).** The operator always drives, so a van's position is a person's position (Data Privacy Act, RA 10173). The Terminal Manager sees all vans. A passenger sees vans on the road, and the trail of their own trip only. The Cashier and the Dispatcher do not see the map.

**Check yourself.** Why is no arrival time shown for a parked van? (Dividing by a speed near zero gives an absurd answer, so below 5 km/h no time is given.)

---

### 4.8 Driving flags

**Files:** [driving.py](../backend/app/application/tracking/driving.py) (the rules, with no database), [flags.py](../backend/app/application/tracking/flags.py) (feeds it and saves the result)

| Flag | Raised when |
|---|---|
| **Overspeed** | Above the stretch's limit for 10 seconds or more |
| **Unscheduled stop** | Standing still (2 km/h or less) over 120 seconds, away from any stop |
| **Slow stretch** | One stretch took over 1.25 times its expected time |

A short stop is recorded as an *en-route stop*, not as a flag. The allowed wait at a home pickup is taken off.

[`flags()`](../backend/app/application/tracking/driving.py#L194) receives readings and returns flags. It needs no database, so it can be tested alone: `backend/tests/test_driving_flags.py` replays the paper's sample trip.

Every message ends with "For review, not proof of misconduct." The operator can dispute a flag, and only the Terminal Manager decides.

Overspeed and slow stretch need A2Z's speed limits per stretch. Until those are entered, only stops are flagged.

---

### 4.9 Login, roles and the phone's token

**Files:** [security.py](../backend/app/core/security.py), [deps.py](../backend/app/api/v1/deps.py)

**Login: [`login()`](../backend/app/api/v1/auth.py#L130)**

1. Find the user by email.
2. Compare the password with the stored **bcrypt** hash. The password itself is never stored.
3. Return a **JWT**: a signed note that says who you are and when it expires (12 hours).

**Every later request**

1. The app sends `Authorization: Bearer <token>`.
2. [`get_current_user()`](../backend/app/api/v1/deps.py#L22) checks the signature and the expiry, then **loads the user from the database**. The role is read from there, not from the token, so suspending an account works at once.
3. [`require_roles()`](../backend/app/api/v1/deps.py#L48) allows or refuses (403). Three ready-made guards: `MANAGER`, `OFFICE`, `CASHIER`.
4. A Dispatcher must also be assigned to the trip: [`assert_assigned_to_trip()`](../backend/app/application/operations/guards.py#L12).

**Nobody can make themselves staff.** Registering always creates a passenger: [`execute()`](../backend/app/application/identity/register_passenger.py#L56). Staff accounts are made by the Terminal Manager.

**The camera phone** has no user account. It has its own random token, shown once and stored only as a hash: [`new_device_token()`](../backend/app/core/security.py#L52). Why plain SHA-256 here, and bcrypt for passwords? A password can be guessed from a dictionary, so its hash must be slow. A 32-byte random token cannot be guessed, so a fast hash is enough.

**SOS: [`execute()`](../backend/app/application/safety/sos.py#L83)** saves the alert **first**, then tries to send the text messages, then records what really happened to each. If the SMS gateway is dead, the emergency is still on record and the office still sees it. SMS is off by default (`SMS_PROVIDER=disabled`), and the app says plainly that no text was sent.

---

### 4.10 The two Flutter apps

**The pattern**, in both apps:

```
Screen (views/ or modules/)  -- shows data, takes taps
   |
ViewModel                    -- holds the screen's state, tells it to redraw
   |
Repository (data/repositories/) -- one method per endpoint, turns JSON into objects
   |
ApiClient (core/network/)    -- the only class that knows HTTP
```

| File | Why it matters |
|---|---|
| [`_RootRouter`](../mobile/lib/main.dart#L93) | Chooses the first screen from the **role the server gave**. An early version guessed the role from the email address, which anyone could fake |
| [`ApiClient`](../mobile/lib/core/network/api_client.dart#L19) | Adds the token; turns 401, 409 and the rest into typed errors; a 401 anywhere returns the user to sign-in |
| [`AuthProvider`](../mobile/lib/viewmodels/auth_provider.dart#L14) | Sign-in state. On opening, a saved token is checked with the server, not trusted |
| [`TokenStorage`](../mobile/lib/core/storage/token_storage.dart#L9) | Keeps the token encrypted |
| [`ReservationViewModel`](../mobile/lib/viewmodels/reservation_viewmodel.dart#L18) | One reservation's screen. Asks the server every 15 seconds whether the seat is Paid |
| [`OfflineSyncService`](../mobile/lib/core/offline/offline_sync_service.dart#L49) | The Dispatcher's offline queue (below) |
| [`OperatorShell`](../operator_console/lib/core/layout/operator_shell.dart#L46) | The console's menu. Pages marked `managerOnly` are hidden from the Cashier |
| [`ConsoleRouterDelegate`](../operator_console/lib/core/layout/console_router.dart#L43) | Makes each console page an address, so Refresh and Back work |

**Hiding a page is not security.** The menu hides pages the Cashier cannot use, but the real guard is on the server. If someone calls the address directly, the server answers 403.

**The offline queue: [`flush()`](../mobile/lib/core/offline/offline_sync_service.dart#L196)**

The Dispatcher can list a walk-in, mark a seat Paid or cancel a seat with no signal. It is saved on the phone and sent when the connection returns.

- Each walk-in has its own `client_request_id`. If the first try did arrive, the server returns the same booking instead of making a second.
- A Paid mark keeps the time the cash was taken, not the time it was sent.
- Paid marks go first, because they may save a seat from being freed.
- If the server refuses a mark for good, the Dispatcher is told why.

**Check yourself.** The signal drops right after the Dispatcher lists a walk-in, and the app sends it again. Why is there one booking and not two? (The same `client_request_id`, plus a UNIQUE key in the database.)

---
## Part 5. The formulas, worked by hand

Practice these on paper. A panel that doubts you understand the code will ask for one.

### 5.1 Haversine: distance between two GPS points

```
a = sin²(Δlat/2) + cos(lat1) · cos(lat2) · sin²(Δlon/2)
d = 2 · 6,371,000 · asin(√a)        in meters; angles in radians
```

Code: [`haversine_m()`](../backend/app/application/tracking/geometry.py#L18). Example from the demo route: Ecoland to Digos is **42.6 km** in a straight line.

### 5.2 Nearest stop and ETA

A van reports (6.80, 125.40) and no speed. Distances to the demo route's stops:

| Stop | Distance | |
|---|---|---|
| 1 Ecoland | 35.2 km | |
| 2 Digos | **7.3 km** | nearest, so the van is "at stop 2" |
| 3 Kidapawan | 41.3 km | |
| 4 Cotabato | 135.6 km | |

Planned pace: the route is 179.8 km in 5 hours = **36 km/h**.

- Kidapawan: 41.3 ÷ 36 = **about 69 minutes**
- Cotabato: (41.3 + 96.0) ÷ 36 = **about 229 minutes**

Notice the known error. The van is 7.3 km from Digos and may not have reached it yet, but Digos already has no ETA, because only stops **after** the nearest one are listed.

### 5.3 IoU: how much two boxes overlap

```
IoU = area of overlap ÷ area covered by both together
```

Two 10 × 10 boxes, one moved 5 to the right: overlap 50, union 100 + 100 − 50 = 150. IoU = **0.33**. That is below 0.50, so they are kept as two people. Code: [`iou()`](../edge_app/app/src/main/java/com/sabaygo/edge/track/Box.kt#L21).

### 5.4 Which side of the door line

```
side = inside × ( dx·(y − y1) − dy·(x − x1) ) ÷ length of the line
```

Positive means the cabin side. This is the *cross product*. Code: [`cabinward()`](../edge_app/app/src/main/java/com/sabaygo/edge/track/DoorLine.kt#L18).

The line runs from (0.2, 0.5) to (0.8, 0.5), with the cabin above it (`inside = −1`; y grows downward in an image).

- The person's middle is at y = 0.60: −1 × 0.6 × 0.10 ÷ 0.6 = **−0.10** → outside
- Then at y = 0.45: −1 × 0.6 × (−0.05) ÷ 0.6 = **+0.05** → cabin

It went from outside to cabin and passed the 0.03 margin, so it is **one boarding**.

### 5.5 The fees

Section 4.4 has the full example. The short form: passengers × price × 0.15, plus 75 per trip, plus 50 per day.

### 5.6 The counting metrics

For each test photo, error = counted − true.

| Metric | Meaning | Errors of 0, −1, 0, +1, −2 |
|---|---|---|
| **MAE** | Average size of the error | (0+1+0+1+2) ÷ 5 = 0.8 |
| **RMSE** | The same, but big errors weigh more | √((0+1+0+1+4) ÷ 5) = 1.10 |
| **Bias** | Average error with its sign. Negative means it misses people | (0−1+0+1−2) ÷ 5 = −0.4 |
| **Exact** | How often it is exactly right | 2 of 5 = 40 % |

Code: `ai_service/eval/metrics.py`.

---

## Part 6. Every other file, in one line each

Use this to answer "what is this file?" The files in Part 4 are not repeated in full.

### 6.1 Backend: the API files (`backend/app/api/v1/`)

151 endpoints in 19 files. With the server running, `http://localhost:8000/docs` lists them all and lets you try them.

| File | Endpoints | For |
|---|---|---|
| `auth.py` | 5 | Register, sign in, own profile, close the account |
| `bookings.py` | 9 | Reserve, walk-in, seats left, my bookings, mark Paid, cancel |
| `trips.py` | 6 | Trip search, terminals, the Dispatcher's trips, stops, fares |
| `operations.py` | 21 | "I'm here to pay", assign, start, depart, arrive, void, door check, Boarding Audit |
| `statements.py` | 8 | A trip's fees, payments, the operator's share, parking |
| `edge.py` | 6 | The camera phone: session, door line, events, photos, GPS, reports |
| `tracking.py` | 5 | A van's position, its trail, the manager's map, vans on the road |
| `devices.py` | 7 | The pool of camera phones: add, check out, return, retire |
| `fleet.py` | 15 | Operators, vans, van photos, staff accounts, the Van Status Board |
| `config.py` | 22 | Settings, terminals, routes, fares, speed limits, timetable, posting trips |
| `roster.py` | 6 | Import and export of the member list |
| `special_trips.py` | 8 | Renting a whole van |
| `home_pickups.py` | 7 | Picking up a disabled or elderly passenger at home |
| `driving_flags.py` | 2 | List and review flags |
| `disputes.py` | 5 | An operator contests a flag |
| `messaging.py` | 7 | Conversations |
| `notifications.py` | 3 | Alerts, and marking them read |
| `sos.py` | 4 | Raise, list, acknowledge, resolve an emergency |
| `users.py` | 5 | A passenger's settings and saved destinations |
| `deps.py` | none | The login check and role guards |

### 6.2 Backend: the use cases (`backend/app/application/`)

| File | What it does |
|---|---|
| `booking/reserve_seat.py` | Reserve one seat (app or walk-in) |
| `booking/cash.py` | Mark Paid, find by name or code, cancel |
| `booking/unpaid_release.py` | The 60-second release job |
| `booking/home_pickup.py` | A relative books for a disabled or elderly passenger, with a pin and an optional photo |
| `edge/ingestion.py` | Everything the camera phone uploads |
| `edge/ledger.py` | Which trip an event belongs to |
| `edge/checking.py` | Door count against the list, before departure |
| `edge/capacity.py` | Over 14 aboard, road pickups, trip ended |
| `edge/missing_share.py` | The missing 15 % |
| `edge/evidence.py` | When a trip is Unaudited |
| `edge/chain.py` | The hash chain |
| `edge/boarding_audit.py` | Gathers a day's camera findings for the manager's page |
| `edge/retention.py` | Deletes old photos and GPS; keeps what is under dispute or review |
| `finance/statement.py` | Terminal fees and the operator's share |
| `finance/disputes.py` | Disputes of driving flags |
| `operations/trip_lifecycle.py` | Assign, start, void, change van, arrive |
| `operations/boarding.py` | The passenger list, and Depart |
| `operations/check_in.py` | "I'm here to pay", with the geofence |
| `operations/guards.py` | A Dispatcher acts only on their own trip |
| `operations/non_passenger.py` | "Not a passenger trip": fuel, repair, errands |
| `operations/special_trips.py` | Van rental: request, agree on a fee, pay |
| `operations/van_board.py` | Each van's state right now |
| `scheduling/generate_trips.py` | Makes dated trips and their seats from the timetable. Safe to run twice |
| `scheduling/conflicts.py` | A van or Dispatcher cannot be in two places. Adds 45 minutes to turn around |
| `tracking/nahgm.py`, `geometry.py` | Position, ETA, distance |
| `tracking/driving.py`, `flags.py` | Driving flags |
| `tracking/access.py`, `road.py` | Who may see a van; the list of vans on the road |
| `messaging/service.py` | Who may message whom. The office is one shared inbox |
| `notifications/service.py` | Writes alerts |
| `safety/sos.py` | Emergencies |
| `roster/importing.py`, `exporting.py` | Checks a spreadsheet row by row before saving; exports for backup or LTFRB |
| `identity/` | Register, edit profile, close account, how a name is shown |

### 6.3 Backend: the rest

| File | What it does |
|---|---|
| `app/main.py` | Starts everything: routes, jobs, the error handler |
| `app/config.py` | Reads `.env`, and stops the server if something is wrong |
| `app/core/db.py` | The database connection pool and session |
| `app/core/exceptions.py` | The list of refusals and their HTTP codes |
| `app/core/timezone.py` | Everything is Manila time. MySQL stores time with no zone, so reading it as UTC would shift it by 8 hours |
| `app/core/images.py` | Reads the first bytes of an upload to see if it is really an image |
| `app/domain/enums.py` | Every allowed status |
| `app/domain/policies.py` | What each setting may be |
| `app/domain/value_objects.py` | Phone number, plate, licence, and `Segment` |
| `app/infrastructure/models/__init__.py` | All tables as Python classes |
| `app/infrastructure/clients/sms_client.py` | Sends SOS texts through an Android phone or Twilio |
| `scripts/tracking_simulator.py` | Fakes a moving van for demos. Development only |
| `scripts/nahgm_benchmark.py` | Measures the ETA |
| `scripts/create_first_manager.py` | The first office account on an empty system |
| `scripts/seed_alpha.py`, `seed_live_now.py` | Demo data |

### 6.4 The phone app (`mobile/lib/`)

| Folder or file | What it does |
|---|---|
| `main.dart` | Starts the app and picks the first screen by role |
| `core/config/` | The server's address |
| `core/network/` | `ApiClient` and the typed errors |
| `core/offline/` | The Dispatcher's offline queues |
| `core/design/` | Colors, sizes and shared widgets |
| `data/repositories/` | One file per topic: trips, bookings, operations, tracking, SOS and others |
| `viewmodels/` | The state behind each screen |
| `views/auth/` | Welcome, sign in, sign up |
| `views/home_search/` | Pick a destination and a departure |
| `views/reservations/` | My trips, and one reservation with its code |
| `views/tracking/` | My van on the map; vans on the road |
| `views/dispatcher/trip_manifest_screen.dart` | **The Dispatcher's main screen**: collect cash, see the list and the camera's count, Depart |
| `views/dispatcher/walk_in_screen.dart` | List a walk-in |
| `views/home_pickup/`, `views/special_trips/` | Home pickup; rent a van |
| `views/safety/sos_button.dart` | SOS. Two taps on purpose, to avoid false alarms |
| `views/messages/`, `notifications/`, `profile/` | As named |

### 6.5 The office console (`operator_console/lib/`)

| Folder in `modules/` | Page | Manager only? |
|---|---|---|
| `live_map/` | Overview: map, live vans, today's figures | Yes |
| `door_cameras/` | What each van's camera sees, and its health | Yes |
| `trip_monitor/` | Trips: the day's sheet; assign, start, pay | |
| `schedule_management/` | Trip Schedules: the timetable | Yes |
| `van_board/` | Van Status Board | |
| `special_trips/` | Van rentals | |
| `start_review/` | Review Starts: trips the system started itself | Yes |
| `boarding_audit/` | Boarding Audit: the camera against the list; bill or clear | Yes |
| `driving_flags/`, `disputes/` | Driving Flags; Disputes | |
| `remittance/` | Money: each van's statement | |
| `messaging/`, `emergency/` | Messages; Emergencies (SOS) | |
| `setup/` | Setup: terminals, route, fares, vans, staff, phones, rules | Some steps |
| `fleet_management/`, `phones/`, `policy_editor/` | Parts used inside Setup | |

### 6.6 The camera phone app (`edge_app/.../edge/`)

| File | What it does |
|---|---|
| `HomeActivity.kt` | The main screen: status, set-up, drawing the door line |
| `OverlayView.kt` | Draws the line and lets the Dispatcher drag it |
| `ChecklistActivity.kt` | Checks permissions and battery settings before a trip |
| `BenchActivity.kt`, `bench/` | Times the model on the phone |
| `count/CountingService.kt` | Runs everything in the background |
| `count/Pipeline.kt` | Camera frame to door event |
| `count/TapoCamera.kt`, `GlFrames.kt` | Finds and reads the Tapo camera |
| `count/Stills.kt` | Pixelated photos, and the covered-lens check |
| `count/Live.kt` | What the screen shows now |
| `count/Trace.kt` | A debug log of each frame |
| `vision/Detector.kt` | YOLOv8n |
| `track/` | ByteTrack, Kalman, matching, the door line |
| `link/Link.kt` | Settings, the server's clock, HTTP |
| `link/Outbox.kt` | The offline queue and the uploader |

### 6.7 Model evaluation (`ai_service/`)

| File | What it does |
|---|---|
| `inference.py` | The counting rule: person, score 0.45, IoU 0.50 |
| `eval/build_coco_manifest.py` | Picks test photos with 0 to 14 people |
| `eval/degrade.py` | Makes them darker, blurrier or smaller |
| `eval/evaluate.py` | Runs the model on all of them and writes the report |
| `eval/metrics.py` | MAE, RMSE, bias, detection rates |
| `tools/person_only.py` | Cuts the model down to its "person" output. The count is identical |

### 6.8 Documents worth reading next

| Document | For |
|---|---|
| `SabayGo-System-Information.md` | A longer description of the system (12 November; check it against this guide) |
| `DEMO_SCRIPT.md` | The demo, step by step |
| `KNOWN_ISSUES.md` | Open defects |
| `MANUSCRIPT_CORRECTIONS.md` | Where the paper and the code disagree |
| `DEPLOYMENT.md` | How it would run on a real server |

---

## Part 7. Tests, results and limits

### 7.1 How it is tested

- **Journey tests** (`backend/tests/integration/`): scripts that act as each role against a running server and check every reply. `run_all_journeys.sh` runs them and saves a report.
- **Rule tests without a database**: `test_driving_flags.py`, and 15 tests of the tracker in `edge_app`.
- **App tests**: 177 in the phone app.
- **Experiments**: the reservation lock, the model, the phone's speed, the ETA.

**The last full runs on record are from 1 December.** At 8 PM, 1,341 checks passed and none failed. At 10 PM one failed, in a test that cannot run that late at night; it passed the next morning. Both runs are from **before** the 17 December money change. `test_one_price.sh` and `test_missing_share.sh` were written for the new rules, but no saved report includes them yet. Run the whole suite before the defense, so you have a current number to quote (see 9.3, step 4).

### 7.2 The numbers to memorize

| What | Result | Source in `docs/` |
|---|---|---|
| Reservation lock, 10 to 100 at once, limit 10 | Always exactly 10 bookings on 10 different seats | `benchmarks/locking_2026-08-24.txt` |
| Time for 100 at once | Half within 1.4 s, 95 % within 2.0 s | the same |
| Counting people in photos, 320 px (as on the phone) | MAE 0.452; exactly right 70.2 %; within one 92.0 % | `benchmarks/ai_count_2026-11-16_1621_imgsz320.txt` |
| The same at 640 px | MAE 0.339; exactly right 74.7 % | `benchmarks/ai_count_2026-11-16_1554_imgsz640.txt` |
| Photos tested | 1,643 COCO photos the model was not trained on, in 7 conditions | the same |
| Model speed on the phone | 26 ms a frame at 320 px | `benchmarks/edge_sweep_2026-10-18.md` |
| **Door counting, two desk tests** | **12 of 16 crossings: all 8 exits, 4 of 8 entries** | `UPDATE_2026-11-25.md` |
| GPS on a real drive | 1,089 readings; half within 1.8 m, as the phone reports it | `PROGRESS_LOG.md`, 26 November |
| ETA | Average error 34 minutes (simulated drive) | `benchmarks/nahgm_2026-11-16_1527.txt` |
| Vans one server can track | 50 vans, one reading a second, 95 % within 0.5 s | the same |

**Be very clear about the third and seventh rows.** The 70.2 % measures counting people **in one photo**. The system counts people **crossing a line in video**. They are different tasks. The only measurement of the real task is the desk test, where half of the entries were missed. The frames suggest the camera was too close. If asked how accurate the door count is, give the desk-test number. A new test with the camera placed properly, above a door, is the most useful thing you can still do before the defense.

### 7.3 Limits to say before the panel finds them

| Limit | What to say |
|---|---|
| Door counting is not proven in a moving van | "We measured two desk tests. The recorded frames point to the camera being too close. A van test is next." |
| Errors in the count add up over a trip | "Aboard is entries minus exits, so one miss stays until the end. That is why the count never charges anyone, and a person decides." |
| The model was not trained on van cabins | "It is pretrained on COCO. Hanging clothes were once seen as a person. Training on van photos would help." |
| ETA is rough | "Straight lines, and the next stop drops out early. Both causes are known." |
| The hash chain has no secret | "It shows tampering. It does not prevent it." |
| One server process only | "Enough for one cooperative. More would need a shared lock for the jobs." |
| One account may reserve many seats | "There is no limit per passenger. Unpaid seats are freed 30 minutes before departure." |
| Not yet on the internet | "It runs on a laptop on the local network, over plain HTTP. The design for a server with HTTPS is written but not built." |
| Sign-in has no limit on tries | "A lockout after several wrong passwords should be added before real use." |
| A GPS reading sent twice is saved twice | "Door events are protected by their ID. GPS readings are not yet." |
| GPS departure, home pickup and rental speed are off | "They wait for A2Z's own measurements. The settings are empty on purpose." |

### 7.4 Comments that promise more than the code does

The files have long comments, and a panelist may read one aloud. These four say more than the code does.

| Where | The comment says | What is true |
|---|---|---|
| `seat_repository.py`, header | The UNIQUE key makes a double seat impossible even if the lock fails | It keeps one row per seat and leg. The lock is what prevents overbooking (section 4.1) |
| [`generate_code()`](../backend/app/domain/entities/booking.py#L126) | The caller tries again if a code is already taken | No retry exists; the request would fail. With about a billion codes this is very unlikely |
| [`login()`](../backend/app/api/v1/auth.py#L130) | A wrong email takes about as long as a wrong password | A wrong email is faster, because no password is checked. Someone timing replies could learn which emails exist |
| `domain/entities/booking.py`, "transitions" | `mark_paid()`, `check_in()`, `board()` and `cancel()` guard each change | The use cases check the rules themselves and change the database row. Only `create()` and `generate_code()` are called |

---
## Part 8. Questions the panel may ask

Answer in your own words. Each answer is short on purpose: say it, then stop.

### The system

**1. What is new here? Booking apps already exist.**
The combination: a seat lock, a cash list, and an independent count from a camera at the door. A paper list can leave a person out. The camera does not read the list, so the two can disagree, and that disagreement is the evidence.

**2. Who writes the rules, you or A2Z?**
A2Z. The 15 %, the ticket, the parking and the one price come from them. Values they may change are settings, not code.

**3. Why no online payment?**
A2Z takes only cash. The system records who received it and when. It holds no money.

**4. Did you write this code? Did you use AI?**
Tell the truth. More than 100 commits in this repository name Claude as co-author, so the panel can see it for themselves. Find out **before** the defense what your adviser and the university require you to disclose. Then say what the group did (the interviews with A2Z, the rules, the decisions, the tests at the terminal), and show that you understand the code by explaining any part they open. That is what this guide is for.

### Reservations

**5. What happens if two people reserve the last seat at once?**
The first one locks the trip's seats. The second waits, then reads the new state and is told there is no seat. (Draw the table in 4.1.)

**6. Pessimistic or optimistic locking? Why?**
Pessimistic: lock first, then read. Optimistic lets both try, and makes one retry. With only 14 seats, many people want the same rows, so retries would be common.

**7. Can it deadlock?**
Every reservation on a trip asks for the same rows with the same query, so they normally wait in line instead of in a circle. If MySQL does report a deadlock, the code catches it and the passenger is told to try again.

**8. Is that slow?**
100 at once finished in about 2 seconds. Real use is a few people per trip.

**9. Can someone reserve and not pay?**
Yes, until 30 minutes before departure. Then the seat is freed for a walk-in.

**10. What if the Dispatcher took the cash but had no signal?**
The mark is kept on the phone with its time. If the seat was freed meanwhile, the server gives it back, or alerts the manager if the van is full.

### Money

**11. Compute the fees for 8 passengers at ₱500, first trip of the day.**
8 × 500 = 4,000. 15 % = 600. Plus 75, plus 50 = **₱725**. The operator keeps **₱3,275**.

**12. What stops a Dispatcher from pocketing a fare?**
Nothing can stop it completely. But a person who boards without being on the list makes the door count higher than the list. Depart is then blocked until the Dispatcher lists them or writes a reason, and the manager sees both.

**13. What if the camera is wrong?**
It charges nothing. It shows an amount, and the Terminal Manager bills or clears it with a reason.

**14. Why does the paper say something different about the 15 %?**
(Have your answer ready. See warning 1.) The rule changed after A2Z's interview on 17 December. The system keeps the old rule as a setting, and each statement keeps the rule it opened with.

### The camera

**15. Did you train the model?**
No. YOLOv8n comes already trained on COCO. We chose the threshold, measured it, and built the tracking and the door line around it. So there are no training curves to show.

**16. Why YOLOv8n and not a bigger model?**
It must run on a phone, many times a second, for hours. *n* is the smallest version.

**17. Why 0.45?**
It is a trade-off. Lower finds more people but invents some, which accuses honest crews. At 0.45 a false extra person appeared in 2.3 % of test photos (320 px).

**18. How accurate is the door count?**
In two desk tests it caught 12 of 16 crossings: every exit, and half of the entries. The camera seems to have been too close. (Then stop. Do not quote 70 % here.)

**19. What is ByteTrack for?**
It gives each person a number from frame to frame, so one person walking in is counted once and not 20 times.

**20. Can it count someone twice?**
Yes, if they step out and in again. That is one exit and one more entry, so the total aboard stays right.

**21. Is it facial recognition?**
No. It finds the shape of a person. The photo is pixelated on the phone before it is sent, and only the Terminal Manager can open it.

**22. What if the lens is covered, or the phone dies?**
The trip is marked Unaudited with the reason. It is never counted as zero.

**23. Why is the model on the phone and not on the server?**
Sending video costs data, fails with a weak signal, and carries passengers' faces off the van.

### Tracking

**24. Is NAHGM artificial intelligence?**
No. It is geometry: distance formula, nearest stop, distance divided by speed.

**25. Why haversine and not a map service's road distance?**
It needs no internet service and no fee. The cost is that roads are longer than straight lines, 1.26 times on the Cotabato route, so far ETAs come out early.

**26. What if there is no signal on the road?**
The phone saves every reading and sends them later. On 26 November it uploaded a drive up to 7.6 minutes late, with nothing lost. Meanwhile the app shows the last position with its age.

### Security and privacy

**27. How are passwords kept?**
As bcrypt hashes. Nobody can read them, including us.

**28. What if someone steals a login token?**
It works until it expires, at most 12 hours. Suspending the account stops it at once, because the server checks the account on every request.

**29. Can a passenger make themselves a manager?**
No. Registration always creates a passenger. The server checks the role on every request.

**30. What about SQL injection?**
Queries go through SQLAlchemy, which sends values separately from the SQL text. The few hand-written queries use named parameters too.

**31. Which parts of the Data Privacy Act did you apply?**
Photos are pixelated and kept 30 days. A van's position is treated as the driver's personal data, so few people see it. A passenger can close their account. Passengers see a privacy notice about the camera.

### Quality and the future

**32. How do you know it works?**
Over 1,300 automatic checks that act as each role, plus the measured experiments. (Quote your newest run.)

**33. What would you do with two more months?**
Test the door count in a real van and train on those photos. Fix the two ETA errors. Put the server online with HTTPS.

**34. What is the weakest part?**
The door count, because entries are still missed when the camera is badly placed. That is why a person always decides.

**35. Can other cooperatives use it?**
Fares, fees, routes and times are settings. It is built for one cooperative at a time, so each would need its own copy.

---

## Part 9. "Show me where" and "change it now"

### 9.1 Show me where

| "Show me where…" | Open |
|---|---|
| the seat is locked | [`allocate_seat()`](../backend/app/infrastructure/repositories/seat_repository.py#L85) |
| a seat becomes Paid | [`mark_paid()`](../backend/app/application/booking/cash.py#L197) |
| unpaid seats are freed | [`run()`](../backend/app/application/booking/unpaid_release.py#L65) |
| the 15 % is computed | [`share_of()`](../backend/app/application/finance/statement.py#L187) |
| the fees are added up | [`recompute()`](../backend/app/application/finance/statement.py#L473) |
| Start is blocked | [`start()`](../backend/app/application/operations/trip_lifecycle.py#L195) |
| Depart is blocked by the camera | [`execute()`](../backend/app/application/operations/boarding.py#L120) |
| YOLO runs | [`infer()`](../edge_app/app/src/main/java/com/sabaygo/edge/vision/Detector.kt#L129) |
| boxes are merged (NMS) | [`persons()`](../edge_app/app/src/main/java/com/sabaygo/edge/vision/Detector.kt#L168) |
| a person is tracked | [`update()`](../edge_app/app/src/main/java/com/sabaygo/edge/track/ByteTrack.kt#L83) |
| a crossing is counted | [`DoorCounter`](../edge_app/app/src/main/java/com/sabaygo/edge/track/DoorLine.kt#L59) |
| the photo is blurred | [`pixelate()`](../edge_app/app/src/main/java/com/sabaygo/edge/count/Stills.kt#L49) |
| the count is compared with the list | [`recheck()`](../backend/app/application/edge/checking.py#L89) |
| the missing 15 % is computed | [`of()`](../backend/app/application/edge/missing_share.py#L152) |
| events are chained | [`append()`](../backend/app/application/edge/chain.py#L54) |
| the distance formula is | [`haversine_m()`](../backend/app/application/tracking/geometry.py#L18) |
| the ETA is computed | [`_compute_etas()`](../backend/app/application/tracking/nahgm.py#L512) |
| overspeeding is found | [`_overspeed()`](../backend/app/application/tracking/driving.py#L163) |
| the password is checked | [`verify_password()`](../backend/app/core/security.py#L19) |
| a role is refused | [`require_roles()`](../backend/app/api/v1/deps.py#L48) |
| offline work is sent | [`flush()`](../mobile/lib/core/offline/offline_sync_service.dart#L196) |
| an emergency is saved | [`execute()`](../backend/app/application/safety/sos.py#L83) |

### 9.2 Change it now

Panels like to ask for a small live change. Practice these three.

**Change a rule without code.** Console → Setup → Rules & Settings → change the unpaid cutoff from 30 to 20. Explain: it is a new row in `cooperative_policies`, and the job reads it on its next run.

**Change the model's threshold.** The count uses the two 0.45 defaults (`highScore`, `newTrackScore`) in `track/ByteTrack.kt`. `CONF` in `vision/Detector.kt` is the same number for the preview and the benchmark, and `ai_service/inference.py` has it for the evaluation. Change all three so they agree, then rebuild the app. Explain the trade-off from question 17.

**Add an endpoint.** In order: a function with `@router.get(...)` in the right file of `api/v1/`, a guard in its signature, the rule in a use case in `application/`, then try it at `http://localhost:8000/docs`.

### 9.3 Before the defense

The shell on this laptop is fish. These commands work in it, from the project folder.

1. **Back up the database.** (`db/backups/` is not sent to Git.)

   ```
   docker compose exec -T mysql sh -c 'exec mysqldump -uroot -p"$MYSQL_ROOT_PASSWORD" "$MYSQL_DATABASE"' > db/backups/before_047.sql
   ```

2. **Apply migrations 045 to 047.** It skips the ones already applied.

   ```
   ./db/apply.sh
   ```

3. Start the system with `./run.sh`. Then check in Setup → Fares that each route has its one price, and in Rules & Settings that the unpaid cutoff is 30.
4. Run the whole test suite on a **scratch** database and keep the report. Never run it on your real one: `run_all_journeys.sh` calls `db/reset-dev.sh`, which **erases** the database, several times. `PROGRESS_LOG.md` has the settings (search for "Testing on a scratch database").
5. Ask A2Z for the name of their data privacy contact. The app's privacy notice still shows the placeholder "[name and position to be supplied by A2Z]" (`privacy_contact` in `api/v1/trips.py`).
6. Walk one trip from posting to arrival, with each member playing a role.

---

## Part 10. Glossary

| Term | Meaning |
|---|---|
| **API** | The list of requests a server accepts |
| **Asynchronous** | The server does other work while it waits for the database |
| **Bounding box** | The rectangle the model draws around a person |
| **ByteTrack** | The method that follows each person from frame to frame |
| **COCO** | A public set of labeled photos; the model was trained on it |
| **Commit** | Make a transaction's changes permanent |
| **DCOTT ticket** | The ₱75 terminal ticket for each trip |
| **Edge** | Work done on the device itself, here the phone, and not on the server |
| **Geofence** | A circle on the map; the system checks whether a point is inside |
| **Hash (SHA-256)** | A fingerprint of data. Change one letter and it is completely different |
| **Idempotent** | Doing it twice has the same result as doing it once |
| **IoU** | How much two boxes overlap, from 0 to 1 |
| **JWT** | A signed login token |
| **Kalman filter** | Predicts where a moving thing will be next, then corrects itself |
| **Leg** | The road between two neighboring stops |
| **Migration** | A numbered file that changes the database's structure |
| **NAHGM** | Node-Aligned Haversine Geofenced Monitoring: our tracking method |
| **NMS** | Merging several boxes on the same person into one |
| **Operator** | The van's owner, who always drives. Has no account |
| **ORM** | Using tables as Python classes (SQLAlchemy) |
| **Overbooking** | The same seat reserved twice |
| **Pessimistic locking** | Lock first, then read and write |
| **Repository** | The one file allowed to read or write a certain table |
| **Terminal fees** | The 15 % + the DCOTT ticket + parking (+ any billed missing share) |
| **Transaction** | A group of changes that all happen, or none do |
| **Unaudited** | A trip the camera could not watch |
| **Use case** | One business action, such as "reserve a seat" |
| **YOLOv8n** | "You Only Look Once", version 8, nano size: the person detector |
