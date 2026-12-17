import '../../core/network/api_client.dart';

class RouteSummary {
  const RouteSummary({
    required this.routeId,
    required this.routeCode,
    required this.routeName,
    required this.isActive,
    required this.stopCount,
    this.ltfrbCaseNo,
    this.stops = const [],
  });

  final String routeId;
  final String routeCode;
  final String routeName;
  final bool isActive;
  final int stopCount;
  final String? ltfrbCaseNo;
  /// In order; stop 1 is where every passenger boards.
  final List<RouteStop> stops;

  factory RouteSummary.fromJson(Map<String, dynamic> json) => RouteSummary(
        routeId: json['route_id'] as String,
        routeCode: json['route_code'] as String,
        routeName: json['route_name'] as String,
        isActive: json['is_active'] as bool,
        stopCount: json['stop_count'] as int,
        ltfrbCaseNo: json['ltfrb_case_no'] as String?,
        stops: [
          for (final s in json['stops'] as List? ?? const [])
            RouteStop.fromJson(s as Map<String, dynamic>)
        ],
      );
}

class RouteStop {
  const RouteStop({
    required this.sequence,
    required this.terminalId,
    required this.name,
    required this.offsetMinutes,
  });

  final int sequence;
  final String terminalId;
  final String name;
  /// Minutes after departure from stop 1.
  final int offsetMinutes;

  factory RouteStop.fromJson(Map<String, dynamic> j) => RouteStop(
        sequence: j['stop_sequence'] as int,
        terminalId: j['terminal_id'] as String,
        name: j['terminal_name'] as String,
        offsetMinutes: j['offset_minutes'] as int,
      );
}

/// What a Dispatcher picker holds when none is free: the camera stands in
/// and the Cashier takes the cash (A2Z's interview, 17 Dec 2026). Not a
/// person's id; the repository sends it as `camera_only`.
const cameraOnlyId = 'camera-only';
const cameraOnlyLabel = 'Camera only (no Dispatcher)';

/// One trip on the office's trip board (GET /config/trips): live status,
/// crew and passenger counts -- what each Dispatcher sees, all at once.
class TripBoardEntry {
  const TripBoardEntry({
    required this.tripId,
    required this.tripLabel,
    required this.routeName,
    required this.departureDatetime,
    required this.status,
    required this.departedAt,
    required this.vanId,
    required this.dispatcherId,
    required this.plateNumber,
    required this.operatorName,
    required this.dispatcherName,
    required this.assignedByName,
    required this.startOpensAt,
    required this.startMode,
    required this.startedByName,
    required this.startedAt,
    required this.startReviewStatus,
    required this.auditStatus,
    required this.unauditedReason,
    required this.departureSource,
    required this.changeNote,
    this.overrideByName,
    this.overrideAt,
    this.overrideNote,
    this.fullVanShare,
    this.loadingOpensAt,
    this.paid = 0,
    this.cameraOnly = false,
    required this.paymentStatus,
    required this.seatCapacity,
    required this.booked,
    required this.checkedIn,
    required this.boarded,
    required this.noShow,
    this.doorAboard,
    this.phoneLastReportAt,
    this.phoneBatteryPct,
    this.phoneSilent,
  });

  final String tripId;
  final String? tripLabel;
  final String routeName;
  final DateTime departureDatetime;
  final String status;
  final DateTime? departedAt;
  final String? vanId;
  final String? dispatcherId;
  final String? plateNumber;
  /// The van's owner, who drives it. A name beside the plate, never a user.
  final String? operatorName;
  final String? dispatcherName;

  /// No Dispatcher: the camera watches the van, the Cashier takes the cash.
  final bool cameraOnly;

  /// What the Dispatcher picker shows as chosen: a person, the camera
  /// only, or nothing yet.
  String? get dispatcherChoice => cameraOnly ? cameraOnlyId : dispatcherId;

  // The lifecycle (rev 468, brief 4): assignment at the van's turn, the
  // start (by a person, or by the system and then held for review), the
  // phone's audit state, and the Terminal Manager's last change.
  final String? assignedByName;
  final DateTime startOpensAt;
  final String? startMode; // manual | auto_assigned | auto_detected
  final String? startedByName;
  final DateTime? startedAt;
  final String startReviewStatus; // not_required | pending | reviewed
  final String auditStatus; // audited | unaudited
  final String? unauditedReason;
  final String? departureSource; // confirmed | detected
  final String? changeNote;
  /// The terminal fees (brief 2.1: A2Z's 15 %, the DCOTT ticket, the
  /// day's parking): unpaid | paid | overridden | left_unpaid.
  final String paymentStatus;
  /// The Terminal Manager's override: kept after the fees are paid, so a
  /// paid trip still says it was let go first, by whom and why (30 Nov).
  final String? overrideByName;
  final DateTime? overrideAt;
  final String? overrideNote;
  /// On a full-van statement, the trip's fixed 15 %: seat capacity x the
  /// full-route fare (1 Dec 2026). Null under the per-fare rule.
  final double? fullVanShare;
  bool get wasOverridden => overrideAt != null;

  /// The waiting limit (17 Dec 2026): loading opens 2 h 30 before the trip
  /// time, when the van must leave. Null on a rental.
  final DateTime? loadingOpensAt;

  /// Seats marked Paid: once all are, the van may leave early.
  final int paid;

  /// Where a van still at the terminal stands in its wait; null before its
  /// loading opens, without a van, once it has left, or on a rental.
  WaitState? wait(DateTime now) {
    if (loadingOpensAt == null || vanId == null || (status != 'scheduled' && status != 'boarding')) return null;
    if (!now.isBefore(departureDatetime)) return WaitState.mustLeave;
    if (now.isBefore(loadingOpensAt!)) return null;
    return paid >= seatCapacity ? WaitState.full : WaitState.loading;
  }

  bool get isAssigned => vanId != null && dispatcherChoice != null;
  bool get awaitsReview => startReviewStatus == 'pending';
  final int seatCapacity;
  final int booked;
  final int checkedIn;
  final int boarded;
  final int noShow;
  /// The camera's door count aboard; null when the phone counted nothing.
  final int? doorAboard;
  /// The phone out with the van (Trip Monitoring, brief 9); `phoneSilent`
  /// is null when no phone is checked out with it.
  final DateTime? phoneLastReportAt;
  final int? phoneBatteryPct;
  final bool? phoneSilent;

  factory TripBoardEntry.fromJson(Map<String, dynamic> j) => TripBoardEntry(
        tripId: j['trip_id'] as String,
        tripLabel: j['trip_label'] as String?,
        routeName: j['route_name'] as String,
        departureDatetime: DateTime.parse(j['departure_datetime'] as String),
        status: j['status'] as String,
        departedAt: j['departed_at'] == null ? null : DateTime.parse(j['departed_at'] as String),
        vanId: j['van_id'] as String?,
        dispatcherId: j['dispatcher_id'] as String?,
        plateNumber: j['plate_number'] as String?,
        operatorName: j['operator_name'] as String?,
        dispatcherName: j['dispatcher_name'] as String?,
        cameraOnly: j['camera_only'] as bool? ?? false,
        assignedByName: j['assigned_by_name'] as String?,
        startOpensAt: DateTime.parse(j['start_opens_at'] as String),
        startMode: j['start_mode'] as String?,
        startedByName: j['started_by_name'] as String?,
        startedAt: j['started_at'] == null ? null : DateTime.parse(j['started_at'] as String),
        startReviewStatus: j['start_review_status'] as String,
        auditStatus: j['audit_status'] as String,
        unauditedReason: j['unaudited_reason'] as String?,
        departureSource: j['departure_source'] as String?,
        changeNote: j['change_note'] as String?,
        paymentStatus: j['payment_status'] as String,
        overrideByName: j['override_by_name'] as String?,
        overrideAt: j['override_at'] == null ? null : DateTime.parse(j['override_at'] as String),
        overrideNote: j['override_note'] as String?,
        fullVanShare: j['full_van_share'] == null ? null : double.parse(j['full_van_share'].toString()),
        loadingOpensAt:
            j['loading_opens_at'] == null ? null : DateTime.parse(j['loading_opens_at'] as String),
        paid: j['paid'] as int? ?? 0,
        seatCapacity: j['seat_capacity'] as int,
        booked: j['booked'] as int,
        checkedIn: j['checked_in'] as int,
        boarded: j['boarded'] as int,
        noShow: j['no_show'] as int,
        doorAboard: j['door_aboard'] as int?,
        phoneLastReportAt:
            j['phone_last_report_at'] == null ? null : DateTime.parse(j['phone_last_report_at'] as String),
        phoneBatteryPct: j['phone_battery_pct'] as int?,
        phoneSilent: j['phone_silent'] as bool?,
      );
}

enum WaitState { loading, full, mustLeave }

/// The Dispatcher's manifest (GET /trips/{id}/manifest), read by the office.
/// Same endpoint, same fields, so the two screens cannot disagree.
class TripManifest {
  const TripManifest({
    required this.status,
    required this.boarded,
    required this.checkedIn,
    required this.awaiting,
    required this.unpaid,
    required this.passengers,
  });

  final String status;
  final int boarded;
  final int checkedIn;
  final int awaiting;
  final int unpaid;
  final List<ManifestPassenger> passengers;

  factory TripManifest.fromJson(Map<String, dynamic> j) => TripManifest(
        status: j['status'] as String,
        boarded: j['boarded'] as int,
        checkedIn: j['checked_in'] as int,
        awaiting: j['awaiting'] as int,
        unpaid: j['unpaid'] as int,
        passengers: (j['passengers'] as List)
            .map((e) => ManifestPassenger.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class ManifestPassenger {
  const ManifestPassenger({
    required this.bookingCode,
    required this.name,
    required this.boardingStop,
    required this.alightingStop,
    required this.bookingType,
    required this.status,
    required this.paymentStatus,
    required this.fareAmount,
  });

  final String bookingCode;
  final String? name;
  final int boardingStop;
  final int alightingStop;
  final String bookingType;
  final String status;
  /// 'unpaid' until the Dispatcher marks the seat Paid (brief rev 721).
  final String paymentStatus;
  final String fareAmount;

  bool get isPaid => paymentStatus == 'paid';

  factory ManifestPassenger.fromJson(Map<String, dynamic> j) => ManifestPassenger(
        bookingCode: j['booking_code'] as String,
        name: j['name'] as String?,
        boardingStop: j['boarding_stop'] as int,
        alightingStop: j['alighting_stop'] as int,
        bookingType: j['booking_type'] as String,
        status: j['status'] as String,
        paymentStatus: j['payment_status'] as String? ?? 'unpaid',
        fareAmount: j['fare_amount'].toString(),
      );
}

/// A seat as the counter sees it (`GET /bookings/trip/{id}/seats`).
class CounterSeat {
  const CounterSeat({
    required this.bookingId,
    required this.bookingCode,
    required this.name,
    required this.alightingStop,
    required this.fare,
    required this.walkIn,
    required this.status,
    required this.paid,
  });

  final String bookingId;
  final String bookingCode;
  final String? name;
  final int alightingStop;
  final double fare;
  final bool walkIn;
  final String status;
  final bool paid;

  /// Pressed "I'm here to pay" at the terminal and has not paid yet.
  bool get hereToPay => !paid && status == 'checked_in';

  /// A walk-in is aboard from the moment it is listed, so it stays.
  bool get canCancel => status == 'confirmed' || status == 'checked_in';

  factory CounterSeat.fromJson(Map<String, dynamic> j) => CounterSeat(
        bookingId: j['booking_id'] as String,
        bookingCode: j['booking_code'] as String,
        name: j['passenger_name'] as String?,
        alightingStop: j['alighting_stop'] as int,
        fare: double.parse(j['fare_amount'].toString()),
        walkIn: j['booking_type'] != 'app',
        status: j['status'] as String,
        paid: j['payment_status'] == 'paid',
      );
}

/// The camera's count against the list (`GET /trips/{id}/door-check`).
class DoorCheck {
  const DoorCheck({required this.aboard, required this.listed, required this.excess, required this.pending});

  /// Null when the camera has counted nothing it can stand by.
  final int? aboard;
  final int listed;

  /// More aboard than listed, less those with a reason.
  final int excess;

  /// Boardings not on the list and not answered for yet: (event, when).
  final List<(String, DateTime)> pending;

  factory DoorCheck.fromJson(Map<String, dynamic> j) => DoorCheck(
        aboard: j['aboard'] as int?,
        listed: j['listed'] as int,
        excess: j['excess'] as int,
        pending: [
          for (final u in (j['unlisted'] as List).cast<Map<String, dynamic>>())
            if (u['resolution_status'] == 'pending')
              (u['event_id'] as String, DateTime.parse(u['event_at'] as String))
        ],
      );
}

class TripStop {
  const TripStop({required this.sequence, required this.name});
  final int sequence;
  final String name;

  factory TripStop.fromJson(Map<String, dynamic> j) => TripStop(
        sequence: j['stop_sequence'] as int,
        name: j['terminal_name'] as String,
      );
}

class DispatchRepository {
  DispatchRepository(this._api);
  final ApiClient _api;

  Future<List<RouteSummary>> listRoutes() async {
    final json = await _api.get('/config/routes');
    return (json as List)
        .map((e) => RouteSummary.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Every trip on [day] with its live status. Defaults server-side to today.
  Future<List<TripBoardEntry>> tripBoard(DateTime day) async {
    final iso = '${day.year.toString().padLeft(4, '0')}-'
        '${day.month.toString().padLeft(2, '0')}-'
        '${day.day.toString().padLeft(2, '0')}';
    final json = await _api.get('/config/trips', query: {'date': iso});
    return (json as List)
        .map((e) => TripBoardEntry.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// The trip's stops in order. Leg k runs from stop k to stop k+1.
  Future<List<TripStop>> tripStops(String tripId) async {
    final json = await _api.get('/trips/$tripId/stops');
    return (json as List)
        .map((e) => TripStop.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<TripManifest> manifest(String tripId) async {
    final json = await _api.get('/trips/$tripId/manifest');
    return TripManifest.fromJson(json as Map<String, dynamic>);
  }

  // ---------------------------------------------------------- lifecycle
  // The office assigns, starts and departs; the Terminal Manager alone
  // reviews an automatic start, changes a started trip's van or voids it.

  /// A trip posted for passengers (11 Nov, Trips → Post): a one-off
  /// departure on the route, bookable at once. The van and Dispatcher may
  /// come now or at the van's turn. The server refuses a time already past.
  Future<void> postTrip({required String routeId, required DateTime departure, String? vanId, String? dispatcherId}) =>
      _api.post('/config/trips/special', body: {
        'route_id': routeId,
        // Local wall time, no zone: the server reads naive times as Manila.
        'departure_datetime': departure.toIso8601String(),
        if (vanId != null) 'van_id': vanId,
        ..._dispatcher(dispatcherId),
      });

  /// The whole assignment: what is null is cleared, so a caller changing
  /// one passes the trip's other (`TripActions.assign`). [dispatcherId]
  /// may be [cameraOnlyId].
  Future<void> assign(String tripId, {required String? vanId, required String? dispatcherId}) =>
      _api.put('/trips/$tripId/assignment', body: {'van_id': vanId, ..._dispatcher(dispatcherId)});

  static Map<String, dynamic> _dispatcher(String? choice) => choice == cameraOnlyId
      ? {'camera_only': true}
      : {if (choice != null) 'dispatcher_id': choice};

  /// Starts the trip. Returns the warnings for the person who started it:
  /// an expired licence, no phone with the van. A start is never refused
  /// for them.
  Future<List<String>> start(String tripId, {String? vanId}) async {
    final json = await _api.post('/trips/$tripId/start',
        body: {if (vanId != null) 'van_id': vanId});
    return ((json as Map<String, dynamic>)['warnings'] as List).cast<String>();
  }

  Future<void> depart(String tripId) => _api.post('/trips/$tripId/depart');

  /// The trip is over. The Dispatcher's tap, or the office's on a trip
  /// that has none.
  Future<void> arrive(String tripId) => _api.post('/trips/$tripId/arrive');

  // ------------------------------------------------------- the counter
  // On a camera-only trip the Cashier does at the counter what a
  // Dispatcher does at the van: the same endpoints, which refuse the
  // Cashier on any other trip.

  /// The trip's seats, unpaid first; cancelled ones are not on it.
  Future<List<CounterSeat>> seats(String tripId) async => [
        for (final s in await _api.get('/bookings/trip/$tripId/seats') as List)
          CounterSeat.fromJson(s as Map<String, dynamic>)
      ];

  Future<void> markPaid(String bookingId) => _api.post('/bookings/$bookingId/mark-paid', body: {});

  /// A paid seat is cancelled because its passenger asked, and the cash is
  /// handed back; an unpaid one because nobody came for it.
  Future<void> cancelSeat(CounterSeat seat) => _api.post('/bookings/${seat.bookingId}/dispatcher-cancel',
      body: {'reason': seat.paid ? 'passenger_asked_dispatcher' : 'forgot_to_cancel'});

  /// Lists a cash passenger. The server sets the fare; [forEventId] is the
  /// unlisted boarding this person was.
  Future<void> addWalkIn(String tripId, {required int alightingStop, String? name, String? forEventId}) =>
      _api.post('/bookings/walk-in', body: {
        'trip_id': tripId,
        'boarding_stop': 1,
        'alighting_stop': alightingStop,
        if (name != null && name.isNotEmpty) 'name': name,
        if (forEventId != null) 'for_event_id': forEventId,
      });

  /// The fare from the starting terminal to each stop, to show before the
  /// cash is taken. A preview: the server charges its own.
  Future<Map<int, double>> faresFromStart(String tripId) async => {
        for (final f in (await _api.get('/trips/$tripId/fares') as List).cast<Map<String, dynamic>>())
          if (f['from_stop_sequence'] == 1)
            f['to_stop_sequence'] as int: double.parse(f['fare_amount'].toString())
      };

  Future<DoorCheck> doorCheck(String tripId) async =>
      DoorCheck.fromJson(await _api.get('/trips/$tripId/door-check') as Map<String, dynamic>);

  Future<void> explainBoarding(String eventId, String note) =>
      _api.post('/door-events/$eventId/explain', body: {'note': note});

  Future<void> reviewStart(String tripId, {String? vanId, String? note}) =>
      _api.post('/trips/$tripId/start-review', body: {
        if (vanId != null) 'van_id': vanId,
        if (note != null && note.isNotEmpty) 'note': note,
      });

  Future<void> changeVan(String tripId, {required String vanId, required String reason}) =>
      _api.post('/trips/$tripId/change-van', body: {'van_id': vanId, 'reason': reason});

  Future<void> voidTrip(String tripId, {required String reason}) =>
      _api.post('/trips/$tripId/void', body: {'reason': reason});

  // ------------------------------------------------------ terminal fees
  // The Cashier records the terminal fees the Dispatcher hands over (15 %,
  // the ₱75 DCOTT ticket, the day's ₱50 parking when unpaid) with the
  // operator's share; Start waits for the fees, not the share (brief 2.1).
  // The Terminal Manager may lift the block, with a reason, but records
  // no payment.

  /// The share does not carry the trip's status; the board's is passed in.
  Future<TripShare> share(String tripId, {required String tripStatus}) async => TripShare.fromJson(
        await _api.get('/trips/$tripId/share') as Map<String, dynamic>,
        beforeDeparture: tripStatus == 'scheduled' || tripStatus == 'boarding',
      );

  /// Before departure the payment is the trip's; after, it goes on the
  /// van's statement, where a trip that left unpaid is still owed.
  Future<void> recordPayment(TripShare share,
      {required String amount, String? reference, String? operatorShare, String? handedOverBy}) {
    final body = {
      'amount': amount,
      if (reference != null && reference.isNotEmpty) 'reference': reference,
      if (handedOverBy != null) 'handed_over_by': handedOverBy,
      if (operatorShare != null && operatorShare.isNotEmpty) 'operator_share': operatorShare,
    };
    return share.beforeDeparture
        ? _api.post('/trips/${share.tripId}/payment', body: body)
        : _api.post('/statements/${share.remittanceId}/payments', body: body);
  }

  Future<void> overridePayment(String tripId, {required String note}) =>
      _api.post('/trips/$tripId/payment-override', body: {'note': note});
}

/// A trip's terminal fees (GET /trips/{id}/share). `amountDue` is the
/// van's undisputed balance for the day: this trip's 15 % and DCOTT
/// ticket, the day's parking if unpaid, and anything the van still owes,
/// which is what the Cashier should receive now. The operator's share is
/// the van's for the day, owed and recorded so far.
class TripShare {
  const TripShare({
    required this.tripId,
    required this.paymentStatus,
    required this.remittanceId,
    required this.amountDue,
    required this.disputed,
    required this.operatorShareOwed,
    required this.operatorShareGiven,
    required this.operatorShareHeld,
    required this.operatorShareOver,
    required this.lines,
    required this.beforeDeparture,
    this.fullVanShare,
    this.fullRouteFare,
    this.seatCapacity = 14,
  });

  final String tripId;
  final String paymentStatus;
  final String? remittanceId;
  final double amountDue;
  final double disputed;
  final double operatorShareOwed;
  final double operatorShareGiven;
  /// What the operator holds: given less handed back (038).
  final double operatorShareHeld;
  /// Held over the share owed, to come back from the operator.
  final double operatorShareOver;
  final List<ShareLine> lines;
  final bool beforeDeparture;
  /// The trip's fixed 15 % on a full-van statement, and what it is made
  /// of; null under the per-fare rule (1 Dec 2026).
  final double? fullVanShare;
  final double? fullRouteFare;
  final int seatCapacity;

  /// Still to give the operator; 0 when nothing is.
  double get operatorShareLeft {
    final left = operatorShareOwed - operatorShareHeld;
    return left > 0.004 ? left : 0;
  }

  factory TripShare.fromJson(Map<String, dynamic> j, {required bool beforeDeparture}) => TripShare(
        tripId: j['trip_id'] as String,
        paymentStatus: j['payment_status'] as String,
        remittanceId: j['remittance_id'] as String?,
        amountDue: double.parse(j['amount_due'].toString()),
        disputed: double.parse(j['disputed'].toString()),
        operatorShareOwed: double.parse((j['operator_share_owed'] ?? 0).toString()),
        operatorShareGiven: double.parse((j['operator_share_given'] ?? 0).toString()),
        operatorShareHeld: double.parse((j['operator_share_held'] ?? j['operator_share_given'] ?? 0).toString()),
        operatorShareOver: double.parse((j['operator_share_over'] ?? 0).toString()),
        lines: (j['lines'] as List).map((e) => ShareLine.fromJson(e as Map<String, dynamic>)).toList(),
        beforeDeparture: beforeDeparture,
        fullVanShare: j['full_van_share'] == null ? null : double.parse(j['full_van_share'].toString()),
        fullRouteFare: j['full_route_fare'] == null ? null : double.parse(j['full_route_fare'].toString()),
        seatCapacity: (j['seat_capacity'] as int?) ?? 14,
      );
}

/// One fare line: passengers to one drop-off terminal at one fare.
class ShareLine {
  const ShareLine({
    required this.destination,
    required this.passengerCount,
    required this.farePerPassenger,
    required this.shareAmount,
    required this.isTopUp,
  });

  final String destination;
  final int passengerCount;
  final double farePerPassenger;
  final double shareAmount;
  final bool isTopUp;

  factory ShareLine.fromJson(Map<String, dynamic> j) => ShareLine(
        destination: (j['dest_terminal_name'] ?? 'No drop-off terminal') as String,
        passengerCount: j['passenger_count'] as int,
        farePerPassenger: double.parse(j['fare_per_passenger'].toString()),
        shareAmount: double.parse(j['share_amount'].toString()),
        isTopUp: j['is_top_up'] as bool,
      );
}
