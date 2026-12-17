import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/design/components/components.dart';
import '../../core/design/tokens.dart';
import '../../core/network/api_exception.dart';
import '../../data/repositories/dispatch_repository.dart';

/// The counter of a trip with no Dispatcher (A2Z's interview, 17 Dec 2026):
/// the Cashier takes each fare, marks the seat Paid, lists walk-ins and
/// answers for anyone the camera saw board who is not on the list. The
/// Terminal Manager may do the same.
///
/// What the Dispatcher's app does at the van, on the same endpoints; the
/// server refuses the Cashier on any trip that has a Dispatcher.
class CounterPanel extends StatefulWidget {
  const CounterPanel({super.key, required this.trip, required this.stopNames, required this.onChanged});

  final TripBoardEntry trip;
  final Map<int, String> stopNames;

  /// Refreshes the trip around the panel: its counts and its fees.
  final VoidCallback onChanged;

  @override
  State<CounterPanel> createState() => _CounterPanelState();
}

class _CounterPanelState extends State<CounterPanel> {
  late final DispatchRepository _dispatch = context.read<DispatchRepository>();
  List<CounterSeat>? _seats;
  DoorCheck? _door;
  String? _error;
  Timer? _timer;

  TripBoardEntry get t => widget.trip;

  /// Cash is taken and the list changes until the van leaves.
  bool get _open => t.status == 'scheduled' || t.status == 'boarding';

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final seats = await _dispatch.seats(t.tripId);
      final door = _open ? await _dispatch.doorCheck(t.tripId) : null;
      if (!mounted) return;
      setState(() {
        _seats = seats;
        _door = door;
        _error = null;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _run(Future<void> Function() call, String done) async {
    final ok = await runAction(context, call, done);
    await _load();
    if (ok) widget.onChanged();
  }

  String _who(CounterSeat s) => s.name ?? (s.walkIn ? 'Walk-in passenger' : 'App passenger');
  String _stop(int seq) => widget.stopNames[seq] ?? 'Stop $seq';

  Future<bool> _confirm(String title, String body, String yes, {String no = 'Not yet'}) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(no)),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(yes)),
          ],
        ),
      ) ==
      true;

  Future<void> _markPaid(CounterSeat s) async {
    if (!await _confirm('Cash received?',
        '${_who(s)}, ${s.bookingCode}: ${peso.format(s.fare)} in cash, in your hand now.', 'Mark Paid')) {
      return;
    }
    await _run(() => _dispatch.markPaid(s.bookingId), '${_who(s)} is paid and on the passenger list.');
  }

  Future<void> _cancel(CounterSeat s) async {
    if (!await _confirm(
        'Cancel this seat?',
        s.paid
            ? '${_who(s)} asked to cancel. Hand back the ${peso.format(s.fare)} you took.'
            : 'Nobody came for ${s.bookingCode}. The seat opens for someone else, and the passenger is told.',
        'Cancel seat',
        no: 'Keep it')) {
      return;
    }
    await _run(() => _dispatch.cancelSeat(s), 'Seat ${s.bookingCode} released.');
  }

  Future<void> _walkIn({String? forEventId, DateTime? boardedAt}) async {
    final Map<int, double> fares;
    try {
      fares = await _dispatch.faresFromStart(t.tripId);
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      return;
    }
    if (!mounted) return;
    final picked = await showDialog<(int, String)>(
      context: context,
      builder: (_) => _WalkInDialog(fares: fares, stop: _stop, boardedAt: boardedAt),
    );
    if (picked == null || !mounted) return;
    await _run(
        () => _dispatch.addWalkIn(t.tripId, alightingStop: picked.$1, name: picked.$2, forEventId: forEventId),
        'Walk-in added, paid in cash.');
  }

  Future<void> _explain(String eventId) async {
    final note = await askText(
      context,
      title: 'Why is this person not on the list?',
      intro: 'For someone who is not a passenger: a helper loading bags, a child on a lap. Your reason is kept '
          'with your name for the Terminal Manager.',
      label: 'Reason',
      confirmLabel: 'Save reason',
    );
    if (note == null || note.trim().isEmpty || !mounted) return;
    await _run(() => _dispatch.explainBoarding(eventId, note.trim()), 'Reason saved.');
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final seats = _seats;
    final door = _door;
    final full = t.booked >= t.seatCapacity;
    return Panel(
      title: seats == null ? 'Passengers' : 'Passengers (${seats.length})',
      icon: Icons.people_alt_outlined,
      trailing: !_open
          ? null
          : Tooltip(
              message: full ? 'All ${t.seatCapacity} seats are taken' : 'List a passenger who pays in cash now',
              child: FilledButton.tonalIcon(
                onPressed: full ? null : _walkIn,
                icon: const Icon(Icons.person_add_alt_1_outlined, size: 18),
                label: const Text('Add walk-in'),
              ),
            ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const FactLine(Icons.point_of_sale_outlined,
            'No Dispatcher on this trip: the Cashier takes the cash and marks each seat Paid.'),
        if (_error != null)
          Row(children: [
            const Icon(Icons.error_outline, size: 18, color: AppColors.danger),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text('The list did not load: $_error', style: text.bodySmall!.copyWith(color: AppColors.danger)),
            ),
            TextButton(onPressed: _load, child: const Text('Try again')),
          ]),
        if (door != null && door.excess > 0) ...[
          const SizedBox(height: AppSpacing.sm),
          _unlisted(door, text),
        ],
        const SizedBox(height: AppSpacing.sm),
        if (seats == null && _error == null)
          const Padding(padding: EdgeInsets.all(AppSpacing.md), child: LinearProgressIndicator())
        else if (seats != null && seats.isEmpty)
          Text('Nobody has reserved yet.', style: text.bodySmall)
        else if (seats != null)
          for (final (i, s) in seats.indexed) ...[
            if (i > 0) const Divider(),
            _seatRow(s, text),
          ],
      ]),
    );
  }

  /// The camera counts more aboard than the list: each person is listed,
  /// with the fare they pay, or given a reason, before the van leaves.
  Widget _unlisted(DoorCheck door, TextTheme text) => Container(
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: AppColors.warningContainer,
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          FactLine(
              Icons.videocam_outlined,
              'The camera counts ${door.excess} more aboard than the list'
              '${door.aboard == null ? '' : ' (${door.aboard} aboard, ${door.listed} listed)'}. '
              'List each one, or give a reason, before the van leaves.',
              colour: AppColors.warning),
          for (final (eventId, at) in door.pending)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('Boarded at ${DateFormat.jm().format(at)}', style: text.titleSmall),
                  FilledButton.tonal(
                    onPressed: () => _walkIn(forEventId: eventId, boardedAt: at),
                    child: const Text('Add to the list'),
                  ),
                  OutlinedButton(onPressed: () => _explain(eventId), child: const Text('Give a reason')),
                ],
              ),
            ),
        ]),
      );

  Widget _seatRow(CounterSeat s, TextTheme text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_who(s), style: text.bodyMedium),
              Text('${s.bookingCode} · to ${_stop(s.alightingStop)} · ${peso.format(s.fare)}', style: text.bodySmall),
            ]),
          ),
          const SizedBox(width: AppSpacing.sm),
          s.hereToPay
              ? const StatusBadge('Here to pay', tone: Tone.info)
              : StatusBadge.passenger(s.status, paid: s.paid),
          if (_open && !s.paid) ...[
            const SizedBox(width: AppSpacing.sm),
            FilledButton.tonal(onPressed: () => _markPaid(s), child: const Text('Mark Paid')),
          ],
          if (_open && s.canCancel)
            IconButton(
              tooltip: 'Cancel ${s.bookingCode}',
              onPressed: () => _cancel(s),
              icon: const Icon(Icons.close, size: 18),
            ),
        ]),
      );
}

/// A cash passenger: where they get off, their name if they give one, and
/// the fare to take before they are added. Pops (stop, name).
class _WalkInDialog extends StatefulWidget {
  const _WalkInDialog({required this.fares, required this.stop, this.boardedAt});
  final Map<int, double> fares;
  final String Function(int) stop;

  /// Set when this is someone the camera already saw board.
  final DateTime? boardedAt;

  @override
  State<_WalkInDialog> createState() => _WalkInDialogState();
}

class _WalkInDialogState extends State<_WalkInDialog> {
  final _name = TextEditingController();
  late int? _to = widget.fares.length == 1 ? widget.fares.keys.first : null;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final stops = widget.fares.keys.toList()..sort();
    final fare = _to == null ? null : widget.fares[_to];
    return AlertDialog(
      title: const Text('Add a walk-in'),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (widget.boardedAt case final at?) ...[
            Text('For the person who boarded at ${DateFormat.jm().format(at)}.', style: text.bodyMedium),
            const SizedBox(height: AppSpacing.md),
          ],
          DropdownButtonFormField<int>(
            initialValue: _to,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Gets off at'),
            items: [for (final s in stops) DropdownMenuItem(value: s, child: Text(widget.stop(s)))],
            onChanged: (v) => setState(() => _to = v),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _name,
            maxLength: 100,
            decoration: const InputDecoration(labelText: 'Name (optional)', counterText: ''),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(fare == null ? 'Choose where they get off to see the fare.' : 'Take ${peso.format(fare)} in cash.',
              style: fare == null ? text.bodySmall : text.titleMedium),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: _to == null ? null : () => Navigator.pop(context, (_to!, _name.text.trim())),
          child: const Text('Cash received, add'),
        ),
      ],
    );
  }
}
