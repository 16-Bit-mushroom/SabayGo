# SabayGo end-user tasks

The tasks each person does with SabayGo, one table per role. This list is
what the usability work measures: `ux_eval/` runs each task the same way
before and after a change (`ux_eval/README.md`), the team retests it by hand
in `docs/TASK_FLOW_LOG.md`, and the SUS sessions use it as their script
(`docs/USABILITY_TEST_PROTOCOL.md`). Results are in `docs/UX_AUDIT.md`.

Drafted 12 Dec 2026 from the apps as built (rev 721, with the owner's
decisions of 12 Nov and 1 Dec). **The owner reviews this list**: add, drop
or reword tasks here, and the scripts follow.

- **How often**: daily, weekly, rare, once. A daily task done by many people
  weighs most when problems are ranked.
- **Start**: where the person is when the task begins. Unless it says
  otherwise they are already signed in.
- **Target**: the fewest taps a well-designed flow should need, counted as
  in `ux_eval/README.md` (each tap, click or field is one; typing in a field
  is counted separately). The baseline is compared against it.
- **Measured**: `auto` is run by `ux_eval/`; `device` needs a phone, the
  camera or GPS and is measured by hand in Phase 5.

## Passenger (phone app)

| ID | Task | How often | Start | Done when | Target | Measured |
|---|---|---|---|---|---|---|
| P1 | Create an account | once | Welcome screen | Signed in on Home | 7 | auto |
| P2 | Find a trip and reserve a seat | daily | Home, no journey remembered (a new phone) | A booking code on screen | 4 | auto |
| P3 | See the booking code and what to do next | daily | Home | The code and the pay-before time on screen | 1 | auto |
| P4 | "I'm here to pay" at the terminal | daily | Home | "The Dispatcher knows you are here" | 2 | auto (position answered) |
| P5 | Cancel an unpaid reservation | weekly | Home | "Cancelled" on the reservation | 3 | auto |
| P6 | Book for someone else, with a home pickup | rare | Home | A booking code for the other person | 7 | auto |
| P7 | Rent a van (special trip request) | rare | Home | "Request sent" | 6 | auto |
| P8 | See the van on the map, or vans on the road with free seats | weekly | Home | The van's position on screen | 2 | auto |
| P9 | Write to the Dispatcher | weekly | Home | The message in the thread | 3 | auto |
| P10 | Raise an SOS | rare | Riding, on the trip | "Alert recorded" | 3 | auto |
| P11 | Read a notice (seat paid, seat released) | daily | Home | The notice open | 1 | auto |
| P12 | Change my phone number | rare | Home | "Saved" | 4 | auto |

## Dispatcher (phone app)

| ID | Task | How often | Start | Done when | Target | Measured |
|---|---|---|---|---|---|---|
| D1 | Sign in and open my next trip | daily, each trip | Welcome screen | The trip screen | 5 | auto |
| D2 | Find a passenger by code or name and mark the seat Paid | daily, dozens | The trip screen | "Paid" on the passenger | 3 | auto |
| D3 | List a walk-in | daily, many | The trip screen | The walk-in's code and the fare to collect | 3 | auto |
| D4 | Depart, and later Arrived | daily, each trip | The trip screen, trip started | "On the road", then "Completed" | 2 each | auto |
| D5 | Mark Paid with no signal, then sync | weekly | The trip screen, offline | The Paid mark reaches the server | 3 | device (the offline queue is off in the web build) |
| D6 | Answer a passenger's message | daily | Any screen | The reply in the thread | 3 | auto |
| D7 | Explain a door-camera alert | weekly | The trip screen | The alert explained | 3 | device |
| D8 | Raise an SOS (breakdown) | rare | The trip screen | "Alert recorded" | 3 | auto |
| D9 | Dispute a driving flag | rare | The trip screen | "Dispute recorded" | 4 | needs a flag in the data |
| D10 | A trip with no passengers ("Not a passenger trip") | rare | The trip screen | The trip marked | 3 | auto |

## Cashier (office console)

| ID | Task | How often | Start | Done when | Target | Measured |
|---|---|---|---|---|---|---|
| K1 | Record a trip's terminal fees and the operator's share | daily, each trip | Trips | "Payment recorded" | 2 | auto |
| K2 | Start a trip | daily, each trip | Trips | "Trip started" | 2 | auto |
| K3 | Read a van's statement for the day | daily | Trips | The statement with its balance | 2 | auto |
| K4 | Charge parking for a van with no trip today | daily | Money | "Payment recorded" | 3 | auto |
| K5 | Reply to a message | weekly | Any page | The reply sent | 3 | auto |

## Terminal Manager (office console)

| ID | Task | How often | Start | Done when | Target | Measured |
|---|---|---|---|---|---|---|
| M1a | Add a terminal | rare (set-up) | Overview | The terminal in the list | 6 | auto |
| M1b | Add an operator and a van, and validate them | rare (set-up) | Overview | Both validated | 12 | auto: the operator (the van's four photos by hand) |
| M1c | Add a Dispatcher and validate them | rare (set-up) | Overview | The Dispatcher validated | 8 | auto |
| M1d | Add a trip schedule (a daily departure) | rare (set-up) | Overview | The departure in Trip Schedules | 5 | auto |
| M2 | Post an extra trip with a van and a Dispatcher | daily | Overview | "Posted" | 6 | auto (the time typed, not dialled) |
| M3 | Give tomorrow's first trip a van and a Dispatcher | daily | Overview | Both shown on the trip's row | 5 | auto |
| M4 | Review a trip that started without its fees or a phone | daily | Overview | The start reviewed | 3 | auto |
| M5 | Read a boarding the door camera flagged | daily | Overview | The boarding decided | 3 | device (needs door events) |
| M6 | Decide a driving-flag dispute | weekly | Overview | The dispute decided | 4 | needs a flag in the data |
| M7 | Respond to an SOS and close it | rare | An alert on any page | "Emergency closed" | 4 | auto |
| M8 | Cancel (void) a trip | rare | Overview | The trip voided | 4 | auto |
| M9 | Approve a van rental with its fee | weekly | Overview | "Approved" | 4 | auto |
| M10 | Give a camera phone its set-up code | rare | Overview | The code on screen | 3 | auto |
| M11 | Change a rule (the home-pickup distance) | rare | Overview | "Saved" | 4 | auto |

## Camera phone (edge app)

Set up once per van by the team; listed so it is not forgotten, but not part
of the visual redesign (`edge_app/` is native Android).

| ID | Task | How often | Done when | Measured |
|---|---|---|---|---|
| E1 | Enter the set-up code and the server address | once per phone | "Connected" | device |
| E2 | Draw the door line | once per van | The layout saved | device |
| E3 | Check the camera is counting before a trip | daily | "Working" | device |
