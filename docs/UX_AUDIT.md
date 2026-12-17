# UX audit, baseline (12 Dec 2026)

Every end-user task in `docs/UX_TASKS.md`, done in the apps as built on
`main` (0d0cf49), before any redesign. This is the "before" that the
redesign is measured against, and the list of what it has to fix.
**Gate: the owner reviews the task list and the ranked findings below
before the design direction (Phase 2) starts.**

## How it was done

1. **Each task, run in the real apps** on fresh data (A2Z's Day 1 setup +
   `seed_alpha.py` + `seed_live_now.py`, in a database of its own), by
   `ux_eval/`: the console at 1366 × 768 (a common laptop), the phone app's
   web build at 390 × 844. Taps, typing, scrolls, screen changes and system
   waits are counted; time is estimated with the Keystroke-Level Model.
   `ux_eval/README.md` says what that can and cannot claim.
2. **An expert review against Nielsen's ten heuristics** of each surface,
   scored 0–4 on impeccable's rubric (`.claude/skills/impeccable/reference/critique.md`):
   0 no support, 2 partial, 4 excellent; the most is 40. One reviewer
   (Claude); the plan has 2–3 team members score on their own as well, and
   the scores are averaged.
3. **Sweeps** for the rules in `CLAUDE.md` and the design systems: the
   wording rules, raw colours in screens, the layout tests.

Findings are typed and rated as in `docs/TASK_FLOW_LOG.md` (Severity 3 blocker
or wrong information, 2 major, 1 minor) and ranked by severity × how often the
task is done (daily for many people 3, daily 2, weekly or rare 1); a safety
finding goes first whatever its frequency.

## Heuristic scores (before)

| | H1 Status | H2 Real world | H3 Control | H4 Consistency | H5 Errors | H6 Recognition | H7 Efficiency | H8 Minimal | H9 Recovery | H10 Help | **Total** |
|---|---|---|---|---|---|---|---|---|---|---|---|
| Passenger app | 2 | 3 | 3 | 2 | 3 | 3 | 2 | 3 | 2 | 3 | **26 / 40** |
| Dispatcher app | 2 | 3 | 3 | 3 | 3 | 3 | 3 | 3 | 3 | 3 | **29 / 40** |
| Console, Cashier | 3 | 2 | 2 | 3 | 2 | 2 | 3 | 2 | 3 | 3 | **25 / 40** |
| Console, Terminal Manager | 1 | 2 | 3 | 2 | 2 | 2 | 2 | 2 | 3 | 3 | **22 / 40** |

On the rubric's bands (90 % excellent, 70 % good, 50 % acceptable), the
Dispatcher app is good (73 %), the passenger app (65 %) and the Cashier's
console (63 %) acceptable, the Terminal Manager's console (55 %) acceptable
at the edge. The low marks come from a handful of findings, not from the whole:
the Manager's H1 is the SOS that arrives without a sound or a banner (U-01),
a row that loses the van when the Dispatcher is picked (U-02) and a trip
shown as paid that is not (U-03).

## The tasks, measured

Run on 12 Dec 2026 at 20:07–20:30 (`ux_eval/results/2026-12-12_baseline.jsonl`,
screenshots beside it). **35 tasks run, 33 finished; the 2 that could not be
finished are defects (U-02, U-04).** Taps include the tap into each field;
the KLM estimate is for a practised user (`ux_eval/README.md`). Over its
target means more taps than the task's target in `docs/UX_TASKS.md`.

**Passenger (phone app, 390 × 844)**

| Task | Taps | Typed | Scrolls | Screens | Wait | KLM | Target | Note |
|---|---|---|---|---|---|---|---|---|
| P1 Create an account | 8 | 5 fields, 54 chars | 0 | 2 | 1.2 s | 36.7 s | 7 | |
| P2 Find a trip and reserve a seat | 4 | – | 1 | 5 | 3.2 s | 15.9 s | 4 | the scroll is U-11 |
| P3 See the booking code and what to do | 1 | – | 0 | 1 | 0.8 s | 3.4 s | 1 | |
| P4 "I'm here to pay" | 3 | – | 0 | 2 | 1.1 s | 8.7 s | 2 | |
| P5 Cancel an unpaid reservation | 4 | – | 1 | 4 | 0 s | 12.7 s | 3 | |
| P6 Book for someone else, home pickup | 12 | 2, 33 | 2 | 6 | 0.2 s | 44.9 s | 7 | tomorrow by calendar (U-12) |
| P7 Rent a van | 15 | 4, 55 | 0 | 5 | 0.2 s | 53.8 s | 6 | intro page (U-23), clock dial for the time |
| P8 See my van on the map | 3 | – | 0 | 3 | **11.5 s** | 19.2 s | 2 | the blank wait is U-27 |
| P9 Write to the Dispatcher | 5 | 1, 29 | 0 | 4 | 0.4 s | 21.3 s | 3 | |
| P10 Raise an SOS | 3 | – | 0 | 1 | 0.6 s | 8.2 s | 3 | |
| P11 Read a notice | 3 | – | 0 | 3 | 0 s | 7.7 s | 1 | includes a Back from the previous screen |
| P12 Change my phone number | 4 | 1, 11 | 0 | 3 | 0.4 s | 13.7 s | 4 | |

**Dispatcher (phone app, 390 × 844)**

| Task | Taps | Typed | Scrolls | Screens | Wait | KLM | Target | Note |
|---|---|---|---|---|---|---|---|---|
| D1 Sign in and open my next trip | 5 | 2, 21 | 0 | 4 | 5.9 s | 24.5 s | 5 | |
| D2 Find a passenger, mark Paid | 3 | 1, 3 | **1** | 2 | 0.4 s | 11.4 s | 3 | the scroll, on every trip, is U-06 |
| D3 List a walk-in | 3 | – | 0 | 2 | 0.9 s | 8.5 s | 3 | |
| D4 Depart | 3 | – | 0 | 2 | 0.5 s | 8.2 s | 2 | one tap is Refresh, to see Depart (U-05) |
| D4b Arrived | 2 | – | 0 | 2 | 0.4 s | 5.5 s | 2 | |
| D6 Answer a message | 5 | 1, 25 | 0 | 3 | 0.4 s | 20.2 s | 3 | |
| D8 Raise an SOS | 3 | – | 0 | 1 | 0.9 s | 8.5 s | 3 | |

**Cashier (console, 1366 × 768)**

| Task | Taps | Typed | Scrolls | Screens | Wait | KLM | Target | Note |
|---|---|---|---|---|---|---|---|---|
| K1 Record a trip's fees | 3 | – | 0 | 2* | 0.9 s | 8.6 s | 2 | one tap is Refresh |
| K2 Start a trip | 3 | – | 0 | 4 | 0.3 s | 8.0 s | 2 | one tap closes the warning that came after (U-14) |
| K3 Read a van's statement | 1 | – | 1 | 1 | 0.2 s | 5.2 s | 2 | |
| K5 Reply to a message | 4 | 1, 49 | 0 | 1 | 1.5 s | 25.4 s | 3 | |

**Terminal Manager (console, 1366 × 768)**

| Task | Taps | Typed | Scrolls | Screens | Wait | KLM | Target | Note |
|---|---|---|---|---|---|---|---|---|
| M1a Add a terminal | 8 | 3, 28 | 0 | 2 | 0.4 s | 28.6 s | 6 | latitude and longitude typed (U-19) |
| M1b Add an operator, validate | 15 | 4, 49 | 0 | 4 | 0.8 s | 52.7 s | 8 (the operator) | licence date through a calendar; validate as a second step (U-24) |
| M1c Add a Dispatcher, validate | 12 | 5, 58 | 1 | 2 | 0.8 s | 50.1 s | 8 | |
| M1d Add a trip schedule | 11 | 2, 4 | 0 | 5 | 1.3 s | 30.4 s | 5 | five taps for the time |
| M2 Post an extra trip | 13 | 2, 3 | 0 | 7 | 0.9 s | 34.9 s | 6 | five taps for the time |
| M3 Van and Dispatcher for tomorrow's trip | 8 | – | 0 | 7 | 1.7 s | – | 5 | **not done: U-02** |
| M4 Review a start | 3 | – | 15 | 3 | – | – | 3 | **not done: nothing to decide (U-04)** |
| M7 Respond to an SOS, close it | 5 | 1, 33 | 0 | 3 | 0.8 s | 22.8 s | 4 | once found: on Overview nothing shows it but the bell (U-01) |
| M8 Void a trip | 7 | 1, 35 | 0 | 5 | 0.5 s | 28.1 s | 4 | |
| M9 Approve a van rental | 6 | 2, 38 | 0 | 4 | 1.0 s | 26.9 s | 4 | |
| M10 A camera phone's set-up code | 7 | 1, 18 | 0 | 5 | 0.4 s | 23.3 s | 3 | the code is 43 characters (U-18) |
| M11 Change a rule | 4 | 1, 4 | 3 | 1 | 0.4 s | 19.0 s | 4 | |

\* The counter missed the payment dialog (its record says 0); it opens and
closes, so 2. Taps marked as Refresh, Back or closing a warning are real taps
the current design asks for.

**Over target**: 22 of the 33 finished tasks need more taps than their
target, most by one or two (a Refresh, a scroll, a warning to close, a time
entered through a picker). The largest gaps are the set-up and rare tasks
(P6, P7, M1a–M1d, M2) and the time pickers (five taps for a time in M1d,
M2 and P7). The daily tasks at a van door (D2, D3, D4) and the passenger's
booking (P2–P4) are already within one tap of their targets: there the
redesign's work is what is on screen, not the count.

## Findings, ranked

Defects (wrong information, or a task that cannot be finished) come first:
they are bugs to fix whatever the redesign does, and **U-01 to U-04 should
be fixed before anyone else tests the system.**

| ID | Finding | Where | Type | Sev | Task, how often | Heuristic |
|---|---|---|---|---|---|---|
| U-01 | **An SOS reaches the office without a sound, a banner or a pop-up.** On most pages the only signs are a red outline on a top-bar chip whose words are cut off ("Open emergenci…") and the bell's count; on Overview, the Terminal Manager's home page, the top bar shows no chips and "Needs you today" has no emergencies line, so with two SOS open the only sign was the bell's "4". | Console, top bar | Hidden | 3 | M7, rare but safety | H1 |
| U-02 | **A trip's row cannot hold a van and a Dispatcher at once.** Picking the Dispatcher on the trip sheet clears the van, and picking the van clears the Dispatcher; each time it says "Saved." The row sends only the value just picked and `null` for the other, to an endpoint that replaces both (`dispatch_repository.dart:323`, called from `trip_sheet.dart:584` and `:605`). M3 cannot be done. | Console, Trips | Error | 3 | M3, daily | H1, H5 |
| U-03 | **A trip let go before its fees is shown as paid.** Its panel's badge says "Terminal fees recorded" (green) while the same panel, Money and the Van Status Board say ₱887.30 is unpaid. Once a trip has left, any fee state but "left unpaid" counts as paid, "overridden" included (`trip_monitor_screen.dart:366`). | Console, trip panel | Error | 3 | M4, daily | H1, H4 |
| U-04 | **Review Starts lists trips with nothing to review.** An unaudited trip let go before its fees opens the trip panel, which has no decision on it; it never leaves the list, and Overview says Review Starts has "nothing waiting" while the page lists two. M4 cannot be done as listed. | Console, Reviews | Disconnected | 3 | M4, daily | H1, H4 |
| U-05 | **The Dispatcher's screen does not learn what the office did.** After the Cashier recorded the fees it still said "UNPAID · Hand ₱887.30 to the Cashier"; after Start it still said "scheduled", and Depart appeared only after Refresh. A Dispatcher who does not tap Refresh is told to hand over money already handed over. | App, Dispatcher trip screen | No feedback | 2 | K1 → D4, each trip | H1 |
| U-06 | **The list the Dispatcher works from is below the fold.** On the Boarding tab the door-camera card and the "riding as crew" switch come first; the passengers and **Mark ₱150 paid** need a scroll on every trip, even when no camera is in the van. | App, Dispatcher trip screen | Extra step | 2 | D2, dozens a day | H7, H8 |
| U-07 | **Record payment explains in a paragraph and adds up in a jump.** Five lines of prose come before the form; the breakdown shows the 15 % (₱762.30) and then a Balance of ₱887.30 without the ₱75 ticket and ₱50 parking lines; "Operator's share: ₱0.00 of ₱0.00 already paid" reads as nothing. The receipt field's "0/64" counter sits on the next label. | Console, Record payment | Unclear | 2 | K1, each trip | H2, H8 |
| U-08 | **The console's menu is icons only on a laptop.** Under 1500 px the names fold away; at 1366 × 768 and on a 1280 projector the office reads seven unlabelled icons. | Console, sidebar | Hidden | 2 | Every office task | H6 |
| U-09 | **The Terminal Manager's top bar overflows at 1366 px**: "Open emergenci" is cut and runs under "Manager authority". | Console, top bar | Error | 2 | Always on screen | H8, H4 |
| U-10 | **New departures do not appear until the journey is chosen again.** The list said "No departures found" after a trip was posted; the time chips (Any time, Leaving soon…) do not ask again either. | App, Home | No feedback | 2 | P2, daily | H1 |
| U-11 | **Reserve a seat is below the fold.** On the trip sheet the cash notice and the camera notice come first; the button needs a scroll. | App, trip sheet | Extra step | 2 | P2, daily | H7, H8 |
| U-12 | **Tomorrow is three taps away.** The Day field opens a month calendar (Day, the date, OK); the 12 Nov design had Today · Tomorrow · Other day chips. | App, Home | Extra step | 2 | P2, P5, P6, P7 | H7 |
| U-13 | **"Special Trip" names two different things.** A trip the office posts is labelled "Special Trip" (the backend's default, `generate_trips.py:284`; the seed scripts pass "Extra trip"), the same name as a van rental (Rent a van, the Special Trips page). The Dispatcher's Next card and the console say "Special Trip" for an ordinary departure. | Both apps | Unclear | 2 | M2, D1, daily | H2, H4 |
| U-14 | **Start warns after it has started.** With no phone in the van, "Started, with warnings: … the trip is Unaudited" appears once the trip has started, when it can no longer change anything. | Console, Start | Error prevention | 2 | K2, each trip | H5 |
| U-15 | **A dialog with no way out.** Parking-only charge with no van free today shows one sentence: no list, no "no van is free today", no button; only a click outside closes it. | Console, Money | Dead end | 2 | K4, daily | H3, H9 |
| U-16 | **The server's words leak through.** "I'm here to pay" answers "Check-in at … opens at 18:05" (the retired word, and a 24-hour clock beside "6:05 PM" on the button) and "Checked in at … (0m)"; the reminder notice writes "P150.00 … 18:50"; the refusal appears above the button, half scrolled away. | App, reservation; Updates | Unclear | 2 | P4, P11, daily | H2, H4, H9 |
| U-17 | **Post a trip offers what will be refused.** The van menu lists vans on the road and a van with an unpaid balance; the Dispatcher menu lists Dispatchers already on a trip. | Console, Post a trip | Error prevention | 2 | M2, M3, daily | H5 |
| U-18 | **A camera phone's set-up code is 43 random characters** ("TnZp7Enq9FWQucZJFn229…") to be typed into the phone, shown once. | Console, Phones | Error prevention | 2 | M10, E1, once a phone | H5, H7 |
| U-19 | **A terminal's place is typed as latitude and longitude.** The office does not know them; a pin on a map is the usual way. "Terminal zone in metres" is jargon. | Console, Setup › Terminals | Unclear | 2 | M1a, once | H2, H5 |
| U-20 | **The map takes the scroll.** On Book for someone else, scrolling over the map zoomed it out to the whole world; on a phone a drag pans it. The title is cut ("Book for someone …") and the map is grey until its tiles load. | App, home pickup | Error | 2 | P6, rare | H3, H8 |
| U-21 | **One thing, three names.** The passenger's tabs "Chat" and "Updates" are the Dispatcher's "Messages" and "Alerts"; the passenger's Chat tab opens a screen titled "Messages". | Both apps | Unclear | 1 | P9, P11, D6 | H4 |
| U-22 | **The reminder stays after the seat is paid.** "Pay at the terminal" stays unread in Updates beside "Paid: your seat is confirmed". | App, Updates | Unclear | 1 | P11, daily | H1 |
| U-23 | **A placeholder is on every trip sheet**: "Questions: [name and position to be supplied by A2Z]" (A2Z's data-privacy contact, theirs to give). | App, trip sheet | Unclear | 1 | P2, daily | H2 |
| U-24 | **Saving a record is not the end of adding it.** An operator, van or staff member is saved as Pending and the same Terminal Manager validates it as a second step; the operator form's primary button is "Save and add another" when the next step is the operator's van; the licence expiry is required but not marked, and says so only after Save. | Console, Setup | Extra step | 1 | M1b, M1c, once | H5, H7 |
| U-25 | **Side panels squeeze the table beside them.** Adding a trip schedule cut "Delete" off and wrapped the times; the Name column is all dashes. | Console, Trip Schedules | Error | 1 | M1d, rare | H8 |
| U-26 | **Rent a van opens a page whose only control is "Request a van".** | App, Rent a van | Extra step | 1 | P7, rare | H7 |
| U-27 | **Track the van is blank for about 10 s**, then says "tracking begins when it leaves the terminal" of a van that has left. | App, Track the van | No feedback | 1 | P8, weekly | H1 |
| U-28 | **The SOS reply speaks to the office, not the passenger**: "4 in-app alert(s) sent to the office. No SMS was sent: no emergency contact numbers are set." | App, SOS | Unclear | 1 | P10, rare | H2 |
| U-29 | **Rules & Settings jumps to the top after Save**, losing the rule just changed. | Console, Rules | Lost context | 1 | M11, rare | H3 |
| U-30 | **A home-pickup guest is not on the list by name.** Their seat is listed under the booker's name ("Lea Santiago … · home pickup"), with the guest's name only under a separate Pickups tab, so searching the list for the guest finds nothing. | App, Dispatcher trip screen | Hidden | 1 | D2, rare | H6 |
| U-31 | **Small marks that do not explain themselves**: "ƒx" in the trip sheet's headers, a ₱ icon for "On site" on the Van Status Board, "Seats left 12" on a completed trip, "0m" as a message time. | Console, app | Unclear | 1 | various | H2, H8 |
| U-32 | **Sign-up shows example values that look filled in** ("Juan", "Dela Cruz", "09171234567"). | App, Create account | Unclear | 1 | P1, once | H5, H6 |

### What works, and the redesign keeps

- **The Dispatcher's Next card** says what to do now ("Collect ₱150 in cash
  from 1 passenger … They are here to pay now"; "Everyone listed has paid.
  The office starts the trip"). The walk-in screen is one tap on a stop and
  one on **Log ₱150**, with **Next passenger** for a queue. Mark Paid and
  Depart confirm with the amount and the consequence.
- **The passenger's booking code is a ticket**, large, with the pay-before
  time and what happens if it is missed; "Paid. Your seat is yours." follows
  by itself. The usual journey is remembered. The SOS is three taps and
  ends with "If nobody reaches you shortly, call 911."
- **The Cashier records a trip's fees from its row**, the amount filled in,
  and the row says "Start opens at 6:20 PM".
- **Honest states everywhere**: "Not counted", "No phone in the van",
  "The van has not started reporting yet": no invented number.
- **Guidance at the right moment**: the van form says to add the operator
  first and links to it; refusals in the console explain themselves.

## Sweeps

| Check | Result |
|---|---|
| Wording rules (`CLAUDE.md`, 12 Nov): "due", "owed", "check in" in screen text | 22 strings in the apps ("Money due", "Only ₱… is due", "Share due", "When check-in opens"…), 5 messages from the server ("Check-in at … opens at", "Checked in at … (0m)", "Check-in withdrawn") |
| "Special Trip" on an ordinary departure | the backend's default label (U-12) |
| Raw colours in screens (`UI_UX_RECOMMENDATIONS.md` §4) | 10, all in the console: the sign-in page (6), the Today panel, the van board, the trip sheet, Boarding Audit. It was 0 on 10 Nov |
| Layout and accessibility tests (`mobile/`, `flutter test`) | 177 pass: every screen at 320 and 390 dp and at 200 % text, 48 dp targets, labels, AA contrast. The console has one smoke test and no layout test |

## Not measured here, and why

| Task | Why |
|---|---|
| D7 Explain a door-camera alert, M5 a flagged boarding | need the camera phone's door events: measured on the device in Phase 5 |
| D9, M6 Driving-flag disputes | no driving flag in the data |
| D5 Mark Paid with no signal | the offline queues are off in the web build (`core/offline/seat_mark_queue.dart`). In the browser, Mark as Paid offline did nothing and said nothing, and typing in the search box sent the screen back to the top: both to check on the phone |
| D10 Not a passenger trip | needs a trip of the Dispatcher's with nobody booked, on the day |
| K4 Parking only | every van has a trip today in this data; the dialog's dead end is U-15 |
| M1b's van | the van form needs four photos; the operator is measured, the van by hand |
| Time and success with real people | the SUS sessions, Phase 5 |
