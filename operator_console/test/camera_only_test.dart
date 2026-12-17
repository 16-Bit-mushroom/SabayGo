import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:operator_console/data/repositories/dispatch_repository.dart';
import 'package:operator_console/modules/trip_monitor/counter_panel.dart';
import 'package:operator_console/modules/trip_monitor/trip_actions.dart';
import 'package:operator_console/modules/trip_monitor/trip_sheet.dart';
import 'package:provider/provider.dart';

/// A trip with the camera and no Dispatcher (17 Dec 2026): the Cashier's
/// counter on the trip's detail, and the assignment that keeps what was
/// not picked.
class _FakeDispatch implements DispatchRepository {
  final calls = <String>[];
  List<CounterSeat> list = [];
  DoorCheck door = const DoorCheck(aboard: 0, listed: 0, excess: 0, pending: []);

  @override
  Future<void> assign(String tripId, {required String? vanId, required String? dispatcherId}) async =>
      calls.add('assign $vanId $dispatcherId');
  @override
  Future<List<CounterSeat>> seats(String tripId) async => list;
  @override
  Future<DoorCheck> doorCheck(String tripId) async => door;
  @override
  Future<void> markPaid(String bookingId) async => calls.add('paid $bookingId');
  @override
  Future<Map<int, double>> faresFromStart(String tripId) async => {2: 650, 3: 650};
  @override
  Future<void> addWalkIn(String tripId, {required int alightingStop, String? name, String? forEventId}) async =>
      calls.add('walk-in $alightingStop $name $forEventId');

  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError('${i.memberName}');
}

TripBoardEntry _trip({
  String status = 'boarding',
  String? vanId = 'V1',
  String? dispatcherId,
  bool cameraOnly = false,
  bool? phoneSilent,
  String paymentStatus = 'paid',
}) =>
    TripBoardEntry.fromJson({
      'trip_id': 'T1',
      'trip_label': null,
      'route_name': 'Ecoland - Cotabato City',
      'departure_datetime': '2026-12-17T10:00:00',
      'status': status,
      'van_id': vanId,
      'dispatcher_id': dispatcherId,
      'camera_only': cameraOnly,
      'plate_number': 'LAB 1234',
      'start_opens_at': '2026-12-17T09:30:00',
      'start_review_status': 'not_required',
      'audit_status': 'audited',
      'payment_status': paymentStatus,
      'phone_silent': phoneSilent,
      'seat_capacity': 14,
      'booked': 2,
      'checked_in': 0,
      'boarded': 0,
      'no_show': 0,
    });

Future<_FakeDispatch> _pump(WidgetTester tester, Widget child, [_FakeDispatch? fake]) async {
  tester.view.physicalSize = const Size(1200, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final repo = fake ?? _FakeDispatch();
  await tester.pumpWidget(Provider<DispatchRepository>.value(
    value: repo,
    child: MaterialApp(home: Scaffold(body: SizedBox(width: 520, child: SingleChildScrollView(child: child)))),
  ));
  await tester.pumpAndSettle();
  return repo;
}

void main() {
  testWidgets('picking a van keeps the Dispatcher, and the reverse', (tester) async {
    Future<String> pick(TripBoardEntry trip, {String? van, String? who}) async {
      final repo = await _pump(
          tester,
          Builder(
              builder: (c) => TextButton(
                  onPressed: () => TripActions(trip, () {}).assign(c, vanId: van, dispatcherId: who),
                  child: const Text('pick'))));
      await tester.tap(find.text('pick'));
      await tester.pumpAndSettle();
      return repo.calls.single;
    }

    expect(await pick(_trip(status: 'scheduled', dispatcherId: 'D1'), van: 'V2'), 'assign V2 D1');
    expect(await pick(_trip(status: 'scheduled', dispatcherId: 'D1'), who: 'D2'), 'assign V1 D2');
    expect(await pick(_trip(status: 'scheduled', cameraOnly: true), van: 'V2'), 'assign V2 $cameraOnlyId');
    expect(await pick(_trip(status: 'scheduled', dispatcherId: 'D1'), who: cameraOnlyId), 'assign V1 $cameraOnlyId');
  });

  testWidgets('the Cashier marks Paid and answers for an unlisted boarding', (tester) async {
    final fake = _FakeDispatch()
      ..list = const [
        CounterSeat(
            bookingId: 'B1', bookingCode: 'AB12CD', name: 'Ana Cruz', alightingStop: 2, fare: 650,
            walkIn: false, status: 'checked_in', paid: false),
        CounterSeat(
            bookingId: 'B2', bookingCode: 'EF34GH', name: null, alightingStop: 3, fare: 650,
            walkIn: true, status: 'boarded', paid: true),
      ]
      ..door = DoorCheck(aboard: 2, listed: 1, excess: 1, pending: [('E1', DateTime(2026, 12, 17, 9, 45))]);
    await _pump(
        tester,
        CounterPanel(
            trip: _trip(cameraOnly: true), stopNames: const {2: 'Digos', 3: 'Cotabato'}, onChanged: () {}),
        fake);

    expect(find.text('Here to pay'), findsOneWidget);
    expect(find.text('Mark Paid'), findsOneWidget, reason: 'only the unpaid seat has it');
    await tester.tap(find.text('Mark Paid'));
    await tester.pumpAndSettle();
    expect(find.textContaining('₱650.00 in cash, in your hand now'), findsOneWidget);
    await tester.tap(find.text('Mark Paid').last);
    await tester.pumpAndSettle();
    expect(fake.calls, ['paid B1']);

    await tester.tap(find.text('Add to the list'));
    await tester.pumpAndSettle();
    expect(find.textContaining('For the person who boarded at 9:45'), findsOneWidget);
    await tester.tap(find.byType(DropdownButtonFormField<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cotabato').last);
    await tester.pumpAndSettle();
    expect(find.text('Take ₱650.00 in cash.'), findsOneWidget);
    await tester.tap(find.text('Cash received, add'));
    await tester.pumpAndSettle();
    expect(fake.calls.last, 'walk-in 3  E1');
  });

  testWidgets('it starts only while its camera is on, and the office ends it', (tester) async {
    Future<void> next(TripBoardEntry trip) => _pump(
        tester, TripNextStep(trip: trip, isManager: false, isCashier: true, onChanged: () {}));

    await next(_trip(status: 'scheduled', cameraOnly: true));
    expect(find.textContaining('Check out a phone for this van first'), findsOneWidget);
    await next(_trip(status: 'scheduled', cameraOnly: true, phoneSilent: true));
    expect(find.textContaining('phone is silent'), findsOneWidget);
    await next(_trip(status: 'scheduled', cameraOnly: true, phoneSilent: false));
    expect(find.text('Start trip'), findsOneWidget);
    await next(_trip(status: 'scheduled', dispatcherId: 'D1'));
    expect(find.text('Start trip'), findsOneWidget, reason: 'a Dispatcher is aboard: no camera needed');
    await next(_trip(status: 'departed', cameraOnly: true));
    expect(find.text('Mark arrived'), findsOneWidget);
    await next(_trip(status: 'departed', dispatcherId: 'D1'));
    expect(find.text('The Dispatcher marks arrival'), findsOneWidget);
  });
}
