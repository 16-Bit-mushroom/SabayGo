# 2.3.4 Data Dictionary (rev 721)

The data dictionary serves as the authoritative reference for the system's MySQL 8.0 database, defining every field, data type, size, and constraint. It lists the major tables, reflecting migrations 001 to 037 (rev 721); supporting tables (messaging, device logs, disputes, special trips and similar) are omitted: cash-only booking with a booking code, the Booked (B) and Walk-up (W) income groups, and the terminal fees (15% A2Z charge, PHP 75 DCOTT ticket per trip, PHP 50 parking per van per service day). Primary keys are UUIDs stored as CHAR(36) unless stated. All timestamps are naive local time (Asia/Manila). Dates and times are DATETIME(6) unless stated. The system holds and moves no money; the tables record which seats the Dispatcher marked as paid and the amounts handed over.

Conventions: **PK** primary key, **FK** foreign key (the target table is named in the description), **UNIQUE** unique, **NULL** nullable, **NOT NULL** required, **DEFAULT x** default value.

**Table 9. Users table**

Login identity shared by every role. Profile details live in passenger_profiles and staff_profiles; operators have no login and no row here.

| Field Name | Data Type | Constraints | Description |
| :---- | :---- | :---- | :---- |
| user_id | CHAR(36) | PK, NOT NULL | Unique identifier (UUID) of the account. |
| email | VARCHAR(255) | UNIQUE, NOT NULL | Used for sign-in and notifications. |
| phone_number | VARCHAR(20) | UNIQUE, NULL | Mobile number (e.g., +63 917 123 4567). |
| password_hash | VARCHAR(255) | NOT NULL | Salted hash of the password; the password itself is never stored. |
| role | ENUM | NOT NULL | Strict values: 'passenger', 'dispatcher', 'terminal_manager', 'cashier', 'admin'. |
| account_status | ENUM | NOT NULL, DEFAULT 'active' | Strict values: 'active', 'suspended', 'inactive'. |
| fcm_token | VARCHAR(512) | NULL | Push-notification device token of the latest sign-in. |
| last_login_at | DATETIME(6) | NULL | Time of the latest successful sign-in. |
| created_at | DATETIME(6) | NOT NULL, DEFAULT NOW | When the record was created. |
| updated_at | DATETIME(6) | NOT NULL, DEFAULT NOW | When the record was last changed. |

**Table 10. PassengerProfiles table**

Stores the identity and emergency-contact details of each passenger (formerly the Passengers table).

| Field Name | Data Type | Constraints | Description |
| :---- | :---- | :---- | :---- |
| user_id | CHAR(36) | PK, FK, NOT NULL | PK and FK to users; one profile per passenger account. |
| first_name | VARCHAR(70) | NOT NULL | First name of the passenger. |
| middle_name | VARCHAR(70) | NULL | Middle name of the passenger. |
| last_name | VARCHAR(100) | NOT NULL | Last name of the passenger. |
| home_address | VARCHAR(255) | NULL | Passenger's saved residence (e.g., Matina Crossing). |
| gender | ENUM | NULL | Strict values: 'male', 'female', 'other', 'undisclosed'. |
| emergency_contact_name | VARCHAR(150) | NULL | Full name of the designated emergency contact. |
| emergency_contact_relation | VARCHAR(50) | NULL | Relationship to passenger (e.g., 'Mother'). |
| emergency_contact_number | VARCHAR(20) | NULL | Mobile number of the emergency contact. |
| avatar_url | VARCHAR(512) | NULL | Location of the profile picture. |
| trust_rating | DECIMAL(2, 1) | NOT NULL, DEFAULT 5.0 | Rating out of 5.0 based on trip history. |

**Table 11. PassengerSettings table**

Per-passenger notification preferences, kept apart from the profile to keep it lightweight.

| Field Name | Data Type | Constraints | Description |
| :---- | :---- | :---- | :---- |
| user_id | CHAR(36) | PK, FK, NOT NULL | PK and FK to users. |
| push_enabled | BOOLEAN | NOT NULL, DEFAULT 1 | Master switch for push notifications. |
| tailored_schedules | BOOLEAN | NOT NULL, DEFAULT 1 | Receive suggestions for usual travel times. |
| trip_updates | BOOLEAN | NOT NULL, DEFAULT 1 | Receive updates on booked trips. |

**Table 12. SavedDestinations table**

Frequently used destinations a passenger saved for quick booking.

| Field Name | Data Type | Constraints | Description |
| :---- | :---- | :---- | :---- |
| destination_id | CHAR(36) | PK, NOT NULL | Unique identifier (UUID) of the saved place. |
| user_id | CHAR(36) | FK, NOT NULL | Links to the Users table. |
| label | VARCHAR(255) | NOT NULL | Name the passenger gave the place (e.g., 'Home'). |
| terminal_id | CHAR(36) | FK, NULL | Terminal the place maps to, if any. Links to Terminals. |
| address | VARCHAR(255) | NULL | Free-text address. |
| created_at | DATETIME(6) | NOT NULL, DEFAULT NOW | When the record was created. |

**Table 13. StaffProfiles table**

Identity and employment details of Dispatchers, Terminal Managers, Cashiers and administrators (replaces the former Conductors and Driver tables).

| Field Name | Data Type | Constraints | Description |
| :---- | :---- | :---- | :---- |
| user_id | CHAR(36) | PK, FK, NOT NULL | PK and FK to users. |
| first_name | VARCHAR(70) | NOT NULL | First name. |
| middle_name | VARCHAR(70) | NULL | Middle name. |
| last_name | VARCHAR(100) | NOT NULL | Last name. |
| birth_date | DATE | NULL | Date of birth. |
| gender | ENUM | NULL | Strict values: 'male', 'female', 'other', 'undisclosed'. |
| home_address | VARCHAR(255) | NULL | Residence. |
| profile_pic_url | VARCHAR(512) | NULL | Location of the profile picture. |
| cooperative_name | VARCHAR(255) | NULL | Cooperative the staff member works for (e.g., A2Z Transport Cooperative). |
| assigned_terminal_id | CHAR(36) | FK, NULL | Terminal where the staff member is based. Links to Terminals. |
| employment_status | ENUM | NOT NULL, DEFAULT 'active' | Strict values: 'active', 'suspended', 'inactive'. |
| validation_status | ENUM | NOT NULL, DEFAULT 'pending' | Strict values: 'pending', 'validated', 'rejected', 'suspended'. |
| validated_by | CHAR(36) | FK, NULL | Terminal Manager who validated the record. Links to Users. |
| validated_at | DATETIME(6) | NULL | When the record was validated. |
| import_batch_id | CHAR(36) | FK, NULL | Batch of the CSV/XLSX import that created the row; NULL if entered by hand. Links to DataTransfers. |

**Table 14. Operators table**

The van owner, who always drives. A record with no login, one van each; shown to passengers only as name, licence and plate.

| Field Name | Data Type | Constraints | Description |
| :---- | :---- | :---- | :---- |
| operator_id | CHAR(36) | PK, NOT NULL | Unique identifier (UUID) of the operator. |
| full_name | VARCHAR(255) | NOT NULL | Full name of the operator. |
| contact_number | VARCHAR(20) | UNIQUE, NOT NULL | Mobile number. |
| email | VARCHAR(255) | NULL | Contact e-mail. |
| license_number | VARCHAR(64) | UNIQUE, NOT NULL | Driver's licence number. |
| license_expiry | DATE | NOT NULL | Licence expiry date. |
| membership_status | ENUM | NOT NULL, DEFAULT 'active' | Strict values: 'active', 'suspended', 'inactive'. |
| validation_status | ENUM | NOT NULL, DEFAULT 'pending' | Strict values: 'pending', 'validated', 'rejected', 'suspended'. |
| validated_by | CHAR(36) | FK, NULL | Terminal Manager who validated the record. Links to Users. |
| validated_at | DATETIME(6) | NULL | When the record was validated. |
| import_batch_id | CHAR(36) | FK, NULL | Batch of the CSV/XLSX import that created the row; NULL if entered by hand. Links to DataTransfers. |
| former_driver_user_id | CHAR(36) | FK, UNIQUE, NULL | Account of the earlier Driver login this record replaced (migration only). Links to Users. |
| created_at | DATETIME(6) | NOT NULL, DEFAULT NOW | When the record was created. |
| updated_at | DATETIME(6) | NOT NULL, DEFAULT NOW | When the record was last changed. |

**Table 15. Vans table**

Registered UV Express vans, each belonging to exactly one operator.

| Field Name | Data Type | Constraints | Description |
| :---- | :---- | :---- | :---- |
| van_id | CHAR(36) | PK, NOT NULL | Unique identifier (UUID) of the van. |
| plate_number | VARCHAR(20) | UNIQUE, NOT NULL | LTO plate number. |
| operator_id | CHAR(36) | FK, UNIQUE, NOT NULL | Owner-driver; one van per operator. Links to Operators. |
| cpc_case_no | VARCHAR(64) | NULL | LTFRB case number of the franchise. |
| cpc_number | VARCHAR(64) | NULL | Certificate of Public Convenience number. |
| brand | VARCHAR(64) | NULL | Make of the van. |
| model | VARCHAR(64) | NULL | Model of the van. |
| color | VARCHAR(32) | NULL | Body colour. |
| seat_capacity | TINYINT | NOT NULL, DEFAULT 14 | Passenger spaces; 14 for UV Express. |
| operational_status | ENUM | NOT NULL, DEFAULT 'active' | Strict values: 'active', 'maintenance', 'inactive'. |
| registered_route_id | CHAR(36) | FK, NULL | Route the van is franchised for. Links to Routes. |
| has_cabin_camera | BOOLEAN | NOT NULL, DEFAULT 0 | Whether a camera phone is mounted in the cabin. |
| camera_installed_at | DATE | NULL | Date the camera was installed. |
| camera_device_id | VARCHAR(64) | UNIQUE, NULL | Identifier of the mounted camera device. |
| photo_front_url | VARCHAR(512) | NULL | Front photo. |
| photo_rear_url | VARCHAR(512) | NULL | Rear photo. |
| photo_left_url | VARCHAR(512) | NULL | Left-side photo. |
| photo_right_url | VARCHAR(512) | NULL | Right-side photo. |
| validation_status | ENUM | NOT NULL, DEFAULT 'pending' | Strict values: 'pending', 'validated', 'rejected', 'suspended'. |
| validated_by | CHAR(36) | FK, NULL | Terminal Manager who validated the record. Links to Users. |
| validated_at | DATETIME(6) | NULL | When the record was validated. |
| import_batch_id | CHAR(36) | FK, NULL | Batch of the CSV/XLSX import that created the row; NULL if entered by hand. Links to DataTransfers. |
| created_at | DATETIME(6) | NOT NULL, DEFAULT NOW | When the record was created. |
| updated_at | DATETIME(6) | NOT NULL, DEFAULT NOW | When the record was last changed. |
| door_layout | JSON | NULL | JSON description of where the door sits in the camera frame, set during calibration. |
| door_layout_set_at | DATETIME(6) | NULL | When the door layout was calibrated. |
| door_layout_device_id | CHAR(36) | FK, NULL | Edge device that calibrated the layout. Links to EdgeDevices. |

**Table 16. Terminals table**

Physical UV Express terminals with the coordinates used for geofenced check-in.

| Field Name | Data Type | Constraints | Description |
| :---- | :---- | :---- | :---- |
| terminal_id | CHAR(36) | PK, NOT NULL | Unique identifier (UUID) of the terminal. |
| terminal_name | VARCHAR(255) | NOT NULL | Official name of the terminal. |
| city | VARCHAR(100) | NOT NULL | City where the terminal is located. |
| location_address | VARCHAR(255) | NULL | Street address. |
| latitude | DECIMAL(8, 6) | NOT NULL | Latitude of the position (WGS84). |
| longitude | DECIMAL(9, 6) | NOT NULL | Longitude of the position (WGS84). |
| geofence_radius_m | INT | NULL | Radius of the check-in geofence in metres; NULL uses the cooperative default. |
| is_staffed | BOOLEAN | NOT NULL, DEFAULT 1 | Whether staff are present to dispatch from this terminal. |
| is_active | BOOLEAN | NOT NULL, DEFAULT 1 | Whether the terminal is in service. |
| created_at | DATETIME(6) | NOT NULL, DEFAULT NOW | When the record was created. |

**Table 17. Routes table**

Fixed LTFRB-approved routes; an ordered list of terminals held in route_stops.

| Field Name | Data Type | Constraints | Description |
| :---- | :---- | :---- | :---- |
| route_id | CHAR(36) | PK, NOT NULL | Unique identifier (UUID) of the route. |
| route_code | VARCHAR(32) | UNIQUE, NOT NULL | Short human-readable code of the route. |
| route_name | VARCHAR(255) | NOT NULL | Descriptive name (e.g., Davao–Tagum). |
| ltfrb_case_no | VARCHAR(64) | NULL | LTFRB case number of the approved route. |
| is_active | BOOLEAN | NOT NULL, DEFAULT 1 | Whether the route is offered for booking. |
| created_at | DATETIME(6) | NOT NULL, DEFAULT NOW | When the record was created. |

**Table 18. RouteStops table**

The terminals of a route in order. A stop is a terminal's position on a route; the same terminal may be a different stop on another route.

| Field Name | Data Type | Constraints | Description |
| :---- | :---- | :---- | :---- |
| route_stop_id | CHAR(36) | PK, NOT NULL | Unique identifier (UUID) of the stop. |
| route_id | CHAR(36) | FK, NOT NULL | Links to the Routes table. |
| terminal_id | CHAR(36) | FK, NOT NULL | Links to the Terminals table. |
| stop_sequence | SMALLINT | NOT NULL | Position of the stop on the route, from 1 to N. |
| offset_minutes | SMALLINT | NOT NULL, DEFAULT 0 | Minutes after departure at which the van is expected at this stop. |

**Table 19. FareMatrix table**

LTFRB-approved pairwise fares between stops of a route; not distance-based or dynamic.

| Field Name | Data Type | Constraints | Description |
| :---- | :---- | :---- | :---- |
| fare_id | CHAR(36) | PK, NOT NULL | Unique identifier (UUID) of the fare row. |
| route_id | CHAR(36) | FK, NOT NULL | Links to the Routes table. |
| from_stop_sequence | SMALLINT | NOT NULL | Boarding stop. |
| to_stop_sequence | SMALLINT | NOT NULL | Alighting stop. |
| fare_amount | DECIMAL(10, 2) | NOT NULL | Approved fare in PHP. |
| effective_from | DATE | NOT NULL | Date the fare takes effect; the latest row not after the trip date applies. |

**Table 20. Trips table**

One scheduled departure of a van on a route on a service date, with the policy values it was generated under.

| Field Name | Data Type | Constraints | Description |
| :---- | :---- | :---- | :---- |
| trip_id | CHAR(36) | PK, NOT NULL | Unique identifier (UUID) of the trip. |
| template_id | CHAR(36) | FK, NULL | Template the trip came from; NULL for a special trip. Links to ScheduleTemplates. |
| route_id | CHAR(36) | FK, NULL | Links to the Routes table. |
| service_date | DATE | NOT NULL | Date of service. |
| departure_datetime | DATETIME | NOT NULL | Scheduled departure (local time, Asia/Manila). |
| van_id | CHAR(36) | FK, NULL | Van assigned to the trip. Links to Vans. |
| dispatcher_id | CHAR(36) | FK, NULL | Dispatcher riding the van. Links to Users. |
| assigned_by | CHAR(36) | FK, NULL | Staff member who made the assignment. Links to Users. |
| assigned_at | DATETIME(6) | NULL | When the van was assigned. |
| driver_name | VARCHAR(255) | NULL | Operator's name copied onto the trip. |
| driver_license_no | VARCHAR(64) | NULL | Operator's licence copied onto the trip. |
| van_plate_number | VARCHAR(20) | NULL | Plate copied onto the trip. |
| trip_label | VARCHAR(64) | NULL | Optional label. |
| is_special_trip | BOOLEAN | NOT NULL, DEFAULT 0 | True for a chartered trip. |
| seat_capacity | TINYINT | NOT NULL, DEFAULT 14 | Capacity snapshotted at generation; 14. |
| advance_booking_seat_cap | TINYINT | NOT NULL, DEFAULT 10 | Spaces open to advance booking, snapshotted from policy at generation. |
| status | ENUM | NOT NULL, DEFAULT 'scheduled' | Strict values: 'scheduled', 'boarding', 'departed', 'completed', 'cancelled'. |
| start_mode | ENUM | NULL | How the trip was started: 'manual', 'auto_assigned', 'auto_detected'. |
| started_by | CHAR(36) | FK, NULL | Staff member who started the trip. Links to Users. |
| started_at | DATETIME(6) | NULL | When the trip was started. |
| start_review_status | ENUM | NOT NULL, DEFAULT 'not_required' | Strict values: 'not_required', 'pending', 'reviewed'. |
| start_reviewed_by | CHAR(36) | FK, NULL | Terminal Manager who reviewed an automatic start. Links to Users. |
| start_reviewed_at | DATETIME(6) | NULL | When the start was reviewed. |
| audit_status | ENUM | NOT NULL, DEFAULT 'audited' | Strict values: 'audited', 'unaudited'. Unaudited means no phone reported; never counted as zero. |
| payment_status | ENUM | NOT NULL, DEFAULT 'unpaid' | Fees status: 'unpaid', 'paid', 'left_unpaid', 'overridden'. |
| list_locked_at | DATETIME(6) | NULL | When the passenger list was locked at departure. |
| crew_aboard | TINYINT | NOT NULL, DEFAULT 0 | Number of crew aboard besides passengers. |
| payment_override_by | CHAR(36) | FK, NULL | Manager who overrode the fee block. Links to Users. |
| payment_override_at | DATETIME(6) | NULL | When the override was made. |
| payment_override_note | VARCHAR(255) | NULL | Reason for the override. |
| unaudited_at | DATETIME(6) | NULL | When the trip was marked Unaudited. |
| unaudited_reason | ENUM | NULL | Strict values: 'no_phone', 'silent_at_start', 'lost_en_route', 'lens_blocked'. |
| cancellation_reason | VARCHAR(255) | NULL | Why the trip was cancelled. |
| departed_at | DATETIME(6) | NULL | Actual departure time. |
| departure_source | ENUM | NULL | How departure was detected: 'dispatcher', 'staff', 'gps'. |
| completed_at | DATETIME(6) | NULL | When the trip ended. |
| changed_by | CHAR(36) | FK, NULL | Staff member who last changed the departure. Links to Users. |
| changed_at | DATETIME(6) | NULL | When the departure was changed. |
| change_note | VARCHAR(255) | NULL | Reason for the change. |
| created_at | DATETIME(6) | NOT NULL, DEFAULT NOW | When the record was created. |
| updated_at | DATETIME(6) | NOT NULL, DEFAULT NOW | When the record was last changed. |

**Table 21. SeatInventory table**

One row per space per leg of a trip. Enforces segment capacity: a space cannot be booked twice on any leg. seat_number is an internal slot counter, never shown to a passenger.

| Field Name | Data Type | Constraints | Description |
| :---- | :---- | :---- | :---- |
| seat_inventory_id | BIGINT | PK, NOT NULL, AUTO_INCREMENT | Auto-incrementing primary key. |
| trip_id | CHAR(36) | FK, NOT NULL | Links to the Trips table. |
| seat_number | TINYINT | NOT NULL | Internal slot counter, 1..14. |
| leg_sequence | SMALLINT | NOT NULL | Leg the row covers. |
| status | ENUM | NOT NULL, DEFAULT 'available' | Strict values: 'available', 'held', 'booked', 'blocked'. |
| booking_id | CHAR(36) | FK, NULL | Booking occupying the slot; NULL if free. Links to Bookings. |
| updated_at | DATETIME(6) | NOT NULL, DEFAULT NOW | When the record was last changed. |

**Table 22. Bookings table**

Seat reservations and cash-passenger records. A booking is paid only when the Dispatcher marks it so; the system moves no money.

| Field Name | Data Type | Constraints | Description |
| :---- | :---- | :---- | :---- |
| booking_id | CHAR(36) | PK, NOT NULL | Unique identifier (UUID) of the booking. |
| booking_code | VARCHAR(32) | UNIQUE, NOT NULL | Short code the passenger shows the Dispatcher. |
| trip_id | CHAR(36) | FK, NOT NULL | Links to the Trips table. |
| passenger_user_id | CHAR(36) | FK, NULL | Passenger who booked; NULL for a walk-up. Links to Users. |
| walkin_name | VARCHAR(150) | NULL | Name of a walk-up passenger. |
| walkin_phone | VARCHAR(20) | NULL | Phone of a walk-up passenger. |
| walkin_wants_receipt | BOOLEAN | NOT NULL, DEFAULT 0 | Whether the walk-up asked for a receipt. |
| booking_type | ENUM | NOT NULL | Strict values: 'app', 'walk_in', 'driver_issued'. |
| logged_by | CHAR(36) | FK, NULL | Dispatcher who listed a walk-up. Links to Users. |
| booked_for_other | BOOLEAN | NOT NULL, DEFAULT 0 | True if booked for another person. |
| is_home_pickup_seat | BOOLEAN | NOT NULL, DEFAULT 0 | True for the space of an assisted home pickup. |
| client_request_id | VARCHAR(64) | NULL | Idempotency key from the app; a retry returns the same booking. |
| boarding_stop_sequence | SMALLINT | NOT NULL | Stop where the passenger boards. |
| alighting_stop_sequence | SMALLINT | NOT NULL | Stop where the passenger alights. |
| seat_number | TINYINT | NOT NULL | Internal slot counter, 1..14. |
| fare_amount | DECIMAL(10, 2) | NOT NULL | Fare locked in at booking time. |
| payment_status | ENUM | NOT NULL, DEFAULT 'unpaid' | Strict values: 'unpaid', 'paid'. |
| paid_at | DATETIME(6) | NULL | When the Dispatcher marked the seat Paid. |
| paid_by | CHAR(36) | FK, NULL | Dispatcher who marked it Paid. Links to Users. |
| status | ENUM | NOT NULL, DEFAULT 'pending' | Strict values: 'pending', 'confirmed', 'checked_in', 'boarded', 'completed', 'cancelled', 'no_show'. |
| booked_at | DATETIME(6) | NOT NULL, DEFAULT NOW | When the reservation was made. |
| cancelled_at | DATETIME(6) | NULL | When it was cancelled. |
| cancelled_by | CHAR(36) | FK, NULL | User who cancelled; NULL for an automatic release. Links to Users. |
| cancel_reason | ENUM | NULL | Strict values: 'passenger', 'passenger_asked_dispatcher', 'forgot_to_cancel', 'auto_release'. |
| created_at | DATETIME(6) | NOT NULL, DEFAULT NOW | When the record was created. |
| updated_at | DATETIME(6) | NOT NULL, DEFAULT NOW | When the record was last changed. |

**Table 23. CheckIns table**

Geofenced check-in attempts of passengers at the terminal. A check-in shows where a phone is; it does not pay a seat.

| Field Name | Data Type | Constraints | Description |
| :---- | :---- | :---- | :---- |
| check_in_id | CHAR(36) | PK, NOT NULL | Unique identifier (UUID) of the check-in. |
| booking_id | CHAR(36) | FK, NOT NULL | Links to the Bookings table. |
| terminal_id | CHAR(36) | FK, NOT NULL | Terminal checked in at. Links to Terminals. |
| latitude | DECIMAL(8, 6) | NOT NULL | Phone's latitude. |
| longitude | DECIMAL(9, 6) | NOT NULL | Phone's longitude. |
| gps_accuracy_m | DECIMAL(6, 2) | NULL | Reported GPS accuracy, in metres. |
| distance_m | DECIMAL(10, 2) | NOT NULL | Distance from the terminal in metres. |
| geofence_radius_m | INT | NOT NULL | Radius applied at the time. |
| is_within_geofence | BOOLEAN | NOT NULL | Whether the phone was inside the geofence. |
| is_within_window | BOOLEAN | NOT NULL | Whether the attempt fell inside the check-in time window. |
| rejection_reason | VARCHAR(255) | NULL | Why the attempt was rejected. |
| checked_in_at | DATETIME(6) | NOT NULL, DEFAULT NOW | Time of the attempt. |
| undone_at | DATETIME(6) | NULL | When the Dispatcher undid the check-in. |

**Table 24. Notifications table**

In-app and push notifications sent to users.

| Field Name | Data Type | Constraints | Description |
| :---- | :---- | :---- | :---- |
| notification_id | CHAR(36) | PK, NOT NULL | Unique identifier (UUID) of the notification. |
| user_id | CHAR(36) | FK, NOT NULL | Recipient. Links to Users. |
| audience | ENUM | NOT NULL | Strict values: 'passenger', 'dispatcher', 'terminal_manager', 'cashier'. |
| type | ENUM | NOT NULL | Kind of notification (trip_update, departure_reminder, sos_alert, paid_after_release, and others). |
| title | VARCHAR(100) | NOT NULL | Short heading. |
| message | VARCHAR(500) | NOT NULL | Body text. |
| related_entity_type | VARCHAR(32) | NULL | Kind of record the notification refers to. |
| related_entity_id | CHAR(36) | NULL | Identifier of that record. |
| is_read | BOOLEAN | NOT NULL, DEFAULT 0 | Whether the user has opened it. |
| fcm_message_id | VARCHAR(128) | NULL | Push provider message id. |
| delivery_status | ENUM | NOT NULL, DEFAULT 'queued' | Strict values: 'queued', 'sent', 'failed'. |
| created_at | DATETIME(6) | NOT NULL, DEFAULT NOW | When the record was created. |

**Table 25. TripLocationPings table**

Live GPS positions of vans, used for the live map, ETA and driving flags.

| Field Name | Data Type | Constraints | Description |
| :---- | :---- | :---- | :---- |
| ping_id | BIGINT | PK, NOT NULL, AUTO_INCREMENT | Auto-incrementing primary key. |
| trip_id | CHAR(36) | FK, NULL | Links to the Trips table. |
| van_id | CHAR(36) | FK, NULL | Links to the Vans table. |
| latitude | DECIMAL(8, 6) | NOT NULL | Latitude of the position (WGS84). |
| longitude | DECIMAL(9, 6) | NOT NULL | Longitude of the position (WGS84). |
| accuracy_m | DECIMAL(6, 2) | NULL | Reported GPS accuracy, in metres. |
| speed_kph | DECIMAL(6, 2) | NULL | Speed in km/h. |
| heading_deg | DECIMAL(5, 2) | NULL | Direction of travel in degrees. |
| distance_from_start_m | DECIMAL(10, 2) | NULL | Distance along the route from the start, in metres. |
| stretch_no | SMALLINT | NULL | Stretch the van was on. |
| nearest_stop_sequence | SMALLINT | NULL | Nearest stop. |
| distance_to_stop_m | DECIMAL(10, 2) | NULL | Distance to that stop in metres. |
| recorded_at | DATETIME(6) | NOT NULL | Time on the phone. |
| received_at | DATETIME(6) | NOT NULL, DEFAULT NOW | Time the server received it. |

**Table 26. Yolov8AuditLogs table**

Headcount audits comparing the camera count with the manifest.

| Field Name | Data Type | Constraints | Description |
| :---- | :---- | :---- | :---- |
| audit_id | CHAR(36) | PK, NOT NULL | Unique identifier (UUID) of the audit. |
| trip_id | CHAR(36) | FK, NOT NULL | Links to the Trips table. |
| leg_sequence | SMALLINT | NULL | Leg audited. |
| triggered_by_user_id | CHAR(36) | FK, NULL | User who triggered it. Links to Users. |
| trigger_type | ENUM | NOT NULL, DEFAULT 'manual' | Strict values: 'manual', 'door_close', 'gps_node', 'scheduled'. |
| visual_count | SMALLINT | NOT NULL | Passengers counted by YOLOv8. |
| booked_count | SMALLINT | NOT NULL | Passengers on the manifest. |
| variance | SMALLINT | NOT NULL | visual_count minus booked_count. |
| model_version | VARCHAR(32) | NULL | YOLOv8 model used. |
| inference_ms | INT | NULL | Inference time in milliseconds. |
| confidence_avg | DECIMAL(4, 3) | NULL | Mean detection confidence. |
| snapshot_url | VARCHAR(512) | NULL | Stored cabin snapshot taken at the moment of the event. |
| resolution_status | ENUM | NOT NULL, DEFAULT 'pending' | Strict values: 'reconciled', 'pending', 'resolved', 'ignored', 'failed'. |
| resolved_by_user_id | CHAR(36) | FK, NULL | User who resolved the variance. Links to Users. |
| resolved_at | DATETIME(6) | NULL | When resolved. |
| resolution_notes | VARCHAR(512) | NULL | Explanation. |
| captured_at | DATETIME(6) | NOT NULL, DEFAULT NOW | When the frame was captured. |

**Table 27. Remittances table**

One statement per van per service day: income by group, the 15% A2Z charges, the terminal fees and the operator's share.

| Field Name | Data Type | Constraints | Description |
| :---- | :---- | :---- | :---- |
| remittance_id | CHAR(36) | PK, NOT NULL | Unique identifier (UUID) of the statement. |
| operator_id | CHAR(36) | FK, NOT NULL | Operator the statement is for. Links to Operators. |
| van_id | CHAR(36) | FK, NOT NULL | Van the statement is for. Links to Vans. |
| service_date | DATE | NOT NULL | Day the statement covers. |
| booked_income | DECIMAL(12, 2) | NOT NULL, DEFAULT 0.00 | Cash from Booked (B) passengers. |
| walk_up_income | DECIMAL(12, 2) | NOT NULL, DEFAULT 0.00 | Cash from Walk-up (W) passengers. |
| rate_pct | DECIMAL(5, 2) | NOT NULL | A2Z charge rate (15%) applied. |
| remittance_owed | DECIMAL(12, 2) | NOT NULL, DEFAULT 0.00 | The 15% A2Z charges owed. |
| held_share | DECIMAL(12, 2) | NOT NULL, DEFAULT 0.00 | Share held back pending a dispute. |
| dcott_ticket_fee | DECIMAL(10, 2) | NOT NULL, DEFAULT 0.00 | DCOTT ticket per trip (PHP 75). |
| dcott_fees | DECIMAL(10, 2) | NOT NULL, DEFAULT 0.00 | Total of DCOTT tickets for the day. |
| parking_fee | DECIMAL(10, 2) | NOT NULL, DEFAULT 0.00 | Parking per van per service day (PHP 50). |
| terminal_fees_owed | DECIMAL(12, 2) | NOT NULL, DEFAULT 0.00 | Remittance, DCOTT and parking owed together. |
| operator_share_owed | DECIMAL(12, 2) | NOT NULL, DEFAULT 0.00 | Cash left for the operator. |
| operator_share_given | DECIMAL(12, 2) | NOT NULL, DEFAULT 0.00 | Amount handed to the operator. |
| operator_share_given_at | DATETIME(6) | NULL | When it was handed over. |
| operator_share_recorded_by | CHAR(36) | FK, NULL | Cashier who recorded the hand-over. Links to Users. |
| status | ENUM | NOT NULL, DEFAULT 'open' | Strict values: 'open', 'settled'. |
| settled_amount | DECIMAL(12, 2) | NOT NULL, DEFAULT 0.00 | Amount settled. |
| settled_at | DATETIME(6) | NULL | When settled. |
| settlement_ref | VARCHAR(255) | NULL | Receipt or reference of the settlement. |
| recorded_by | CHAR(36) | FK, NULL | Cashier who recorded the fees. Links to Users. |
| handed_over_by | CHAR(36) | FK, NULL | Dispatcher who handed the cash over. Links to Users. |
| created_at | DATETIME(6) | NOT NULL, DEFAULT NOW | When the record was created. |
| updated_at | DATETIME(6) | NOT NULL, DEFAULT NOW | When the record was last changed. |

**Composite uniqueness rules**

| Table | Columns that must be unique together | Purpose |
| :---- | :---- | :---- |
| Bookings | trip_id, client_request_id | A retried request cannot create a second booking |
| FareMatrix | route_id, from_stop_sequence, to_stop_sequence, effective_from | One fare per stop pair per effective date |
| Remittances | van_id, service_date | One statement per van per service day |
| RouteStops | route_id, stop_sequence | A stop number is used once on a route |
| RouteStops | route_id, terminal_id | A terminal appears once on a route |
| SeatInventory | trip_id, seat_number, leg_sequence | A space cannot be booked twice on the same leg (segment capacity) |
| Terminals | terminal_name, city | No duplicate terminal in a city |
| Trips | template_id, service_date | One trip per template per service date |
