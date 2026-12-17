import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/design/components/app_card.dart';
import '../../core/design/components/dialog_buttons.dart';
import '../../core/design/components/info_row.dart';
import '../../core/design/components/journey_strip.dart';
import '../../core/design/components/money.dart';
import '../../core/design/components/status_band.dart';
import '../../core/design/components/status_chip.dart';
import '../../core/design/tokens.dart';
import '../../core/network/api_client.dart';
import '../../core/network/api_exception.dart';
import '../../core/util/when.dart';
import '../../data/repositories/booking_repository.dart';
import '../../data/repositories/messaging_repository.dart';
import '../../models/transit_node_model.dart';
import '../../models/uv_trip_model.dart';
import '../../viewmodels/auth_provider.dart';
import '../../viewmodels/reservation_viewmodel.dart';
import '../messages/conversation_thread_screen.dart';
import '../passenger_main_screen.dart';
import '../tracking/live_map_screen.dart';

/// One reservation (brief rev 721): the booking code the passenger gives
/// the Dispatcher, the fare, Unpaid or Paid, and when an unpaid seat is
/// released. A2Z takes cash only, at the terminal; there is no ticket to
/// scan and nothing to pay in the app.
class ReservationScreen extends StatefulWidget {
  final UvTripModel bookedTrip;

  /// The reservation just made, straight after reserving.
  final ReservationResult? reservation;

  /// The booking as listed, when opened from the reservations list.
  final BookingSummary? booking;

  const ReservationScreen({
    super.key,
    required this.bookedTrip,
    this.reservation,
  }) : booking = null;

  /// Open an existing booking from the list. Everything the screen shows
  /// is on the booking itself, so the trip is rebuilt from it rather than
  /// fetched again.
  ReservationScreen.fromBooking({super.key, required BookingSummary this.booking})
      : bookedTrip = UvTripModel(
          id: booking.tripId,
          tripLabel: booking.routeName,
          departureTime: booking.departure,
          origin: TransitNodeModel(
            id: 'stop-${booking.boardingStop}',
            name: booking.boardingTerminal,
            area: '',
            stopSequence: booking.boardingStop,
          ),
          destination: TransitNodeModel(
            id: 'stop-${booking.alightingStop}',
            name: booking.alightingTerminal,
            area: '',
            stopSequence: booking.alightingStop,
          ),
          boardingStop: booking.boardingStop,
          alightingStop: booking.alightingStop,
          availableSeats: 0,
          approximateFare: booking.fare,
          onePrice: booking.onePrice,
          cameraOnly: booking.cameraOnly,
        ),
        reservation = null;

  @override
  State<ReservationScreen> createState() => _ReservationScreenState();
}

class _ReservationScreenState extends State<ReservationScreen> {
  late final ReservationViewModel _viewModel;

  @override
  void initState() {
    super.initState();
    final api = context.read<ApiClient>();
    _viewModel = ReservationViewModel(
      repository: BookingRepository(api),
      bookedTrip: widget.bookedTrip,
      reservation: widget.reservation,
      booking: widget.booking,
    )..addListener(_onStateChanged);
    // Opened from My trips, the screen starts from the list's copy, which
    // can be minutes old: the Dispatcher may have marked it Paid since
    // (12 Nov UI run: Lea, paid at 10:36, was still told to pay at 10:45).
    // Ask the server at once, then every 30 s while it can still change.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _viewModel.refresh();
    });
    _poll = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && !_viewModel.isCancelled) _viewModel.refresh();
    });
  }

  Timer? _poll;

  void _onStateChanged() => setState(() {});

  @override
  void dispose() {
    _poll?.cancel();
    _viewModel.removeListener(_onStateChanged);
    _viewModel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final trip = _viewModel.trip;
    final profile = context.watch<AuthProvider>().profile;
    final passengerName = profile?.displayName ?? profile?.email ?? '—';
    final state = _state(trip);
    final vm = _viewModel;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Reservation'),
        actions: [
          // The trip's Dispatcher, one tap away: the person to ask about a
          // paid seat, a late arrival or where the van is parked (20 Nov).
          if (vm.isActive)
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.xs),
              child: TextButton.icon(
                onPressed: _openingChat ? null : () => _chatWithDispatcher(trip),
                icon: const Icon(Icons.chat_bubble_outline, size: 18),
                label: const Text('Chat'),
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: vm.refresh,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.gutter, AppSpacing.lg,
              AppSpacing.gutter, AppSpacing.section,
            ),
            children: [
              // The code first (20 Nov redesign, after Gemini's study): it is
              // what the passenger shows at the van door, so it is the first
              // thing on the screen they open there.
              _codeCard(context),
              const SizedBox(height: AppSpacing.md),
              // Then what to do next, and by when, said once.
              StatusBand(
                tone: state.tone,
                icon: state.icon,
                title: state.title,
                body: state.body,
                // It changes underneath the passenger when the Dispatcher
                // marks the seat Paid.
                liveRegion: true,
              ),
              ?_message(),
              const SizedBox(height: AppSpacing.lg),
              _details(context, trip, passengerName),
              const SizedBox(height: AppSpacing.xl),
              ..._actions(context, trip),
            ],
          ),
        ),
      ),
    );
  }

  bool _openingChat = false;

  /// Opens the conversation with this trip's Dispatcher. The server lists
  /// who the passenger may write to; a trip with no Dispatcher assigned yet
  /// has none, and the passenger is told so instead of being left on an
  /// empty screen.
  Future<void> _chatWithDispatcher(UvTripModel trip) async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final repo = MessagingRepository(context.read<ApiClient>());
    setState(() => _openingChat = true);
    try {
      final contacts = await repo.listContacts();
      final dispatcher = contacts.where((c) => c.peerRole == 'dispatcher' && c.tripId == trip.id).firstOrNull;
      if (dispatcher == null) {
        messenger.showSnackBar(SnackBar(
          content: Text('${_viewModel.cameraOnly ? 'This trip has no Dispatcher' : 'No Dispatcher is assigned to this trip yet'}. '
              'You can write to the A2Z office in Chat.'),
          behavior: SnackBarBehavior.floating,
        ));
        return;
      }
      final conv = await repo.startConversation(peerUserId: dispatcher.peerUserId, tripId: dispatcher.tripId);
      if (!mounted) return;
      await navigator.push(MaterialPageRoute<void>(
        builder: (_) => ConversationThreadScreen(
          conversationId: conv.id,
          peerName: conv.peerName,
          peerRole: conv.peerRole,
        ),
      ));
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message), behavior: SnackBarBehavior.floating));
    } finally {
      if (mounted) setState(() => _openingChat = false);
    }
  }

  /// The booking code, large, with Copy: what the passenger says or shows
  /// at the van door.
  Widget _codeCard(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final code = _viewModel.bookingCode;
    return AppCard(
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, AppSpacing.md),
      child: Column(
        children: [
          Text('BOOKING CODE',
              style: text.labelSmall!.copyWith(color: AppColors.textMuted, fontWeight: FontWeight.w800, letterSpacing: 1)),
          const SizedBox(height: AppSpacing.xs),
          Semantics(
            label: 'Booking code ${code.split('').join(' ')}',
            excludeSemantics: true,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: SelectableText(
                code.isEmpty ? '—' : code,
                textAlign: TextAlign.center,
                style: text.headlineLarge!.copyWith(
                  fontSize: 32,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 2,
                  color: _viewModel.isCancelled ? AppColors.textMuted : AppColors.textPrimary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
          if (code.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            FilledButton.tonalIcon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: code));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Booking code copied.')),
                );
              },
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, AppSizing.minTouchTarget),
                backgroundColor: AppColors.primaryContainer,
                foregroundColor: AppColors.primary,
              ),
              icon: const Icon(Icons.copy, size: 16),
              label: const Text('Copy'),
            ),
          ],
          if (!_viewModel.isCancelled) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              // Nothing to hand over on a cancelled booking (12 Nov UI run).
              _viewModel.isPaid
                  ? _viewModel.cameraOnly
                      ? 'Board the van before it leaves.'
                      : 'Show this code at the van door.'
                  : 'Give this code or your name to ${_viewModel.collector} when you pay.',
              textAlign: TextAlign.center,
              style: text.bodySmall,
            ),
          ],
        ],
      ),
    );
  }

  /// The journey and the facts of the booking, read on the way there.
  Widget _details(BuildContext context, UvTripModel trip, String passengerName) {
    final text = Theme.of(context).textTheme;
    final vm = _viewModel;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          JourneyStrip(
            origin: trip.origin.name,
            destination: trip.destination.name,
            // Before it leaves, the trip time is the latest: a van whose seats
            // are all paid may go earlier (A2Z's waiting limit, 17 Dec 2026).
            originNote: vm.isActive && (vm.tripStatus == 'scheduled' || vm.tripStatus == 'boarding')
                ? 'Leaves by ${clockTime(trip.departureTime)}, earlier if full'
                : 'Departs ${clockTime(trip.departureTime)}',
            destinationNote: trip.estimatedArrivalTime == null
                // The search response carries no arrival: it depends on
                // where the passenger gets off, and inventing one here would
                // be a promise the route offsets never made.
                ? null
                : 'Arrives about ${clockTime(trip.estimatedArrivalTime!)}',
          ),
          const SizedBox(height: AppSpacing.lg),
          const Divider(height: 1),
          const SizedBox(height: AppSpacing.lg),
          AppInfoRow(label: 'Passenger', value: passengerName),
          const SizedBox(height: AppSpacing.md),
          AppInfoRow(
            label: 'Fare',
            value: '${Money.format(vm.fare)}${vm.onePrice ? ', one price for this route' : ''}',
            valueWidget: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Money(vm.fare, style: text.bodyLarge!.copyWith(fontWeight: FontWeight.w700)),
                if (vm.onePrice)
                  Text('One price for this route', textAlign: TextAlign.right, style: text.bodySmall),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          AppInfoRow(
            label: 'Payment',
            value: vm.isPaid
                ? 'Paid in cash${vm.paidAt != null ? ' at ${clockTime(vm.paidAt!)}' : ''}'
                : vm.isCancelled
                    ? 'None: cancelled before payment'
                    : 'Unpaid: cash to ${vm.collector}',
          ),
          if (vm.payBy != null && !vm.isPaid && !vm.isCancelled) ...[
            const SizedBox(height: AppSpacing.md),
            AppInfoRow(
              label: 'Pay before',
              value: clockTime(vm.payBy!),
              valueWidget: Text(clockTime(vm.payBy!),
                  textAlign: TextAlign.end,
                  style: text.bodyLarge!.copyWith(fontWeight: FontWeight.w700, color: AppColors.warning)),
            ),
          ],
          if (trip.plateNumber != null || trip.operatorName != null) ...[
            const SizedBox(height: AppSpacing.md),
            AppInfoRow(label: 'Van', value: trip.plateNumber ?? trip.operatorName!),
          ],
        ],
      ),
    );
  }

  /// Feedback from the last action, kept apart from the status band.
  ///
  /// The band says what the booking *is*; this says what just happened when
  /// the passenger pressed something — "you are too far from the terminal"
  /// is not a status, and reading it as one would leave it on screen after
  /// it stopped being true.
  Widget? _message() {
    final error = _viewModel.error;
    final note = _viewModel.checkInMessage;
    if (error == null && note == null) return null;

    final isError = error != null;
    final tone = isError
        ? StatusTone.danger
        : _viewModel.isCheckedIn
            ? StatusTone.success
            : StatusTone.warning;

    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.md),
      child: Semantics(
        liveRegion: true,
        container: true,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              isError ? Icons.error_outline : Icons.info_outline,
              size: 18,
              color: tone.fg,
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                error ?? note!,
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium!
                    .copyWith(color: tone.fg, fontWeight: FontWeight.w500),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Actions, in the order they become relevant: arrive, track, cancel.
  ///
  /// Exactly one filled button at a time. Two competing primary actions is
  /// how someone at a van door taps the wrong one.
  List<Widget> _actions(BuildContext context, UvTripModel trip) {
    final actions = <Widget>[];
    final vm = _viewModel;

    if (vm.canCheckIn) {
      actions.add(
        FilledButton.icon(
          onPressed: vm.isCheckingIn ? null : vm.checkIn,
          icon: vm.isCheckingIn
              ? const _Spinner()
              : const Icon(Icons.location_on_outlined),
          label: Text(
            vm.isCheckingIn ? 'Telling ${vm.collector}…' : "I'm here to pay",
          ),
        ),
      );
      actions.add(
        Text(
          '${vm.checkinOpensAt != null ? 'From ${clockTime(vm.checkinOpensAt!)} at ${trip.origin.name}: ' : ''}'
          'tap it when you arrive. ${_capital(vm.collector)} is told you are here to pay '
          '${vm.fare > 0 ? Money.format(vm.fare) : 'the fare'}, takes the cash and marks your seat Paid.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      );
    }

    // Pressed, not yet paid: the Dispatcher has the passenger on their list.
    if (vm.isWaitingToPay) {
      actions.add(
        Text(
          '${_capital(vm.collector)} knows you are here. Hand over the cash and show your code: '
          'your seat turns Paid on this screen.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: AppColors.primary, fontWeight: FontWeight.w600),
        ),
      );
    }

    if (vm.hasLiveBooking && !vm.isPaid && vm.isActive) {
      actions.add(
        OutlinedButton.icon(
          onPressed: vm.isRefreshing ? null : vm.refresh,
          icon: vm.isRefreshing
              ? const _Spinner(color: AppColors.primary)
              : const Icon(Icons.refresh),
          label: const Text('I have paid — check again'),
        ),
      );
    }

    // Offered for any standing reservation: a passenger deciding when to
    // leave the house needs to see that the van has not started reporting
    // yet just as much as they need a position. Once paid, nothing else is
    // asked of the passenger, so it becomes the one filled button.
    if (vm.isActive) {
      void track() => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => LiveMapScreen(
                tripId: trip.id,
                title: 'Track the van',
                boardingStop: trip.boardingStop,
                alightingStop: trip.alightingStop,
              ),
            ),
          );
      actions.add(
        vm.isPaid
            ? FilledButton.icon(onPressed: track, icon: const Icon(Icons.map_outlined), label: const Text('Track the van'))
            : OutlinedButton.icon(onPressed: track, icon: const Icon(Icons.map_outlined), label: const Text('Track the van')),
      );
    }

    // Released, cancelled, or the van left before it was paid: the way on
    // is a new booking, from Home.
    if (vm.isCancelled || (vm.status == 'no_show' && !vm.isPaid)) {
      actions.add(
        FilledButton.icon(
          onPressed: () => PassengerMainScreen.goTo(context, PassengerMainScreen.home),
          icon: const Icon(Icons.search),
          label: const Text('Book again'),
        ),
      );
    }

    // Only an unpaid seat, before the list locks (the server says which).
    if (vm.canCancel && vm.isActive) {
      actions.add(
        TextButton.icon(
          onPressed: vm.isCancelling ? null : _confirmCancel,
          icon: const Icon(Icons.close, size: 18),
          label: const Text('Cancel reservation'),
          style: TextButton.styleFrom(foregroundColor: AppColors.danger),
        ),
      );
    } else if (vm.isPaid && vm.isActive) {
      actions.add(
        Text(
          vm.cameraOnly
              ? 'To cancel a paid seat, ask the Cashier at the terminal. They hand back the cash.'
              : 'To cancel a paid seat, ask the Dispatcher in the chat. They hand back the cash.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      );
    }

    return [
      for (final (i, action) in actions.indexed) ...[
        if (i > 0) const SizedBox(height: AppSpacing.md),
        action,
      ],
    ];
  }

  /// Status, as a sentence with a next step.
  ({StatusTone tone, IconData icon, String title, String body}) _state(UvTripModel trip) {
    final vm = _viewModel;
    // The server's own notice, said on the screen too (30 Nov).
    if (vm.tripCalledOff) {
      return (
        tone: StatusTone.danger,
        icon: Icons.event_busy_outlined,
        title: 'Trip cancelled by the cooperative',
        body: 'This trip will not run. Please see the terminal office about your ticket. '
            'Book again if you still want to travel.',
      );
    }
    if (vm.isCancelled) {
      return (
        tone: StatusTone.danger,
        icon: Icons.cancel_outlined,
        title: vm.wasReleased ? 'Released: not paid in time' : 'Cancelled',
        body: '${vm.cancelLabel ?? 'The reservation was cancelled.'} Book again '
            'if you still want to travel.',
      );
    }
    if (vm.status == 'no_show') {
      return (
        tone: StatusTone.info,
        icon: Icons.directions_bus_outlined,
        title: 'The van has departed',
        body: vm.isPaid
            ? 'This trip has left the terminal.'
            : 'The van left before this reservation was paid.',
      );
    }
    if (vm.status == 'completed') {
      return (
        tone: StatusTone.success,
        icon: Icons.check_circle_outline,
        title: 'Trip completed',
        body: 'Thank you for riding with A2Z.',
      );
    }
    if (vm.isBoarded) {
      return (
        tone: StatusTone.success,
        icon: Icons.check_circle_outline,
        title: 'On board',
        body: 'Have a safe trip.',
      );
    }
    if (vm.isPaid) {
      return (
        tone: StatusTone.success,
        icon: Icons.paid_outlined,
        title: 'Paid: you are on the passenger list',
        body: 'Board at ${trip.origin.name} before the van leaves at '
            '${clockTime(trip.departureTime)}.',
      );
    }
    final payBy = vm.payBy == null ? 'before the van leaves' : 'before ${clockTime(vm.payBy!)}';
    return (
      tone: StatusTone.warning,
      icon: Icons.payments_outlined,
      title: 'Reserved: pay at the terminal',
      body: 'Pay ${Money.format(vm.fare)} in cash to ${vm.collector} at '
          '${trip.origin.name} $payBy. An unpaid reservation is released '
          'then and the seat goes to someone else.',
    );
  }

  Future<void> _confirmCancel() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel this reservation?'),
        content: const Text(
          'Your seat will be released for someone else. You have not paid, '
          'so there is nothing to hand back.',
        ),
        actions: [
          DialogButtons(
            action: 'Cancel reservation',
            danger: true,
            onAction: () => Navigator.pop(ctx, true),
            cancel: 'Keep it',
            onCancel: () => Navigator.pop(ctx, false),
          ),
        ],
      ),
    );
    if (ok == true) await _viewModel.cancel();
  }
}

class _Spinner extends StatelessWidget {
  const _Spinner({this.color = AppColors.primary});

  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 16,
        height: 16,
        child: CircularProgressIndicator(strokeWidth: 2, color: color),
      );
}

/// "the Cashier" at the start of a sentence.
String _capital(String s) => s[0].toUpperCase() + s.substring(1);
