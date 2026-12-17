# Manuscript corrections

Every place the manuscript claims something the code does not do, with
replacement wording ready to paste.

`docs/ACM_GoEstilFernandez _ GROUP 4.docx.md` is a **pandoc export**, not
the manuscript. Editing it changes nothing. Make these edits in the `.docx`
itself; the line numbers below are the export's, for locating the sentence.

Sections 1-8 verified against the tree at `d5d22e9`, 28 September 2026.
Sections 9-10 added 8 October 2026, when the evaluation harness
(`ai_service/eval/`) was built and surfaced them.
Section 11 added 13 October 2026, for the revision 468 data dictionary
(migrations 018 and 019).
Section 12 added 16 October 2026: where the code settled an [OPEN] point
of revision 603. Sections 3, 7 and 9 were marked superseded the same day:
they describe the rev 468 server-side camera check, which is retired.
Sections 15-21 added 25 November 2026: the Tapo door camera, the model at
the phone's input size and timed on the phone, "Not counted", who sees a
van's position (C5), NAHGM measured, where the system runs, and the app
screenshots after the 20 Nov redesign.
Sections 22-24 added 30 November 2026: the detector named exactly
(YOLOv8n, pretrained on COCO, persons only), the terminal fees after an
override and on a voided trip, and a camera phone checked out for a trip.
Section 25 added 1 December 2026: the 15 % on a full van, the camera as
the check on road pickups, and who sees the vans. Section 26 the same day:
what the schema no longer has (migration 044).
Section 27 added 17 December 2026, after A2Z's interview: one price per
route, the 15 % on the passengers aboard, the missing 15 %, the 2 h 30
waiting limit and trips with the camera and no Dispatcher. **It replaces
section 25's items 1 and 2, and the seats-left wording of its item 3.**

---

## 1. Google Maps SDK → OpenStreetMap  (§2.3.5, export line 530)

**Now:** "The mobile client integrates the Google Maps SDK for node-based
route visualization and live NAHGM tracking display…"

**Replace with:** "The mobile client renders node-based route
visualization and live NAHGM tracking using OpenStreetMap tiles through
the `flutter_map` package…"

**Why:** no Google Maps dependency exists in either client. Both use
`flutter_map: ^8.3.2` with `latlong2`. Chosen deliberately: no API key, no
billing account and no per-load quota between the panel and a working
demo, and one widget runs on both Android and Flutter Web. The tile vendor
is incidental to NAHGM, which is where the contribution is. ODbL
attribution is on both maps as a licence condition.

## 2. Same, in the technology table  (export line 136)

**Now:** "| Google Maps SDK/API | Used for geolocation services, map
visualization of terminal nodes and route stop sequences, and supporting
coordinate capture during geofenced check-in."

**Replace with:** "| OpenStreetMap / `flutter_map` | Map visualization of
terminal nodes and route stop sequences. | `geolocator` | Device
coordinate capture for geofenced check-in and SOS location."

**Why:** two separate tools. Geolocation is `geolocator`; map *rendering*
is OpenStreetMap. The old row credits one vendor for both.

## 3. "Door closures" → the event the system actually observes  (§2.3.5, line 530)

> **Superseded 16 Oct (rev 603): do not paste.** The `door_close` and
> `gps_node` captures below were removed with the rev 468 audit. Under
> rev 603 the in-van phone counts people crossing a door line in its own
> camera view (door events). There is still no door sensor; if the paper
> says "door", it should mean that line in the camera's view.

**Now:** "an in-van IoT camera captures cabin snapshots triggered by door
closures or specific GPS nodes to initiate physical audits."

**Replace with:** "an in-van camera captures cabin snapshots triggered by
the conductor closing boarding, or by the vehicle crossing out of a
registered terminal geofence, to initiate physical audits."

**Why:** **there is no physical door sensor.** The van kit is a camera and
a GPS unit — no reed switch, no door hardware. The `door_close` trigger is
implemented as `DepartTripUseCase` closing boarding, which is the closest
event the system genuinely observes. The `gps_node` trigger needs no proxy
— it is the real thing. Both fire on *leaving* a node, never arriving,
because an undocumented passenger boards at a terminal and leg *k* is the
stretch they are now riding.

## 4. Firebase Authentication → JWT  (§2.3.5, line 530)

**Now:** "…and uses Firebase Authentication for secure access."

**Replace with:** "…and authenticates through server-issued JSON Web
Tokens, stored on the device in `flutter_secure_storage`."

**Why:** no Firebase dependency exists. Auth is HS256 JWT issued by
`app/core/security.py`.

## 5. FCM push → in-app notifications  (§2.3.5, line 534)

**Now:** "…Firebase for background push notifications (FCM) and real-time
two-way message delivery…"

**Replace with:** "…an in-app notification store that the apps poll…"
*(Updated 1 Dec 2026: the clause "with the schema prepared for later
Firebase Cloud Messaging delivery" is dropped. Migration 044 removed the
unused push columns; push is not part of the study. See §26.)*

**Why:** notifications and messages are rows in MySQL that clients poll
(30 s in the conductor bell and the console sidebar, 10 s on the SOS
console). There is no push delivery, and since 044 no push columns either.
Claiming background push claims a delivery path that does not run. Two-way messaging itself *is*
built (migration 014) — it is the *push transport* that is not.

## 6. Twilio as the mechanism → an SMS gateway  (§2.3.5 line 534, Scope line 76)

**Now (§2.3.5):** "…and the Twilio API to dispatch SMS alerts during SOS
emergencies."
**Now (Scope):** "…emergency alerts continue to be handled separately
through the Twilio API integration described in Section 2.3.5."

**Replace "the Twilio API" in both with:** "an SMS gateway (Twilio, or a
cooperative-operated Android SMS gateway)"

**Why:** Twilio is implemented and works, but it is **not the default**.
It costs roughly US$0.04–0.10 per segment to a Philippine number, and a
trial account texts only numbers verified in its console. The default is
`android_gateway` — a handset on the cooperative's own SIM, free at the
margin. `SMS_PROVIDER` selects between `disabled`, `android_gateway` and
`twilio`. Naming one vendor as *the mechanism* overstates a paid
dependency the system does not require.

---

## 7. New paragraph for Scope and Limitation

> **Superseded 16 Oct (rev 603): do not paste.** It describes the
> retired automatic capture through the server's camera. The in-van phone
> runs the model itself; a trip with no phone reporting is marked
> Unaudited (`no_phone`, `silent_at_start`, `lens_blocked`,
> `lost_en_route`) rather than counted.

Paste at the end of the second Limitation paragraph, after the sentence
ending "…rather than dedicated vehicle-mounted hardware."

> Automatic capture requires a camera attached to the inference host.
> The `door_close` and `gps_node` triggers request a frame from the
> YOLOv8 service directly, so during the prototype demonstration the
> laptop webcam serves as that camera and automatic reconciliation runs
> end to end. The phone-as-camera stand-in, used while dedicated
> vehicle-mounted hardware is unavailable, cannot serve automatic
> captures: a handset cannot accept an inbound request, so it polls for a
> pending one instead, which makes that path conductor-initiated by
> construction. Automatic per-leg reconciliation in a deployed vehicle
> therefore begins when the in-van camera unit is installed. Consistent
> with the system's rule that an unreachable device is an error state and
> never a fabricated success, a capture that cannot be completed writes no
> audit record at all rather than substituting a placeholder count.
> Finally, the automatic trigger, the seat-hold sweeper and the
> phone-capture slot hold their coordination state in process. The
> per-leg uniqueness check reads the audit table and so survives
> additional backend workers, but the in-flight guard does not; the
> prototype is therefore deployed as a single backend process.

**Why:** without this, §2.3.5's automatic capture reads as a field
capability. It is real and tested — but on a server-attached camera, which
in a van means hardware not yet in hand.

---

## 8. Role naming — flagged, not drafted

The manuscript calls the office role **Operator** throughout (Scope,
Table 2, §2.2.1, the ERD). The system renamed this to `coop_admin` in
migration 010, deliberately: under LTFRB usage an *operator* is the
franchise holder — the CPC holder, usually the van owner — which is a
different party from cooperative office staff. Leaving it as "Operator"
invites a panel question the code answers better than the paper does.

Not drafted here because it is pervasive and touches the ERD and every
role table, so it is a decision for the group rather than a find-and-replace:
either rename to "cooperative administrator" everywhere, or add one
sentence at first use defining "Operator" as office staff and
distinguishing it from the franchise holder.

---

## 9. Two different alert rules  (§2.3.2.1 export line 228, §2.3.4 line 154)

> **Settled by rev 603 (16 Oct).** Neither formula is the rule any more.
> Before departure the camera's count aboard is checked against the
> passenger list: fewer is a no-show, more stops Depart until each extra
> boarding is listed or given a reason. After departure the count only
> holds the van to 14 (brief 2.4, 6.1). The evaluation's both-direction
> figures stay valid as a description of the detector.

Not a claim the code fails to meet — a place where **the manuscript
contradicts itself**, found while building the evaluation harness.

**§2.3.2.1 states the reconciliation formula as:**

> Δ = C_visual − C_booked
> Δ = 0 → Reconciled
> Δ ≠ 0 → Discrepancy Detected (Audit Required)

**§2.3.4's functional requirement states:**

> "…instantly trigger a revenue leakage alert for the operator if the
> physical count **exceeds** the manifested count."

These are not the same rule. `Δ ≠ 0` fires in both directions; "exceeds"
is `Δ > 0` only. The difference is operationally large and the evaluation
measures both separately, because:

- `Δ ≠ 0` also fires when there are *fewer* bodies than tickets, which is
  not leakage at all — it is a no-show the system already released, or a
  passenger the detector failed to see. It therefore carries a much higher
  false-alarm rate against an honest crew.
- `Δ > 0` is blind to undercounting, which is the direction that hides a
  passenger.

**What the code does:** `yolov8_audit_logs.variance` is a signed
`SMALLINT`, stored signed on purpose, and the console's audit queue shows
any non-zero variance for a human to close. So the implementation follows
§2.3.2.1 — flag both directions, let the office decide — and §2.3.4's
"exceeds" is the sentence that needs fixing.

**Replace §2.3.4's wording with:** "…instantly flag the trip for operator
review if the physical count differs from the manifested count, recording
the signed variance so that an excess of physical passengers (the revenue
leakage case) is distinguishable from a shortfall."

**Why it matters for the defence:** Table 3 of
`docs/benchmarks/ai_count_<date>.txt` reports the false-alarm and detection
rates under *both* rules. If the paper states one rule and the Results
table reports the other, that is the first question the panel asks.

## 10. New Limitation sentence — how the model was evaluated

Paste after the sentence ending "…rather than dedicated vehicle-mounted
hardware."

> The headcount model's performance was characterised on held-out public
> person-detection data filtered to van-like occupancy and framing, and on
> the same frames under controlled degradation of resolution, illumination
> and motion standing in for cabin conditions, rather than on footage from
> a vehicle-mounted camera, which was unavailable during development. The
> reported counting error, and the false-alarm and detection rates that
> follow from it, therefore characterise the detector and the
> reconciliation rule at the system's configured operating threshold;
> accuracy inside an occupied cabin, under real seat geometry, inter-row
> occlusion and daylight glare, remains to be established once the in-van
> camera unit is installed.

**Why:** the model is pretrained and unmodified, so there is nothing to
report as training performance, and saying so plainly is stronger than
implying a training contribution that was never made. What *is* reported
is the counting error and what it implies for the reconciliation claim —
which is the actual contribution. The harness and its reasoning are in
`ai_service/eval/README.md`.

**If a staged set is shot** (a parked van at known occupancy — see that
README), delete the clause beginning "rather than on footage from" and
report the staged figures from Table 1b instead. That is a half-day of
work and it is the single cheapest upgrade available to this chapter.

## 11. Data dictionary (rev 468) — where the schema stores it differently  (Tables 25-39, brief 7.3)

The schema keeps its own names (decided 13 Oct); this is the mapping to
cite or to adopt in the data dictionary. The full lists are in the
headers of `db/migrations/018_revenue_audit_tables.sql` and
`019_trip_start_audit_columns.sql`. Three entries change what a column
*is*, not just its name, and need a sentence in the paper:

**Fare_Matrix (Table 27).** The paper keys fares by terminal pair:
UNIQUE (OriginTerminalID, DestTerminalID, EffectiveFrom). The schema keys
them per route by stop position: UNIQUE (route_id, from_stop_sequence,
to_stop_sequence, effective_from). Every fare charged is one terminal to
another along a route, so both give the same price; the schema form lets
two routes price the same terminal pair differently if LTFRB approves
them separately. Suggested sentence: "Fares are stored per route, from
one stop of the route to a later stop, with the date each fare takes
effect; a stop is a terminal's position on that route."

**Bookings Origin/DestTerminalID, PaymentStatus, PaymentReference
(7.3).** Not stored on the booking. The terminals are found from the
booking's boarding and alighting stop positions on the trip's route,
and the payment state and gateway reference are in `payments`
(`status`, `provider_ref_id`), one row per payment attempt. Storing them
again on the booking would let the two copies disagree. Suggested
sentence: "A booking records its boarding and alighting stop positions;
the terminals follow from the route, and payment state is recorded per
payment in Payments."

**IsSpecial (TripSchedules).** A van rental is a trip with
`is_special_trip` set and **no route** (`route_id` NULL). `is_special_trip`
alone also marks the office's extra departures on a fixed route, which
the paper does not describe. Either describe them, or say that a special
trip in the paper's sense is one with no route.

Name-only mappings (no wording change needed beyond the table names):
ScheduleID → `trip_id`; TerminalStaff and Dispatchers → `users` +
`staff_profiles`; LogBookEntries → walk-in rows of `bookings`
(`logged_by`, `alighting_stop_sequence`, `fare_amount`);
Nahgm_tracking_logs → `trip_location_pings`; Passenger_Events'
MatchedBookingID and MatchedLogEntryID → one `matched_booking_id`;
Route_Stretches' From/ToTerminalID → the terminals at stops *k* and *k*+1;
Notifications RecipientType/RecipientID → `audience`/`user_id`;
Status 'En Route' → `departed`.

---

## 12. Revision 603: open points the code has settled  (brief rev 603)

Revision 603 marks these [OPEN]. Each was decided while building (the
owner delegated the choices on 15 Oct); the paper should state the
decision rather than leave the point open.

**Hash-chain genesis (brief 6.2, `EventHash`).** Built: the first event's
"previous hash" is SHA-256 of `"sabaygo:" + ScheduleID`. Events are
chained in the order they reach the server (a late upload appends), and
the phone declares each still's `SnapshotHash` on the event, so a still
deleted under retention leaves the chain intact. Suggested sentence:
"For the first event of a trip, the previous hash is the SHA-256 of a
fixed prefix and the trip's identifier." The stronger design in the
brief, signing each event on the phone with a hardware-backed key, is not
built; the server computes the hash.

**Where the Dispatcher records a dispute (brief, Disputes).** In the
mobile app, on their own trip's driving flags. The Cashier and the
Terminal Manager record one in the web console; only the Terminal
Manager decides. *(Updated 1 Dec 2026: fare lines are no longer disputed;
see §25.)*

**Emergencies (brief, module 18).** Kept as built: SOS from any role,
recorded before any text message is attempted.

**Dispatcher sign-in (brief, Authentication).** Email and password, the
same JWT sign-in as every other role (see §4 for Firebase).

**A van that leaves with boardings counted and no trip waiting.** No
trip is created for it. The phone's events stay held, the Terminal
Manager gets one "Trip not started · van left" alert, and the events
join the trip the van is next assigned to. Suggested sentence: "Door
events recorded while a van has no assigned trip are kept and attached
to its next assigned trip; the Terminal Manager is alerted."

**Settings with no value in the paper.** Shipped unset, and unset turns
the feature off rather than guessing: `DepartZoneRadiusM` and
`DepartReadings` (no GPS departure until a site survey sets them),
`HomePickupMaxRouteM` (no home pickup offered), and the special-trip
speed limit (no rental flagged). `RetentionDays` ships at the brief's
assumed 30.

**The model's input size (adds to §10).** The evaluation harness counts
at Ultralytics' default 640 px input; the phone runs the same weights and
thresholds at 320 or 416 px, chosen by the on-device benchmark
(`docs/benchmarks/`). Until a re-run at the phone's size exists, say that
the reported counting error is at 640 px.

## 13. The owner's decisions of 12 Nov: walk-in, and who rode

**"Walk-up" becomes "Walk-in" (rev 721 income groups, the data
dictionary, every table and figure that names the group).** The owner
chose the word the cooperative uses: a passenger the Dispatcher lists at
the van is a *walk-in*, before departure and after. The letter stays W.
Replace "Walk-up (W)" with "Walk-in (W)" throughout, and in the data
dictionary `walk_up_income` with `walk_in_income` and the income group
value `walk_up` with `walk_in` (migration 039). Suggested sentence where
the groups are introduced: "Fares are grouped as Booked (B), reserved in
the app and marked paid by the Dispatcher, and Walk-in (W), listed by the
Dispatcher as the passenger pays at the van."

**Who rode, now that no ticket is scanned (rev 721 removed the QR scan;
the paper's T8 still reads as if one existed).** A paid seat is recorded
as boarded when the van departs; only an unpaid reservation left at
departure is a no-show. The camera's count against the list is what
reveals a paid passenger who did not come ("fewer aboard than listed").
Suggested replacement for T8: "At departure, every paid seat on the
passenger list is recorded as boarded and every unpaid one as a no-show.
The door camera's count against the list shows the Terminal Manager where
the two differ." The passenger's app keeps the trip as current, with live
tracking and the emergency button, until the Dispatcher marks it arrived.

## 14. The owner's decisions of 12 Nov (second set): seat, paying is the check-in, terms

**One word: seat.** Every screen, message and notice says *seat* for a
passenger's place in the van (the app had mixed "seat" and "space"). No
seat numbers are assigned or shown: `seat_number` stays an internal slot
counter. Where the paper says "space" for a passenger's place, use
"seat"; keep the sentence that UV Express assigns no seat numbers.

**Objective 1.3.2.1, reworded** (it reads: "Provide a location-based
check-in process, backed by a database locking mechanism, that prevents
double-booking, confirms a passenger's presence at the boarding
terminal …"). Paying happens only at the terminal, so paying *is* the
check-in; the passenger's button now says what it does. Suggested
replacement: "Provide a reservation process, backed by a database
reservation lock, that prevents overbooking (the same seat reserved
twice), and an 'I'm here to pay' notice by which a passenger tells the
Dispatcher, from the boarding terminal, that they are waiting to pay;
the Dispatcher's Paid mark confirms both the payment and the passenger's
presence."

**Process section ("the system executes MySQL pessimistic locking
(SELECT … FOR UPDATE) to manage concurrency; this securely prevents
double-booking …").** Replace "double-booking" with "overbooking", and
name the mechanism once in plain words: "a reservation lock: while one
reservation is being saved, no other can take that seat (MySQL
pessimistic locking, SELECT … FOR UPDATE)". Avoid "seat lock".

**"Hitbox" → "bounding box"** wherever the paper or the slides describe
what YOLOv8 draws around a detected person (bounding box is the standard
term in object detection; "bounded box" is not used in the field).

---

## 15. The door camera: a Tapo C110 on the phone's hotspot  (brief rev 721 §5.1 and comparison table "Edge node"; Table 3, export line 124)

The paper (rev 721) says the in-van phone "uses its own camera and GNSS
receiver" and that the phones "supply the camera, GPS, processor, and
mobile data". Since 24 Nov the camera may be a separate **TP-Link Tapo
C110** fixed above the door on wired power, joined to the phone's Wi-Fi
hotspot. The phone still runs the model (YOLOv8n with ByteTrack), still
supplies GPS, processing and mobile data, and still sends only door events
with blurred stills. Its own rear camera stays as the fallback
(`edge_app/README.md`). The phone model, a bracketed placeholder in the
brief, is now known (`docs/benchmarks/edge_sweep_2026-10-18.md`; the
phone reports 7.5 GiB of its 8 GB).

**Suggested replacement, edge node description:**

> Each van carries a dedicated realme 8 5G phone (RMX3241, Android 13,
> MediaTek Dimensity 700, 8 GB RAM) on vehicle power and a TP-Link Tapo
> C110 camera fixed above the door. The camera joins the phone's Wi-Fi
> hotspot and streams 1280 × 720 video to the phone alone; the phone runs
> YOLOv8n with ByteTrack on that stream, reads GPS, and sends the server
> only door events, each with a blurred still. No video leaves the van.
> Where no separate camera is fitted, the phone uses its own rear camera.

**Design rationale, one paragraph wherever the paper justifies edge
inference:**

> Inference stays on the phone because a camera behind a phone's hotspot
> cannot be reached by a server across the mobile carrier's network
> address translation, and streaming video off the van would cost mobile
> data, lose frames on a weak signal, and carry passengers' faces off the
> vehicle. A USB camera was rejected because the phone generally cannot
> charge while it powers one.

**Table 3 (hardware).** If the "Edge AI Inference Node" row still reads
"Orange Pi 5 or Raspberry Pi 4 … 720p USB webcam" (export line 124),
replace it with two rows:

| Component | Specification | Use |
|---|---|---|
| In-van phone | realme 8 5G (RMX3241), Android 13, MediaTek Dimensity 700, 8 GB RAM, 5G mobile data | Runs YOLOv8n on the door camera's stream, reads GPS, sends door events and blurred stills |
| Door camera | TP-Link Tapo C110, 1280 × 720, wired power | Fixed above the door; streams to the phone over its hotspot |

**A missing camera is still never a zero.** A stream silent for 15 s is
closed and retried; while it is down no frame reaches the model, the phone
reports its camera as not working, and the trip is marked Unaudited, as
with the phone's own camera. The paper's "never fabricates a count"
sentence covers it unchanged.

**Accuracy: claim nothing yet.** Two desk tests on 25 Nov counted 5 of 6
and 7 of 10 crossings. Every miss was an entry, and the phone's trace shows
the camera was too close (a person filled 97 % of the picture's height).
They show the path works: camera to phone to server, each count filed on
the right trip in 1–5 s with its blurred still. They are not an accuracy
result. Do not quote them, or the about 8 frames per second analysed
during the test, as performance. The test above a van door and the
parked-car heat test (the camera is rated 0–40 °C) come first
(`docs/UPDATE_2026-11-25.md`). For Scope and Limitation:

> At the time of writing the door camera has been tested on a desk only;
> its counting accuracy when mounted above a van door, and its behaviour in
> a parked van's heat (it is rated for 0–40 °C), are not yet measured.

---

## 16. The model at the phone's input size, and timed on the phone  (`docs/PAPER_METRICS_SECTION.md` §2.3.2.2; section 10 above)

The evaluation section reports counting accuracy at 640 px only, and its
latency paragraph says the Orange Pi 5 "was not available for
measurement". Both are out of date: the phone runs the model at 320 or
416 px, the same 1,643 images were re-run at those sizes on 16 Nov
(`docs/benchmarks/ai_count_2026-11-16_*`), and the phone itself was
benchmarked on 18 Oct. `docs/PAPER_METRICS_SECTION.md` now has both
changes; if the section is already in the `.docx`, make them there. The
limitation in section 10 can now name all three sizes.

**New table, placed after Table E (threshold 0.45, the clean images):**

**Table F. Counting accuracy at the phone's input sizes (threshold 0.45)**

| Input size | MAE | Exact count (%) | False alarm, Δ > 0 (%) | Detects 1 concealed (%) |
|---|---|---|---|---|
| 640 px (Tables B–E) | 0.34 | 74.7 | 2.7 | 77.5 |
| 416 px | 0.38 | 74.3 | 2.2 | 76.5 |
| 320 px | 0.45 | 70.2 | 2.3 | 72.4 |

> The phone runs the model at a smaller input than the 640 pixels
> evaluated above, so the evaluation was repeated at 416 and 320 pixels on
> the same images. At 416 pixels little changed: the mean absolute error
> rose from 0.34 to 0.38 and detection of a single concealed boarding fell
> by one point, while false alarms stayed near 2 percent. At 320 pixels the
> error rose to 0.45 and detection fell to 72.4 percent. The 640-pixel
> results reproduced the earlier run exactly.

**Inference latency, the last sentence.** Replace "These figures were
obtained on a general-purpose workstation and do not characterise the
Orange Pi 5 edge device specified in Section 2.3.4, which was not
available for measurement." with:

> These figures were obtained on a general-purpose workstation. On the
> in-van phone (realme 8 5G, MediaTek Dimensity 700), YOLOv8n on the CPU
> with half-precision weights needed a mean of 26.2 ms per frame at 320
> pixels (95th percentile 29.2 ms) and 45.4 ms at 416 pixels (49.5 ms),
> faster than the phone's GPU at both sizes, with no thermal throttling
> over a 9.5-minute bench run. These are bench measurements; the frame
> rate sustained over a full trip on vehicle power has not yet been
> measured, and no operating frame rate is claimed.

---

## 17. The before-departure count says "Not counted", never 0  (brief rev 721 comparison table "Detection"; §4.2)

Built 16 and 20 Nov. The paper already says the system never fabricates a
count and marks a trip with no reporting phone Unaudited. The Dispatcher's
before-departure screen now follows the same rule. Add, where the paper
describes the Dispatcher checking aboard against listed before Depart:

> Until the door camera has reported, the Dispatcher's screen shows the
> count as "Not counted" rather than as a number. A count of zero is shown
> only from a camera that is reporting while the van is still at the
> terminal; a camera attached after departure cannot supply a
> before-departure count, and the trip stays Unaudited.

---

## 18. Who can see where a van is (the group's decision C5)  (brief rev 721 comparison table "NAHGM"; Data Privacy)

Rev 721 puts the passenger's live position and ETA out of scope, but the
app still shows a passenger the van on their own trip, and since 16 Nov
the server limits who sees any van's position (decided 12 Nov;
`docs/SabayGo-System-Information.md`, D8). Either keep the passenger map
out of scope (the paper stays accurate, and the map is an extra the study
does not evaluate) or describe it with section 19's limitation. Either
way the privacy rule belongs in the Data Privacy part, because the office's
map uses the same data:

> Because the operator always drives the van, a van's position is personal
> data about the operator under the Data Privacy Act of 2012 (RA 10173).
> Positions are therefore shown only to signed-in users with a purpose: a
> passenger sees the van only for a trip on which they hold a seat, and
> only while it is boarding or on the road, while the cooperative's staff
> see the vans they manage. A trip's GPS trail is not shown to passengers
> after the trip ends.

---

## 19. NAHGM, measured  (brief rev 721 "NAHGM"; the evaluation chapter)

The NAHGM benchmark (`docs/benchmarks/nahgm_2026-11-16_1527.txt`, 16 Nov,
the real Ecoland–Cotabato road from OpenStreetMap) gives results the paper
can use:

- **Cost.** Matching a GPS fix to its nearest stop took 2.0 µs; the
  estimates to the stops ahead, 8.3 µs per call (in process).
- **Load.** One backend worker accepted 50 vans each sending one fix per
  second, without error, at a 95th percentile of 0.48 s per fix (100 vans:
  1.9 s, past one worker). Client, server and database ran on one laptop.
- **Matching.** With GPS error up to 30 m and up to 30 % of fixes lost, the
  nearest stop was always the next or the last stop (0 % elsewhere): what
  the "general location" of a capacity alert or driving flag needs.
- **Limitation, only if the paper mentions arrival times.** NAHGM sums
  straight-line hops between stops, and the road is 1.26 times longer
  (228 km against 181 km), so with an accurate speed its estimates run
  early by about a quarter of the remaining time. The next stop also drops
  out of the estimates once the van is past half the straight-line distance
  to it, 28–64 min before arrival. `docs/KNOWN_ISSUES.md` keeps it open.

Suggested sentence for the evaluation:

> On a single laptop, the location service accepted one GPS fix per second
> from each of 50 simulated vans without error, with a 95th-percentile
> processing time of 0.48 s per fix; matching a fix to its nearest stop
> took about 2 microseconds.

---

## 20. Where the system runs: a laptop now, a cloud server designed  (Tables 3 and 4; Scope and Limitation; Data Privacy)

For the tests, one laptop on the venue's network runs MySQL, the backend
and the console. The console works on any network as built, test phones
type the laptop's address on the sign-in screen (or reach it over their
USB cable, `usb_phones.sh`), and the camera phone reports over Wi-Fi. A
deployment design exists (`docs/DEPLOYMENT.md`): one cloud server at a
fixed HTTPS address, release apps built once with it, the camera phone on
mobile data. It is **not built**, and waits on five decisions: hosting,
domain, SOS texts, where the data is stored, and how the app reaches
phones. Until then the paper should not describe a deployed server. For
Scope and Limitation:

> The prototype was tested with its server on a laptop on the terminal's
> local network. A cloud deployment at a fixed web address has been
> designed but was not carried out within the study.

Once it is built: add the server row to Tables 3 and 4 (the cloud server,
its region, Caddy, Docker), and state in the Data Privacy part that
passenger accounts, trips, GPS readings and door stills are kept on a
hosted server outside the cooperative, with A2Z's agreement, and that
door stills are deleted when their retention period ends.

---

## 21. App screenshots predate the 20 Nov redesign  (Figures 10–21, export lines 562–627)

The passenger and Dispatcher screens were redesigned on 20 Nov
(`mobile/DESIGN.md`). Retake every app figure from the current build,
signed in with the test accounts and using the made-up van TST-1023, so
that no real plate or name appears. If these figures are still in the
revised paper:

- **Figure 10 (Automated Fare Collection Gateway)** and **Figure 11
  (Electronic Ticket & QR Code)** show what rev 721 removed: payment is in
  cash and there is no QR ticket. Replace them with the reservation screen
  and its booking code, and the Dispatcher's passenger list with Mark Paid.
- **Figure 12 (Active Trips and History View)** becomes My trips;
  **Figure 14 (Passenger Profile Management)** becomes Profile, which now
  lists the passenger's rented vans.
- **Console figures (13, 15–21):** retake those whose screen changed, with
  captions in rev 721's words (operator, Dispatcher, Trip Schedules, Total
  fees, Balance). **Figure 19 (Driver Onboarding Form):** the driver is the
  operator, who has no login, so the caption becomes operator registration.

---

## 22. The detector, named exactly: YOLOv8n, pretrained on COCO, persons only  (§2.3.2.1, export line 218; Table 4 "Python" row, line 133; Scope and Limitation, line 76)

The paper says the system uses "a YOLOv8 object detection model" that is
"pretrained", but never says which of the five YOLOv8 sizes, trained on
what, at what input size, which classes are counted or at what
thresholds. A reader cannot reproduce the count from that. The system
(`ai_service/inference.py`, `edge_app/.../vision/Detector.kt`) uses:

- **YOLOv8n**, the smallest ("nano") model, about 3.2 million parameters;
- **Ultralytics' weights pretrained on COCO** (80 everyday object classes),
  unchanged: no training or fine-tuning, and none of the study's images;
- **the person class only**: a box is a passenger when its person score is
  at least **0.45**; overlapping boxes are merged by non-maximum
  suppression at an **IoU of 0.50**;
- on the in-van phone, the model converted to LiteRT (TensorFlow Lite) at
  **320 × 320 px** input (416 available), on the CPU in half precision.
  The evaluation uses the same weights and thresholds (Table F, section
  16, gives 640, 416 and 320 px).

**Add after "…which simplifies the model and speeds up the counting step
\[20\]." (line 218):**

> SabayGo uses YOLOv8n, the smallest ("nano") of the five YOLOv8 models,
> with the weights its developer, Ultralytics, pretrained on the COCO
> dataset of 80 everyday object classes. The weights were used as
> published, without further training; at about 3.2 million parameters,
> the model is small enough to run on the in-van phone. Only the person
> class is counted: a detected box counts as one passenger when its person
> score is at least 0.45, and boxes that overlap by more than half
> (intersection over union of 0.50) are merged as one person. On the
> phone, the model runs on the processor in half precision at an input of
> 320 by 320 pixels; the evaluation uses the same weights and thresholds.

**The person-only output layer: paste only once the phone counts with it.**
The model's last layer has also been cut to the person output
(`ai_service/tools/person_only.py`; `docs/benchmarks/
person_only_2026-11-30.md`). The phone carries both versions, but counting
still uses the 80-class one until the phone's own Benchmark has timed
both. Until then this paragraph is a finding the evaluation can report,
not a description of the running system:

> Because only the person class is counted, the model's output layer was
> also cut to that class alone, keeping its pretrained weights unchanged,
> so that the model no longer computes scores for the other 79 classes.
> Every detection stayed exactly as before: on all 11,501 evaluation
> frames at 320 pixels the count was identical to the full model's, while
> each frame took 1.5 to 3 percent less time on a laptop processor.

**Table 4, the Python row (line 133).** Python no longer runs the model
"at the edge": the phone runs it in a native Android app. Replace the
usage with:

> Used for the backend services, the evaluation of the YOLOv8n model on
> the test images, and processing location-based check-in coordinates.

and add a row:

> | Kotlin | Used for the in-van phone's app, which runs YOLOv8n (LiteRT) on the door camera's stream, reads GPS, and reports door events to the server. |

**Scope and Limitation (line 76), after "…in-van lighting and camera
placement":**

> The model was pretrained on everyday photographs rather than van
> interiors, so an object shaped like a person, such as clothing hung
> near the door, can be counted as a passenger. This was observed during
> testing, and correcting it would require retraining the model on
> labelled images of the cabin.

---

## 23. Terminal fees: an override delays them, never waives them; a voided trip's parking  (brief rev 721 §4.2 Rules; the `TripSchedules` dictionary, `PaymentStatus` row)

The paper sets `PaymentStatus = 'Overridden'` when the Terminal Manager
lets a trip start before its terminal fees are recorded, and stops there,
so an overridden trip reads as unsettled for good, even after the van
pays. Since 30 Nov (the owner's decision; migration 041) an overridden
trip becomes `'Paid'` once its van's statement is paid, as a
`'Left_Unpaid'` one already did. The override columns are never cleared.

**`PaymentStatus` row, the description.** Replace with:

> 'Paid' when the terminal fees are recorded; 'Overridden' after the
> Terminal Manager lets the trip start before they are recorded;
> 'Left_Unpaid' when the system started a trip whose fees were not
> recorded. An 'Overridden' or 'Left_Unpaid' trip becomes 'Paid' once its
> van's statement is paid, and PaymentOverrideBy, PaymentOverrideAt and
> PaymentOverrideNote are kept, so the override stays on record.

**Where the paper describes the override, add:**

> An override lets a van leave before its terminal fees are recorded; it
> does not waive them. The fees stay on the van's balance until the
> Cashier records them, and once they are, the trip reads as paid while
> the office can still see who let it go, when, and the written reason.

**Where the paper gives the ₱50 parking fee, add** (the owner's decision,
30 Nov):

> The parking fee is owed once a van has been at the terminal that day,
> even if its only trip is voided; a voided trip owes no DCOTT ticket.

**Where the paper describes cancellation, add** (built 30 Nov):

> When the cooperative voids a trip, each passenger holding a seat on it
> is told in the app that the trip was cancelled by the cooperative. A
> passenger who has already paid is directed to the terminal office about
> the fare, since the system records cash payments but does not refund
> them.

---

## 24. A camera phone is checked out for a trip  (brief rev 721 §5.5 Phone custody; `Edge_Devices` and `Device_Checkouts`, Tables 37–38; the role table, "Check a phone out")

The paper has the office check a phone out "to a Dispatcher and van",
chosen separately. Since 28 Nov the office picks one thing, the trip, and
the van and Dispatcher are the trip's, so a phone cannot go out with a
van and a Dispatcher that do not belong together. The schema is
unchanged: `Device_Checkouts` still stores the van and the Dispatcher,
and door events are still matched to the van's trip by time.

**The role table.** Replace "Check a phone out (after the setup check) to
a Dispatcher and van, and receive it back" with:

> Check a phone out for a trip (after the setup check), which assigns it
> to that trip's van and Dispatcher, and receive it back

**Where the paper describes the phone pool, add:**

> The office checks a phone out for a particular trip, so it goes out
> with that trip's van and Dispatcher. The office's phone list shows
> which trip each phone is counting for, and warns when the trip's
> Dispatcher is no longer the one holding the phone.

---

## 25. The 15 % on a full van; road pickups alerted; who sees the vans  (brief rev 721 item 13 and Equation (2); §2.3.2.1; Scope and Limitation; Data Privacy; the role table)

> **Items 1 and 2 are superseded by section 27 (17 Dec 2026): do not paste
> their wording.** Item 3 stands, except that passengers no longer see a
> van's seats left; section 27 has its wording too.

The owner's decisions of 1 Dec 2026, built the same day (migrations 042
and 043). They change three things the paper states.

**1. The 15 % is the dispatching fee of a full van.** The paper computes
A2Z's 15 % from the passengers on the list, `ρ × (B + W)`. A2Z charges it
on a full van instead, paid at the terminal before Start whether or not
the van is full. For a route trip:

    15 % = rate × seat capacity × full-route fare

The full-route fare is the fare from the route's first stop to its last.
On Ecoland–Cotabato, whose fare is ₱363, that is 0.15 × 14 × ₱363 = ₱762.30 every trip,
whoever boards and wherever they get off. It is also the most the
operator pays for the trip. A rental keeps 15 % of its agreed fee. The
₱75 DCOTT ticket and the day's ₱50 parking stay separate fees. Passengers
still pay by destination, and their fares are the operator's income, B
and W. Disputes are about driving flags only (the owner's decision, 1 Dec):
no passenger line changes the fee, and a rental's fee is agreed with the
office up front. Where the paper says the operator may dispute a fare
line (Table 39, `Disputes.Subject`), say instead:

> The operator may dispute a driving flag, in their own words, recorded by
> the trip's Dispatcher, the Cashier or the Terminal Manager; only the
> Terminal Manager decides, upholding or rejecting it with a written
> reason. The terminal fees themselves are fixed on a full van and are
> not disputed.

Replace Equation (2) and its sentence with:

> A2Z's 15 % is the dispatching fee of a full van: for a route trip it is
> 15 % of the seat capacity (14) times the full-route fare, the fare from
> the route's first terminal to its last, and it is paid at the terminal
> before the trip starts whether or not the van is full. It does not
> change with the passengers aboard and is the most the operator pays for
> the trip. The ₱75 DCOTT ticket and the ₱50 daily parking are charged
> beside it. The operator's share is the cash collected less these
> terminal fees.

and in the data dictionary, Remittances: add `FeeBasis` ENUM('Fares',
'Full_Van'), the rule the statement opened under (statements before
1 Dec 2026 are 'Fares'). Remittance_Lines: on a 'Full_Van' statement a
route trip's line records income only (`ShareAmount` 0.00).

**2. The camera is the check on road pickups.** Because the full van is
paid for, the driver may fill empty seats after leaving the terminal,
and those fares are his. The paper (and the study's earlier limitation)
says a roadside pickup is neither flagged nor priced. It is now alerted:
each boarding the door camera sees after departure tells the Terminal
Manager when, where on the route, and how many are aboard. It is never
priced. Replace the roadside-pickup limitation with:

> Once a van has paid its terminal fees and left, it may stop for
> passengers on the road, who pay the driver directly; their fares are
> not recorded, since the dispatching fee was already paid for a full
> van. The door camera reports each such boarding to the Terminal
> Manager, with its place on the route and the number aboard, so that a
> van carrying more than its 14 seats, or one whose driver misreports
> its pickups, is visible. The camera's count sets no fare.

**3. Who sees the vans.** Section 18's privacy wording changes:

> A van's position is personal data about its operator, who drives it
> (RA 10173). Only the Terminal Manager sees every van, live and
> afterwards; the Cashier and the Dispatcher do not. A signed-in
> passenger sees the vans on the road, each with its position and the
> seats it has left according to its door camera (shown as unknown when
> the camera is not reporting), so that a person waiting by the road can
> flag one down. A passenger holding a seat also sees the trail of their
> own trip while it runs.

**Role table:** the Cashier no longer has the live map (Overview), and
the Van Status Board shows the Cashier each van's state and balance but
not its position.

---

## 26. What the schema no longer has  (the data dictionary, Tables 25–44; §2.3.5; §9)

Migration 044 (1 Dec 2026, the owner's review) removed what the system no
longer used. Every item was unused by the code and empty in the live
data. If the paper's data dictionary or figures still show them, take
them out:

- **Tables.** `Yolov8_audit_logs` (the rev 468 camera audit; Table 19 in
  the export, line 479, and the ERD), `Cash_Remittances` (the crew's
  per-trip cash handover, replaced by the van's daily statement,
  `Remittances`), and `Van_Photos` (a van's four photographs are columns
  on `Vans`). The schema now has **39 tables**, counting
  `schema_migrations`.
- **Columns.** `Users.FcmToken`; `Notifications.FcmMessageId` and
  `DeliveryStatus`; `PassengerSettings.TailoredSchedules` (the passenger's
  "Departures to my saved destinations" switch, which no notice ever
  used).
- **Values.** The booking type `Driver_Issued` and the booking status
  `Pending` (a booking starts `Confirmed`); the seat status `Blocked`; the
  conversation kind `Conductor_Driver`; the notification types
  `Variance_Alert`, `Unremitted_Fare`, `Tailored_Schedule`,
  `Terminal_Policy` and `Home_Pickup_Photo`.
- **Settings.** `LicenceExpiryWarningDays`, `TrackingPingIntervalSeconds`
  (the phone reports its position every second) and `WalkinInfoRequired`.

Section 9's discussion of `yolov8_audit_logs.variance` describes the
retired rev 468 audit. Where the paper still needs a signed difference,
the rule since rev 603 is the door count against the passenger list
before departure (§17, §25), not a stored variance.

---

## 27. A2Z's interview: one price, the 15 % by passenger, the missing 15 %, the waiting limit, no Dispatcher  (brief rev 721 item 13 and Equation (2); the fare matrix; §2.3.2.1; Scope and Limitation; the role table; the data dictionary)

What A2Z said in the interview, with the group's decisions of 17 December
2026, built the same day (migrations 045 to 049).

**1. One price per route.** The paper says the fare depends on the pair of
terminals. A2Z charges one price per route wherever the passenger gets
off. Replace the fare-matrix sentence with:

> A2Z charges one fixed price per route. A passenger who gets off before
> the last terminal pays the same as one who rides to the end: a passenger
> who leaves the Cotabato van at Kidapawan pays the Cotabato price. The
> price is set by the Terminal Manager with the date it takes effect. The
> system can also hold a fare for each pair of terminals, which A2Z's
> earlier paper trip ticket used.

*Before pasting, ask A2Z whether the one price is LTFRB-approved (question
16 in `QUESTIONS_FOR_COOPERATIVE.md`). Do not write "LTFRB-approved fare"
beside it until they say so.*

**2. The 15 % is of each passenger's fare.** The paper's Equation (2),
`ρ × (B + W)`, is right again. Use it as printed, with:

> A2Z's 15 % is computed from the fares of the passengers on the list,
> booked and walk-in. A van that leaves with five passengers at ₱650 owes
> 15 % of ₱3,250, or ₱487.50. The ₱75 DCOTT ticket and the ₱50 daily
> parking are charged beside it, and all three are recorded before the
> trip starts. The operator's share is the cash collected less these
> terminal fees.

The operator disputes driving flags only: section 25's dispute wording
stands, but leave out its last sentence, "The terminal fees themselves are
fixed on a full van and are not disputed."

**3. The missing 15 %: what the camera is for.** A2Z's stated problem is
revenue leakage: a driver, or a dispatcher the driver hired, takes a fare
A2Z never hears of. Replace the roadside-pickup limitation with:

> Only A2Z's own Dispatchers may collect fares; drivers may not. The door
> camera checks this. It counts the passengers who are not on the list:
> those aboard beyond the list when the van leaves, and those who board on
> the road. A person who steps out and returns at the same place within 30
> minutes is not counted again. The system multiplies the count by the
> route's price and A2Z's rate and shows the result as missing. It bills
> nothing by itself: after the trip arrives, the Terminal Manager either
> adds the amount to the van's terminal fees or clears it with a written
> reason. When the camera was not working, the amount is shown as not
> known, never as zero.

State the limit plainly: the count is the camera's, so its accuracy is the
door-counting accuracy reported in the evaluation chapter, and no van trial
has measured the missing amount against a hand count yet.

**4. The waiting limit.** New; the paper does not mention it. Add to the
trip lifecycle:

> A van waits for passengers for at most two hours and thirty minutes,
> because other vans are in line behind it. Loading opens that long before
> the trip's departure time, and the departure time is the latest the van
> may leave. It may leave earlier once all its seats are paid. If it is
> still at the terminal at its departure time, the system tells the
> Dispatcher, the Cashier and the Terminal Manager that it must leave.

**5. A trip with the camera and no Dispatcher.** New. Add to the role table
and the lifecycle:

> When no A2Z Dispatcher is available, the office may send a van with its
> door camera only. Passengers then pay the Cashier at the terminal, who
> marks their seats as paid, lists walk-in passengers and answers for any
> boarding the camera saw that is not on the list. The Cashier can do this
> on such trips only. The trip cannot start unless its camera is reporting.

Role table: the Cashier's row gains "Collects fares, on trips with no
Dispatcher". Do not write that the camera collects or replaces the
Dispatcher: it counts; a person takes the money.

**6. Who sees the vans.** In section 25's item 3 wording, replace the third
sentence, from "A signed-in passenger sees the vans on the road", with:

> A signed-in passenger sees where the vans on the road are. The app does
> not show their free seats or invite the passenger to flag one down, since
> a fare paid on the road is not collected by A2Z.

**7. The data dictionary.** The schema now has **40 tables**, counting
`schema_migrations`.

- New table `Missing_Shares`, one row per decided trip: `MissingShareID`,
  `TripID`, `RemittanceID`, `Decision` ('Billed', 'Cleared'),
  `PassengerCount`, `FarePerPassenger`, `RatePct`, `Amount`, `Reason`,
  `DecidedBy`, `DecidedAt`.
- `Remittances` gains `MissingShare`, and its terminal fees are now the
  15 %, the DCOTT tickets, the parking and any billed missing share. Its
  `FeeBasis` (section 25) stays: statements of 1 to 16 December 2026 may
  read 'Full_Van'; new ones read 'Fares'.
- `Trips` gains `CameraOnly`. It is true only where `DispatcherID` is null.
- `Device_Checkouts.DispatcherID` may be null: the phone went out with a
  van that had no Dispatcher.
- `Notifications.Type` gains 'Must_Leave'.
- `Cooperative_Policies` gains `FareRule` ('One_Price' or 'By_Drop_Off') and
  `MaxWaitMinutes` (150).
