import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/design/components/components.dart';
import '../../core/design/tokens.dart';
import '../../data/repositories/dispatch_repository.dart';
import '../../data/repositories/fleet_repository.dart';
import '../../viewmodels/auth_provider.dart';
import 'trip_actions.dart';

/// Assignment, the terminal fees, start, departure and the Terminal Manager's
/// changes for one trip (change brief 2.1, 4.2).
///
/// The rules are the server's: this panel offers what the signed-in role
/// may do at this point in the trip and says why a button is off, so a
/// refusal is rare and, when it comes, is the server's own sentence. The
/// office assigns, starts and departs; Start waits for the Cashier to
/// record the terminal fees the Dispatcher hands over (15 %, the ₱75 DCOTT
/// ticket, the day's ₱50 parking when unpaid). Only the Terminal Manager
/// lifts that block, reviews an automatic start, changes a started trip's
/// van or voids a trip, and records no payment.
class TripLifecyclePanel extends StatelessWidget {
  const TripLifecyclePanel({
    super.key,
    required this.trip,
    required this.onChanged,
    this.besideSheet = false,
    this.bare = false,
  });

  final TripBoardEntry trip;
  final VoidCallback onChanged;

  /// Opened from a trip sheet row (11 Nov): the row already shows the van,
  /// the Dispatcher and the status, and carries the next step (Record
  /// payment, Start, Depart) with the cells for assigning. Here the panel
  /// then keeps only what the row cannot do or say -- lifting the payment
  /// block, reviewing a start, changing a started trip's van, voiding --
  /// and facts that add something; nothing is said or offered twice.
  final bool besideSheet;

  /// Without its own card (12 Nov): the section goes inside another card
  /// -- the special trip's request -- so a request and its trip read as one
  /// thing, not two cards.
  final bool bare;

  static final _time = DateFormat.jm();
  static final _day = DateFormat('d MMM, h:mm a');

  @override
  Widget build(BuildContext context) {
    final t = trip;
    final role = context.read<AuthProvider>().profile?.role;
    final manager = role?.isManager ?? false;
    final cashier = role?.isCashier ?? false;
    final text = Theme.of(context).textTheme;
    final scheduled = t.status == 'scheduled';
    final started = const {'boarding', 'departed', 'completed'}.contains(t.status);
    final windowOpen = !DateTime.now().isBefore(t.startOpensAt);
    final beforeDeparture = scheduled || t.status == 'boarding';
    // Before departure the share is the trip's; after, a trip that left
    // unpaid is still owed on the van's statement.
    final shareOwed = t.vanId != null &&
        ((beforeDeparture && t.paymentStatus == 'unpaid') || t.paymentStatus == 'left_unpaid');

    final facts = <(IconData, String, Color?)>[
      if (t.assignedByName != null)
        (Icons.how_to_reg_outlined, '${t.cameraOnly ? 'Van, with its camera only,' : 'Van and Dispatcher'} '
            'assigned by ${t.assignedByName}', null)
      else if (scheduled && !besideSheet)
        (Icons.hourglass_empty, 'Not assigned yet. Assign the van and the Dispatcher at the van\'s turn.',
            AppColors.warning),
      if (t.startMode == 'manual')
        (Icons.play_circle_outline,
            'Started by ${t.startedByName ?? 'the office'} at ${_time.format(t.startedAt!)}', null)
      else if (t.startMode != null)
        (Icons.smart_toy_outlined,
            'Started by the system at ${_time.format(t.startedAt!)}: nobody started it in time'
                '${t.dispatcherChoice == null ? ' · No Dispatcher' : ''}',
            t.awaitsReview ? AppColors.warning : null),
      if (t.awaitsReview)
        (Icons.rule, 'Waiting for the Terminal Manager\'s review. Left off the daily statement until then.',
            AppColors.warning)
      else if (t.startReviewStatus == 'reviewed')
        (Icons.task_alt, 'Automatic start reviewed', null),
      if (t.auditStatus == 'unaudited')
        (Icons.videocam_off_outlined, 'Unaudited: ${_unaudited(t.unauditedReason)}. The camera cannot '
            'check this trip; only the passenger list counts.', AppColors.danger),
      if (t.departureSource == 'gps')
        (Icons.gps_fixed, 'Departure detected: the van\'s GPS left the terminal', null)
      else if (t.departureSource == 'staff')
        (Icons.logout, 'Departed: tapped by the office', null)
      else if (t.departureSource == 'dispatcher')
        (Icons.logout, 'Departed: tapped by the Dispatcher', null),
      if (t.paymentStatus == 'left_unpaid')
        (Icons.money_off, 'Left before the terminal fees were recorded. They stay on the van\'s balance, '
            'and the van\'s next assignment waits until the Cashier records them.', AppColors.danger)
      else if (t.paymentStatus == 'overridden')
        (Icons.lock_open, 'Terminal fees not recorded yet. The Terminal Manager let it go first; '
            'the fees stay on the van\'s balance until the Cashier records them.', AppColors.warning)
      else if (t.paymentStatus == 'paid')
        (Icons.paid_outlined, 'Terminal fees recorded. The passenger list is locked: a cash passenger '
            'added now is a top-up.', null)
      else if (beforeDeparture && t.vanId != null && !besideSheet)
        (Icons.payments_outlined, 'Terminal fees not recorded yet (15 %, DCOTT ticket, the day\'s '
            'parking). Start waits until the Cashier records the payment.', AppColors.warning),
      if (t.phoneSilent == true && t.status != 'completed')
        (Icons.wifi_off, t.phoneLastReportAt == null
            ? 'The phone out with the van has not reported yet.'
            : 'The phone is silent: last report at ${_time.format(t.phoneLastReportAt!)}.', AppColors.danger)
      else if (t.phoneSilent == false)
        (Icons.phone_android, 'Phone reporting: last at ${_time.format(t.phoneLastReportAt!)}'
            '${t.phoneBatteryPct != null ? ', battery ${t.phoneBatteryPct} %' : ''}', null),
      // The override stays on record after the fees are paid (30 Nov).
      if (t.wasOverridden)
        (Icons.lock_open, 'Let go before its fees by ${t.overrideByName ?? 'the Terminal Manager'}, '
            '${_day.format(t.overrideAt!)}${t.overrideNote == null ? '' : ': "${t.overrideNote}"'}', null),
      if (t.changeNote != null) (Icons.edit_note, t.changeNote!, null),
    ];

    // Start waits for the terminal fees (every trip with a van owes at
    // least the DCOTT ticket) unless the Terminal Manager lifted the block.
    // While it waits, Start is not the next thing to do: for the Cashier
    // recording the fees is, and the panel says so (10 Nov alpha run: a
    // filled Start that could only be refused).
    final feesBlock = scheduled && t.isAssigned && t.paymentStatus == 'unpaid';
    final actions = <Widget>[
      if (cashier && shareOwed && !besideSheet)
        feesBlock
            ? FilledButton.icon(
                onPressed: () => _recordPayment(context),
                icon: const Icon(Icons.payments_outlined, size: 18),
                label: const Text('Record payment'),
              )
            : FilledButton.tonalIcon(
                onPressed: () => _recordPayment(context),
                icon: const Icon(Icons.payments_outlined, size: 18),
                label: const Text('Record payment'),
              ),
      if (manager && beforeDeparture && t.paymentStatus == 'unpaid' && t.vanId != null)
        OutlinedButton.icon(
          onPressed: () => _override(context),
          icon: const Icon(Icons.lock_open, size: 18),
          label: const Text('Lift payment block'),
        ),
      // The filled button is the next thing to do: Assign until the trip
      // has a van and a Dispatcher, then Start. A disabled Start is never
      // the one filled button.
      if (scheduled && !besideSheet) ...[
        if (t.isAssigned)
          OutlinedButton.icon(
            onPressed: () => _assign(context),
            icon: const Icon(Icons.assignment_ind_outlined, size: 18),
            label: const Text('Change assignment'),
          )
        else
          FilledButton.icon(
            onPressed: () => _assign(context),
            icon: const Icon(Icons.assignment_ind_outlined, size: 18),
            label: const Text('Assign van and Dispatcher'),
          ),
        Tooltip(
          message: !t.isAssigned
              ? 'Assign a van and a Dispatcher, or the camera only, first'
              : feesBlock
                  ? 'Start waits for the terminal fees: the Cashier records the payment, '
                      'or the Terminal Manager lifts the block'
                  : windowOpen
                      ? 'Start the trip with ${t.plateNumber}'
                      : 'Start opens at ${_time.format(t.startOpensAt)}',
          child: t.isAssigned && !feesBlock
              ? FilledButton.icon(
                  onPressed: windowOpen ? () => _start(context) : null,
                  icon: const Icon(Icons.play_arrow, size: 18),
                  label: const Text('Start trip'),
                )
              : OutlinedButton.icon(
                  onPressed: null,
                  icon: const Icon(Icons.play_arrow, size: 18),
                  label: const Text('Start trip'),
                ),
        ),
      ],
      if (t.status == 'boarding' && !besideSheet)
        FilledButton.icon(
          onPressed: () => _depart(context),
          icon: const Icon(Icons.logout, size: 18),
          label: const Text('Depart'),
        ),
      if (manager && t.awaitsReview)
        FilledButton.tonalIcon(
          onPressed: () => _review(context),
          icon: const Icon(Icons.rule, size: 18),
          label: const Text('Review start'),
        ),
      if (manager && started)
        OutlinedButton.icon(
          onPressed: () => _changeVan(context),
          icon: const Icon(Icons.swap_horiz, size: 18),
          label: const Text('Change van'),
        ),
      if (manager && (scheduled || t.status == 'boarding'))
        OutlinedButton.icon(
          onPressed: () => _void(context),
          style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
          icon: const Icon(Icons.block, size: 18),
          label: const Text('Void trip'),
        ),
    ];

    final opensNote = scheduled && t.isAssigned && !windowOpen && !besideSheet;
    // Beside the sheet a trip with nothing to add shows no panel at all.
    if (besideSheet && facts.isEmpty && actions.isEmpty) return const SizedBox.shrink();
    final body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (opensNote)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: Text('Start opens at ${_time.format(t.startOpensAt)}. The Dispatcher can mark '
                  'reservations Paid and list walk-ins before then.', style: text.bodySmall),
            ),
          for (final (icon, line, colour) in facts)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xs),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, size: 16, color: colour ?? AppColors.textMuted),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(child: Text(line, style: text.bodySmall?.copyWith(color: colour))),
                ],
              ),
            ),
          if (facts.isEmpty && actions.isEmpty)
            Text('Nothing to do on this trip.', style: text.bodySmall),
          if (actions.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Wrap(spacing: AppSpacing.sm, runSpacing: AppSpacing.sm, children: actions),
          ],
        ],
      );
    final title = besideSheet ? 'More on this trip' : 'Start and departure';
    if (bare) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.flag_outlined, size: 18, color: AppColors.textMuted),
          const SizedBox(width: AppSpacing.sm),
          Text(title, style: text.titleSmall),
        ]),
        const SizedBox(height: AppSpacing.sm),
        body,
      ]);
    }
    return Panel(title: title, icon: Icons.flag_outlined, child: body);
  }

  static String _unaudited(String? reason) => switch (reason) {
        'no_phone' => 'no phone was out with the van',
        'silent_at_start' => 'the phone was silent at the start',
        'lost_en_route' => 'the phone went silent on the road',
        'lens_blocked' => 'the camera was covered',
        _ => 'no camera evidence',
      };

  // ------------------------------------------------------------ actions
  /// Runs one call, reports the result through the app-wide messenger and
  /// refreshes the board. A refusal is shown in the server's own words.
  Future<bool> _run(BuildContext context, Future<void> Function() call, String done) async {
    final ok = await runAction(context, call, done);
    if (ok) onChanged();
    return ok;
  }

  Future<void> _assign(BuildContext context) async {
    final dispatch = context.read<DispatchRepository>();
    final picked = await showDialog<(String?, String?)>(
      context: context,
      builder: (_) => _AssignDialog(vanId: trip.vanId, dispatcherId: trip.dispatcherChoice),
    );
    if (picked == null || !context.mounted) return;
    await _run(context, () => dispatch.assign(trip.tripId, vanId: picked.$1, dispatcherId: picked.$2),
        'Assignment saved.');
  }

  Future<void> _start(BuildContext context) => TripActions(trip, onChanged).start(context);
  Future<void> _recordPayment(BuildContext context) => TripActions(trip, onChanged).recordPayment(context);
  Future<void> _depart(BuildContext context) => TripActions(trip, onChanged).depart(context);

  Future<void> _override(BuildContext context) async {
    final dispatch = context.read<DispatchRepository>();
    final picked = await showDialog<(String?, String)>(
      context: context,
      builder: (_) => const _ReasonDialog(
        title: 'Lift the payment block?',
        intro: 'This trip may then be assigned and started before its terminal fees are recorded. '
            'They stay on the van\'s balance. Your reason is kept with the trip and the '
            'Cashier is told.',
        confirmLabel: 'Lift block',
        reasonRequired: true,
      ),
    );
    if (picked == null || !context.mounted) return;
    await _run(context, () => dispatch.overridePayment(trip.tripId, note: picked.$2),
        'Payment block lifted for this trip.');
  }

  Future<void> _review(BuildContext context) async {
    final dispatch = context.read<DispatchRepository>();
    final picked = await showDialog<(String?, String)>(
      context: context,
      builder: (_) => _ReasonDialog(
        title: 'Review the automatic start',
        intro: 'The system started this trip because nobody did. Confirm its van, or pick the '
            'van that really ran it. A changed van needs a reason.',
        confirmLabel: 'Mark reviewed',
        vanId: trip.vanId,
        reasonRequiredIfVanChanges: true,
      ),
    );
    if (picked == null || !context.mounted) return;
    final changed = picked.$1 != trip.vanId;
    await _run(
      context,
      () => dispatch.reviewStart(trip.tripId,
          vanId: changed ? picked.$1 : null, note: changed ? picked.$2 : null),
      'Start reviewed.',
    );
  }

  Future<void> _changeVan(BuildContext context) async {
    final dispatch = context.read<DispatchRepository>();
    final picked = await showDialog<(String?, String)>(
      context: context,
      builder: (_) => _ReasonDialog(
        title: 'Change the van',
        intro: 'The earlier van and operator are kept in the trip\'s record with your reason.',
        confirmLabel: 'Change van',
        vanId: trip.vanId,
        reasonRequired: true,
      ),
    );
    if (picked == null || picked.$1 == null || !context.mounted) return;
    await _run(context, () => dispatch.changeVan(trip.tripId, vanId: picked.$1!, reason: picked.$2),
        'Van changed.');
  }

  Future<void> _void(BuildContext context) async {
    final dispatch = context.read<DispatchRepository>();
    final picked = await showDialog<(String?, String)>(
      context: context,
      builder: (_) => const _ReasonDialog(
        title: 'Void this trip?',
        intro: 'The trip is cancelled and kept on record with your reason. Passengers with '
            'reservations are told to see the terminal office. This cannot be undone.',
        confirmLabel: 'Void trip',
        reasonRequired: true,
        danger: true,
      ),
    );
    if (picked == null || !context.mounted) return;
    await _run(context, () => dispatch.voidTrip(trip.tripId, reason: picked.$2), 'Trip voided.');
  }
}

// ---------------------------------------------------------------- pickers
/// Only validated, active vans and Dispatchers can be picked (brief 4.2
/// rule 6); the server checks again, including the operator's record.
String _vanLabel(Van v) => v.operatorName == null ? v.plateNumber : '${v.plateNumber} · ${v.operatorName}';

class _AssignDialog extends StatefulWidget {
  const _AssignDialog({this.vanId, this.dispatcherId});
  final String? vanId;
  final String? dispatcherId;

  @override
  State<_AssignDialog> createState() => _AssignDialogState();
}

class _AssignDialogState extends State<_AssignDialog> {
  late final Future<(List<Van>, List<StaffMember>)> _load = assignableRoster(context.read<FleetRepository>());
  late String? _vanId = widget.vanId;
  late String? _dispatcherId = widget.dispatcherId;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Assign van and Dispatcher'),
      content: SizedBox(
        width: 420,
        child: FutureBuilder(
          future: _load,
          builder: (context, snap) {
            if (snap.hasError) return Text('${snap.error}', style: TextStyle(color: AppColors.danger));
            if (!snap.hasData) return const LinearProgressIndicator();
            final (vans, crew) = snap.data!;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Validated vans and Dispatchers only. The Dispatcher can mark reservations Paid '
                    'and list walk-ins from now on. With the camera only, the Cashier does.', style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: AppSpacing.md),
                DropdownButtonFormField<String>(
                  decoration: const InputDecoration(labelText: 'Van'),
                  isExpanded: true,
                  initialValue: vans.any((v) => v.vanId == _vanId) ? _vanId : null,
                  items: [for (final v in vans) DropdownMenuItem(value: v.vanId, child: Text(_vanLabel(v)))],
                  onChanged: (v) => setState(() => _vanId = v),
                ),
                const SizedBox(height: AppSpacing.md),
                DropdownButtonFormField<String>(
                  decoration: const InputDecoration(labelText: 'Dispatcher'),
                  isExpanded: true,
                  initialValue: _dispatcherId == cameraOnlyId || crew.any((s) => s.userId == _dispatcherId)
                      ? _dispatcherId
                      : null,
                  items: [
                    for (final s in crew) DropdownMenuItem(value: s.userId, child: Text(s.fullName)),
                    const DropdownMenuItem(value: cameraOnlyId, child: Text(cameraOnlyLabel)),
                  ],
                  onChanged: (v) => setState(() => _dispatcherId = v),
                ),
              ],
            );
          },
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: _vanId == null && _dispatcherId == null
              ? null
              : () => Navigator.pop(context, (_vanId, _dispatcherId)),
          child: const Text('Assign'),
        ),
      ],
    );
  }
}

/// A reason, and optionally a van: void, change van, review. Pops
/// (vanId, reason).
class _ReasonDialog extends StatefulWidget {
  const _ReasonDialog({
    required this.title,
    required this.intro,
    required this.confirmLabel,
    this.vanId,
    this.reasonRequired = false,
    this.reasonRequiredIfVanChanges = false,
    this.danger = false,
  });

  final String title;
  final String intro;
  final String confirmLabel;
  /// The trip's van. When set, the dialog offers a van picker.
  final String? vanId;
  final bool reasonRequired;
  final bool reasonRequiredIfVanChanges;
  final bool danger;

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  late final Future<(List<Van>, List<StaffMember>)>? _load =
      widget.vanId == null ? null : assignableRoster(context.read<FleetRepository>());
  late String? _vanId = widget.vanId;
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  bool get _needsReason =>
      widget.reasonRequired || (widget.reasonRequiredIfVanChanges && _vanId != widget.vanId);

  @override
  Widget build(BuildContext context) {
    final ready = !_needsReason || _reason.text.trim().length >= 3;
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.intro, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: AppSpacing.md),
            if (_load != null)
              FutureBuilder(
                future: _load,
                builder: (context, snap) {
                  if (snap.hasError) return Text('${snap.error}', style: TextStyle(color: AppColors.danger));
                  if (!snap.hasData) return const LinearProgressIndicator();
                  final vans = snap.data!.$1;
                  return DropdownButtonFormField<String>(
                    decoration: const InputDecoration(labelText: 'Van'),
                    isExpanded: true,
                    initialValue: vans.any((v) => v.vanId == _vanId) ? _vanId : null,
                    items: [for (final v in vans) DropdownMenuItem(value: v.vanId, child: Text(_vanLabel(v)))],
                    onChanged: (v) => setState(() => _vanId = v),
                  );
                },
              ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _reason,
              maxLength: 200,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: _needsReason ? 'Reason' : 'Reason (optional)',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          style: widget.danger ? FilledButton.styleFrom(backgroundColor: AppColors.danger, foregroundColor: AppColors.onFill) : null,
          onPressed: ready ? () => Navigator.pop(context, (_vanId, _reason.text.trim())) : null,
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
