# Handoff: the rules that changed on 17 December 2026

*For Liam, who updates our documents next, and Carl, who does the UX tasks
audit. It says what changed in the system, before and after, what is planned
but not built, and which document needs which edit. The starter prompts are
at the end (section 8).*

## 1. The short version

A2Z was interviewed. Their answers reversed two of our rules and added
three. All five are **built and tested**. One more change, how the camera
counts people, is **planned and not built**: do not write it into any
document as if it exists.

| | State on 17 Dec |
|---|---|
| Code | Built. Full test suite: 1,432 checks passed, 0 failed |
| Git | Pull request **#37**, branch `a2z-interview-rules`. Work on that branch until it is merged. It conflicts with #36 in three files |
| Real database | Still the old version (migration 044). Run `./db/apply.sh` once before starting the new code. It keeps the data |
| Route price | Not typed in yet. After `apply.sh`, every Ecoland–Cotabato passenger pays the ₱363 already in the system, until the Terminal Manager types the new price in Setup → Fares |
| Tried in a real van | No. Nothing here has been tested with the Tapo camera in a van |

## 2. Before and after

| Rule | Before | Now |
|---|---|---|
| **Fare** | By drop-off: each pair of terminals had its own fare | **One price per route.** Off at Kidapawan on a Cotabato van still pays the Cotabato price |
| **A2Z's 15 %** | 15 % of a **full van** (14 seats), whoever boarded (since 1 Dec) | 15 % of **each paid passenger's fare**. 5 passengers, 15 % of 5 fares |
| **Passenger picked up on the road** | Allowed; the fare was the driver's. The manager got an alert with no amount | Shown as **missing 15 %**. The Terminal Manager bills it to the van or clears it with a reason |
| **Who may collect fares** | The trip's Dispatcher, but the app also told people to wave a van down and pay the driver | Only A2Z's own Dispatchers, or the Cashier on a trip with no Dispatcher. Drivers never. The "wave down" text is gone |
| **Waiting time** | No limit. Start opened 30 minutes before the trip time | **2 h 30 at most.** The trip time is the latest the van may leave. It may start early once all 14 seats are paid |
| **No Dispatcher available** | The trip could not start | **Camera only**: the Cashier takes the cash, and the trip starts only while the van's camera is working |
| **Name of a camera** | The phone's model | The route of its current trip: "Camera · Ecoland – Cotabato City" |
| **Vans on the road, in the passenger app** | Position and free seats | Position only |

### The money, worked out

A ₱650 route, the van's first trip of the day, 5 passengers paid, and the
camera later sees 2 people picked up on the road:

| | Before (1 Dec rule) | Now |
|---|---|---|
| A2Z's 15 % | 14 × ₱650 × 15 % = ₱1,365.00 | 5 × ₱650 × 15 % = **₱487.50** |
| DCOTT ticket, per trip | ₱75.00 | ₱75.00 |
| Parking, per van per day | ₱50.00 | ₱50.00 |
| **Terminal fees, before Start** | ₱1,490.00 | **₱612.50** |
| Operator's share of the ₱3,250 | ₱1,760.00 | **₱2,637.50** |
| The 2 road pickups | Nothing to pay | 2 × ₱650 × 15 % = **₱195.00 missing** |
| Terminal fees if the manager bills it | – | ₱807.50 |

Billing the ₱195 does not reduce the operator's share on the statement: that
cash was never on the list.

## 3. How each new rule works

**One price per route.** Setup → Fares has one price field for each route,
with the date it takes effect. Passengers still choose where they get off,
but the price is the same. A seat already reserved keeps its old fare.
*Setting:* `fare_rule`. *Code:* `fare_repository.py`.

**15 % per passenger.** Counted on the paid seats on the list, booked and
walk-in. A passenger added after the payment adds their own 15 %. Statements
that already had a payment kept the old rule. *Setting:* `fee_basis`.
*Code:* `finance/statement.py`.

**The missing 15 %.** The camera's count is compared with the list:

> missing people = more aboard than listed when the van left + people who
> boarded on the road
>
> missing 15 % = missing people × the route's price × 15 %

- Someone who steps out and comes back at the same place within 30 minutes
  is not counted again, so a rest stop accuses nobody.
- If the camera was not working, the screen says "not known", never ₱0.
- The camera bills nothing. After the van arrives, the Terminal Manager
  decides on **Boarding Audit**, once per trip: add it to the van's fees, or
  clear it with a written reason. Once billed, the van gets no next trip
  until it is paid.

*Code:* `edge/missing_share.py`.

**The waiting limit.** Loading opens 2 h 30 before the trip time. Start
opens 30 minutes before the trip time as always, or earlier once all 14
seats are **paid** (reserved is not enough). If the van is still there at
the trip time, the Dispatcher, the Cashier and the Terminal Manager get
"Must leave now", once. The system never marks a van as gone because of the
clock. *Setting:* `max_wait_minutes` = 150. *Code:* `operations/waiting.py`.

**Camera only.** The office picks "Camera only" in the Dispatcher list. On
that trip alone, the Cashier marks seats Paid, adds walk-ins, cancels,
answers for anyone the camera saw who is not on the list, and marks the trip
arrived. On any other trip the Cashier is refused. The passenger app says
"pay the Cashier". Home pickups and van rentals still need a Dispatcher.
*Code:* `operations/guards.py`, `trip_lifecycle.py`, `counter_panel.dart`.

**Also fixed:** picking a van no longer clears the Dispatcher (or the
reverse), and a Dispatcher can now add walk-ins only to their own trip.

## 4. What did not change

- Cash only, no refunds, 14 seats, no seat numbers.
- ₱75 DCOTT ticket per trip and ₱50 parking per van per day.
- A reservation boards at the starting terminal. Home pickup is the only
  exception.
- An unpaid reservation is released 30 minutes before departure.
- A van that is not full may still start up to 30 minutes early.
- Operators dispute **driving flags only**, not fares. A2Z did not ask for
  fare disputes back.
- The camera's count never sets a fare or a fee by itself.

## 5. Planned, not built: how the camera counts

**The idea.** Stop counting people going in and out of the door. Count the
passengers sitting in the van instead. Decided on 17 Dec: do it **later**.

| | Now (built) | Planned |
|---|---|---|
| Camera looks at | The door | The seats, from high at the front |
| What it counts | People crossing a line at the door, in and out | Which of the 14 seats have someone in them |
| Model | YOLOv8n, detects a person | One that detects **heads** (to be found or trained) |
| When | Every crossing | About a minute of video at each check |

**Passengers blocking each other** is the main problem. On our own test
photos, a single picture of 8–11 people was counted exactly right only 11 %
of the time at 640 px, and never at 320 px, the size the phone uses. Those
are street photos, not vans, and only 28 of them had that many people.

How we would handle it:

1. Mount the camera high at the front, facing back, so heads show above the
   seats.
2. Count heads, which stay visible when bodies are hidden.
3. Watch each seat for about a minute. Someone hidden for a moment is still
   counted.
4. Use a sharper picture. A count every few seconds does not need speed.
5. Say "at least 11", never a guess. Blocking hides people, so seeing
   **more** people than paid means someone is missing from the list. Seeing
   fewer proves nothing.

**What we would lose:** the exact time and place of each boarding, and some
swaps, when one passenger gets off and another takes the seat.

**Still to decide:**
- Replace the door count, or keep both. One camera cannot be aimed well at
  both, so keeping both means the Tapo and the phone's own camera.
- Whether A2Z allows a camera facing the passengers. This is not in
  `QUESTIONS_FOR_COOPERATIVE.md` yet.

**First step:** a test, not code. In a parked van, film 2, 5, 8, 11 and 14
seated people from the front, write down the true number each time, and run
the clips through `ai_service/eval/`.

**Careful with the paper.** It argues the opposite today: "SabayGo uses
detection to record events instead of taking a single headcount … a
headcount at one moment cannot show how the count changed" (section
2.3.2.1). Leave that paragraph, and the door line and ByteTrack text, as
they are until the van test decides.

## 6. Documents to update

Line numbers are from 17 Dec and will move as you edit.

### Already updated
`CLAUDE.md` · `docs/PROGRESS_LOG.md` (the last entry) ·
`docs/MANUSCRIPT_CORRECTIONS.md` (new section 27) ·
`docs/QUESTIONS_FOR_COOPERATIVE.md` (new questions 16 and 17).

### To do, most important first

| # | Document | What to change |
|---|---|---|
| 1 | **The paper (`.docx`)** | Paste the wording in `MANUSCRIPT_CORRECTIONS.md` **section 27**. Skip section 25 items 1 and 2: they are replaced. Search the paper for "fare matrix", "roadside" and "not priced"; the sample trip says two roadside passengers "are not priced" |
| 2 | `ACM_Data_Dictionary_rev721.md` | It stops at migration 037. Line 187: fares are no longer only "pairwise". Trips: add `camera_only`. Remittances: add `fee_basis` and `missing_share`, and rename `walk_up_income` to `walk_in_income`. New table `missing_shares`. Notification types: add `road_pickup` and `must_leave`. Remove what migration 044 dropped: Table 26 (`Yolov8AuditLogs`) and `fcm_token` in Users. The columns are in `db/migrations/045` to `049` and section 27 item 7 |
| 3 | `SYSTEM_SUMMARY_FOR_PAPER.md` | The "Update, 1 Dec" box (lines 7–14) says full van and free seats: rewrite it. Section 4 and the claims table: **40** tables, not 39. Section 6, last point: roadside pickups are now alerted and shown as missing. Section 9's formula, rate × (B + W), is right again; add the billed missing share. Section 14: add the five new features |
| 4 | `SabayGo-System-Information.md` | Lines 94–97 and 169: the Cashier also collects and marks Arrived on camera-only trips. Line 151: early start and the 2 h 30 limit. Line 166: the missing 15 %. Line 173: fare lines cannot be disputed |
| 5 | `DEFENSE_REVIEWER.md` | Its first two warnings are out of date. Add the waiting limit and camera-only trips. Section 9.3 step 2: migrations 045 to **049**. Check its line links: the code moved |
| 6 | `ALPHA_TEST_GUIDE.md`, `ALPHA_TEST_SCRIPT.md` | Guide line 218: Start can open earlier when full, and a Dispatcher or the camera only is needed. Add test steps for the missing 15 %, "Must leave now" and a camera-only trip. Script line 178: one price per route, not per pair |
| 7 | `DAY1_TEST_GUIDE.md` | Step 3 (line 117): one price per route. The figures in 1.5 are the real 3 Nov run: keep them, and add a note that they used fares by drop-off |
| 8 | `MANUAL_INPUT_SHEET.md` | Section 3: one price per route. Section on settings: add the longest wait, 150 minutes |
| 9 | `UX_TASKS.md` and `UX_AUDIT.md` (**Carl**, not Liam) | See "For Carl" below |
| 10 | `ALPHA_TEST_CASE_TRIP_TICKET.md` | Add a note at the top: it uses fares by drop-off, so set `fare_rule` to `by_drop_off` before running it by hand |
| 11 | `DEMO_SCRIPT.md` | Needs a full pass. It still says "Conductor" and "paid through the app", which are older than cash only |

### For Carl: the UX tasks and audit
The audit in `UX_AUDIT.md` measured the apps on 12 December, before these
rules. Since then:

- **Finding U-02 is fixed:** picking a van no longer clears the Dispatcher.
  Every other finding is as it was.
- **Task P8 changed** (`UX_TASKS.md` line 34): the passenger map shows where
  the vans are, no longer their free seats.
- **Setting fares changed:** one price field per route, not one per pair.
- **New tasks to add:** the Cashier takes the cash on a camera-only trip
  (mark Paid, add a walk-in, answer for an unlisted boarding, mark arrived);
  the Terminal Manager bills or clears the missing 15 %; the office picks
  "Camera only".

The measuring tool, `ux_eval/`, is not in the repository yet, so the links
to it in both files do not open. Ask the owner for it before re-measuring.
`docs/USABILITY_TEST_PROTOCOL.md`, which `UX_TASKS.md` points to for testing
with people, has not been written.

### Leave as they are
The other `HANDOFF_*` files, `GAP_REPORT.md`, `UPDATE_2026-11-25.md`, the
older entries of `PROGRESS_LOG.md` and the test reports. They are the
history of what was true on their date.

### Words to use
Say **Dispatcher** (never Conductor), **seat**, **Walk-in**, **Total fees /
Total paid / Balance**, **missing 15 %**, **camera only**. "Operator" is the
van owner who drives, never the office.

## 7. Waiting on other people

| Who | What |
|---|---|
| The owner | Merge #37; run `./db/apply.sh`; type the route prices; install the new camera app on the Realme; the van test |
| A2Z, question 16 | Is one price per route LTFRB-approved? Their list says ₱340 to Kidapawan. Is Cotabato now ₱650? Their ticket says ₱363. **Until they answer, do not write "LTFRB-approved fare" beside the one price** |
| A2Z, question 17 | Do seniors still get 20 % off? The system has no discounts |
| A2Z, not asked yet | Is a camera facing the passengers allowed? |

## 8. Starter prompts

### For Liam: the documents

```text
Read docs/HANDOFF_RULES_2026-12-17.md first. It lists the rules that changed
on 17 December 2026 and the documents that still describe the old ones.

Your task is documents only: do not change any code, migration or test.
Work through the "To do" table in section 6, in its order, one document at a
time, and start with number 2 (the paper itself is edited by hand in Word).

For each document:
1. Check the rule in the code or in CLAUDE.md before you write it.
2. Patch the lines that are wrong. Do not rewrite the whole file.
3. Show me the changes and wait for my OK before the next document.

Do not describe the seat-counting camera in section 5 as built: it is only
planned. Do not write "LTFRB-approved" beside the one price per route.
When a document is done, mark its row in section 6. When all are done, add
one entry at the end of docs/PROGRESS_LOG.md.
```

### For the session that changes the camera, after the van test

```text
Read docs/HANDOFF_RULES_2026-12-17.md section 5, then
edge_app/README.md and ai_service/eval/README.md.

We want to count seated passengers (heads, seat by seat, over about a
minute) instead of people crossing the door line. I have clips filmed from
the front of a parked van with 2, 5, 8, 11 and 14 people, and the true count
of each: <folder>.

First measure, do not build. Run the clips through ai_service/eval with the
current model and with a head-detection model, and tell me how many people
blocking hides at each number of passengers. Check the licence of any model
before using it. Then recommend: replace the door count, or keep both.

If we go ahead, plan it first. The door events are used by the Depart check,
the missing 15 %, the capacity alert, the automatic start and the automatic
arrival, so the plan must say what each one reads instead.
```
