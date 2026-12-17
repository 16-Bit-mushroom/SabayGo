import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/design/components/components.dart';
import '../../core/design/tokens.dart';
import '../../core/network/api_exception.dart';
import '../../data/repositories/device_repository.dart' show cameraName;
import '../../data/repositories/oversight_repository.dart';

/// Boarding Audit (brief 9, replaces Passenger Count Checks). For each
/// trip of the day that has left: its 15 % by the passenger list beside what
/// the door camera says is missing from it, which the Terminal Manager adds
/// to the van's fees or clears (17 Dec 2026); the boardings before
/// departure that matched no ticket scan or cash entry, with the
/// Dispatcher's fix or reason; the capacity alerts with their general
/// place; a departure with more aboard than listed; and the trip's hash
/// chain. The blurred stills are for the Terminal Manager only.
///
/// The camera's count charges nobody by itself: it can miscount, so a person
/// decides.
class BoardingAuditScreen extends StatefulWidget {
  const BoardingAuditScreen({super.key});

  @override
  State<BoardingAuditScreen> createState() => _BoardingAuditScreenState();
}

class _BoardingAuditScreenState extends State<BoardingAuditScreen> {
  late final OversightRepository _oversight = context.read<OversightRepository>();
  DateTime _day = DateUtils.dateOnly(DateTime.now());
  List<TripAudit>? _trips;
  bool _loading = true;
  String? _error;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    // Live: a door event the phone sends shows up without a refresh.
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _load(quiet: true));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    if (!quiet) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final trips = await _oversight.boardingAudit(isoDay(_day));
      if (mounted) setState(() => _trips = trips);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _shift(int days) {
    setState(() => _day = _day.add(Duration(days: days)));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final trips = _trips ?? const <TripAudit>[];
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.xxl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PageHeader(
            title: 'Boarding Audit',
            description: 'What the passenger list paid beside what the door camera saw. People on the van '
                'who are not on the list are 15 % A2Z did not receive: add it to the van\'s fees, or clear it.',
            actions: [
              DayPicker(day: _day, onShift: _shift),
              RefreshButton(onPressed: _load, busy: _loading),
            ],
          ),
          Expanded(
            child: _loading && _trips == null
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? LoadError(message: _error!, onRetry: _load)
                    : trips.isEmpty
                        // Says only what the phones reported: a trip whose
                        // phone sent nothing is Unaudited, never cleared.
                        ? const EmptyState(
                            icon: Icons.fact_check_outlined,
                            title: 'Nothing to review on this day',
                            hint: 'No trip has left on this day, and no phone reported a boarding that '
                                'was not on the list.')
                        : ListView.separated(
                            itemCount: trips.length + 1,
                            separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.lg),
                            itemBuilder: (_, i) => i == 0
                                ? _Waiting(trips)
                                : _TripAuditPanel(audit: trips[i - 1], onDecided: () => _load(quiet: true)),
                          ),
          ),
        ],
      ),
    );
  }
}

/// How many trips wait for the Terminal Manager, in one line.
class _Waiting extends StatelessWidget {
  const _Waiting(this.trips);
  final List<TripAudit> trips;

  @override
  Widget build(BuildContext context) {
    final open = [for (final t in trips) if (t.missing?.canDecide ?? false) t.missing!];
    if (open.isEmpty) {
      return const FactLine(Icons.check_circle_outline, 'No trip waits for your decision.');
    }
    final total = open.fold<double>(0, (n, m) => n + (m.amount ?? 0));
    return FactLine(
        Icons.pending_actions_outlined,
        '${open.length == 1 ? '1 trip waits' : '${open.length} trips wait'} for your decision: '
        '${peso.format(total)} of the 15 % is missing.',
        colour: AppColors.warning);
  }
}

/// The trip's 15 %: what the list paid, what the camera says is missing, and
/// the Terminal Manager's decision.
class _MissingBox extends StatelessWidget {
  const _MissingBox({required this.audit, required this.onDecided});
  final TripAudit audit;
  final VoidCallback onDecided;

  static final _when = DateFormat('d MMM, h:mm a');

  static String _people(int n) => n == 1 ? '1 person' : '$n people';

  Future<void> _bill(BuildContext context) async {
    final m = audit.missing!;
    final repo = context.read<OversightRepository>();
    final ok = await askConfirm(
      context,
      title: 'Add ${peso.format(m.amount)} to the van\'s fees?',
      body: '15 % of ${_people(m.people!)} at ${peso.format(m.fare)} goes on ${audit.plateNumber}\'s statement for '
          'the day. The van gets no next trip until it is paid. This trip can be decided only once.',
      confirmLabel: 'Add to fees',
    );
    if (!ok || !context.mounted) return;
    if (await runAction(context, () => repo.decideMissing(audit.tripId, bill: true),
        '${peso.format(m.amount)} added to ${audit.plateNumber}\'s fees.')) {
      onDecided();
    }
  }

  Future<void> _clear(BuildContext context) async {
    final repo = context.read<OversightRepository>();
    final reason = await askText(
      context,
      title: 'Clear the missing 15 %?',
      intro: 'Nothing is charged to ${audit.plateNumber}. Your reason is kept with the trip. This trip can be '
          'decided only once.',
      label: 'Reason',
      confirmLabel: 'Clear',
    );
    if (reason == null || reason.trim().isEmpty || !context.mounted) return;
    if (await runAction(context, () => repo.decideMissing(audit.tripId, bill: false, reason: reason.trim()),
        'Cleared. Nothing is charged.')) {
      onDecided();
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = audit.missing!;
    final text = Theme.of(context).textTheme;
    const fig = [FontFeature.tabularFigures()];
    Widget row(String label, String value, {String? note, Color? colour}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                if (note != null) Text(note, style: text.bodySmall),
              ]),
            ),
            const SizedBox(width: AppSpacing.md),
            Text(value, style: text.titleMedium?.copyWith(fontFeatures: fig, color: colour)),
          ]),
        );
    final people = m.people;
    final from = [
      if ((m.atDeparture ?? 0) > 0) '${m.atDeparture} at the terminal',
      if ((m.onTheRoad ?? 0) > 0) '${m.onTheRoad} picked up on the road',
    ].join(', ');
    final notes = [
      if (people == null) 'No camera watched this trip, so nobody can say.',
      if (people != null && people > 0) '${_people(people)} not on the list: $from',
      if (people == 0) 'The camera saw nobody who was not on the list.',
      if (m.watched == 'part') 'The camera was out for part of the trip, so there may be more.',
      if (m.explained > 0) '${_people(m.explained)} explained by the Dispatcher, not counted.',
      if (people != null && people > 0 && m.amount == null) 'This route has no price, so there is no amount.',
    ].join(' ');
    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: m.canDecide ? AppColors.warning.withValues(alpha: 0.5) : AppColors.divider),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('A2Z\'s 15 %', style: text.titleSmall),
        row('By the passenger list', peso.format(m.listedShare),
            note: '${m.listedPassengers} paid passenger${m.listedPassengers == 1 ? '' : 's'}'
                '${m.paymentStatus == 'paid' ? ', received by the Cashier' : ', not yet received'}'),
        const Divider(height: AppSpacing.md),
        row('Missing, by the camera', people == null ? 'Not known' : peso.format(m.amount ?? 0),
            note: notes,
            colour: people == null
                ? AppColors.textMuted
                : people > 0 && m.decision == null
                    ? AppColors.warning
                    : null),
        if (m.decision == 'billed')
          FactLine(Icons.receipt_long_outlined,
              '${peso.format(m.decidedAmount)} for ${_people(m.decidedPeople ?? 0)} added to the van\'s fees by '
              '${m.decidedBy ?? 'the Terminal Manager'}, ${_when.format(m.decidedAt!)}.'
              '${m.reason == null ? '' : ' ${m.reason}'}')
        else if (m.decision == 'cleared')
          FactLine(Icons.check_circle_outline,
              'Cleared by ${m.decidedBy ?? 'the Terminal Manager'}, ${_when.format(m.decidedAt!)}: ${m.reason}')
        else if (m.canDecide)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: Wrap(alignment: WrapAlignment.end, spacing: AppSpacing.sm, runSpacing: AppSpacing.sm, children: [
              OutlinedButton(onPressed: () => _clear(context), child: const Text('Clear, with a reason')),
              FilledButton.icon(
                onPressed: () => _bill(context),
                icon: const Icon(Icons.add_card_outlined, size: 18),
                label: Text('Add ${peso.format(m.amount)} to the van\'s fees'),
              ),
            ]),
          )
        else if ((people ?? 0) > 0 && audit.status == 'departed')
          const FactLine(Icons.schedule, 'You can decide once the trip has arrived.'),
      ]),
    );
  }
}

class _TripAuditPanel extends StatelessWidget {
  const _TripAuditPanel({required this.audit, required this.onDecided});
  final TripAudit audit;
  final VoidCallback onDecided;

  static final _time = DateFormat('h:mm:ss a');

  @override
  Widget build(BuildContext context) {
    final a = audit;
    final text = Theme.of(context).textTheme;
    final pending = a.unlisted.where((u) => u.resolution == 'pending').length;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.xl),
      decoration: BoxDecoration(
        color: AppColors.surfaceRaised,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: a.departedWithMore != null ? AppColors.danger.withValues(alpha: 0.4) : AppColors.divider),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(color: AppColors.textPrimary, borderRadius: BorderRadius.circular(6)),
            child: Text(a.plateNumber ?? 'No van',
                style: const TextStyle(color: AppColors.onFill, fontWeight: FontWeight.w800, fontSize: 13, letterSpacing: 0.5)),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(a.tripLabel, style: text.titleSmall),
              if (a.routeName != null) Text(cameraName(a.routeName), style: text.bodySmall),
              Text('Operator ${a.operatorName ?? '—'}${a.operatorLicence == null ? '' : ', licence ${a.operatorLicence}'}'
                  ', ${a.cameraOnly ? 'camera only, no Dispatcher' : 'Dispatcher ${a.dispatcherName ?? 'none'}'}', style: text.bodySmall),
            ]),
          ),
          StatusBadge.trip(a.status),
        ]),
        const SizedBox(height: AppSpacing.md),
        Wrap(spacing: AppSpacing.xs, runSpacing: AppSpacing.xs, children: [
          if (a.missing case final m? when m.canDecide)
            StatusBadge('${peso.format(m.amount)} missing', tone: Tone.warning),
          if (a.departedWithMore != null) const StatusBadge('More aboard than listed', tone: Tone.danger),
          if (pending > 0) StatusBadge('$pending boarding${pending == 1 ? '' : 's'} not resolved', tone: Tone.warning),
          if (a.unlisted.isNotEmpty && pending == 0)
            const StatusBadge('Every boarding resolved', tone: Tone.success),
          if (a.capacityAlerts.isNotEmpty) const StatusBadge('Above the van\'s seats', tone: Tone.warning),
        ]),
        if (a.departedWithMore != null) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(a.departedWithMore!, style: text.bodyMedium?.copyWith(color: AppColors.danger)),
        ],
        if (a.missing != null) ...[
          const SizedBox(height: AppSpacing.md),
          _MissingBox(audit: a, onDecided: onDecided),
        ],
        // The door camera's record and whether it is intact (the
        // reference's evidence block, with what the phones really sent).
        if (a.chainEvents > 0) const SizedBox(height: AppSpacing.md),
        if (a.chainEvents > 0) Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(color: AppColors.textPrimary, borderRadius: BorderRadius.circular(AppRadius.md)),
          child: Row(children: [
            Icon(a.chainVerified ? Icons.verified_outlined : Icons.gpp_bad_outlined,
                size: 18, color: a.chainVerified ? AppColors.edge : const Color(0xFFFCA5A5)),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                // Plain words (12 Nov): the check underneath is a hash
                // chain over the door events, but the office reads only
                // what it means for trusting the count.
                a.chainVerified
                    ? 'Door camera record: someone got on or off ${a.chainEvents == 1 ? 'once' : '${a.chainEvents} times'}, '
                        'as the van\'s phone saw it. The record is untouched: nothing was changed or removed.'
                    : 'Door camera record changed: from entry ${a.chainBrokenAt} on, it is not what the phone sent. '
                        'Do not rely on the count from there.',
                style: const TextStyle(color: AppColors.onFill, fontSize: 13),
              ),
            ),
          ]),
        ),
        if (a.unlisted.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.lg),
          Text('Boardings not on the passenger list (${a.unlisted.length})', style: text.titleSmall),
          if (a.crewAboard)
            Text('The Dispatcher marked themselves crew: one of these boardings is theirs.', style: text.bodySmall),
          const SizedBox(height: AppSpacing.xs),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.xs),
            decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(AppRadius.md)),
            child: Column(children: [for (final u in a.unlisted) _UnlistedRow(boarding: u)]),
          ),
        ],
        if (a.capacityAlerts.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.lg),
          Text('Above the van\'s seats (${a.capacityAlerts.length})', style: text.titleSmall),
          const SizedBox(height: AppSpacing.xs),
          for (final c in a.capacityAlerts)
            FactLine(Icons.groups_outlined,
                '${_time.format(c.at)}: ${c.aboard} aboard, ${c.capacity} seats, ${c.place ?? 'place not known'}',
                colour: AppColors.warning),
        ],
      ]),
    );
  }
}

class _UnlistedRow extends StatelessWidget {
  const _UnlistedRow({required this.boarding});
  final UnlistedBoarding boarding;

  static final _time = DateFormat('h:mm:ss a');

  @override
  Widget build(BuildContext context) {
    final u = boarding;
    final text = Theme.of(context).textTheme;
    final (badge, detail) = switch (u.resolution) {
      'listed' => (const StatusBadge('Listed', tone: Tone.success),
          'Added to the list${u.listedDestination != null ? ', to ${u.listedDestination}' : ''}'),
      'explained' => (const StatusBadge('Reason given', tone: Tone.info), '"${u.note ?? ''}"'),
      _ => (const StatusBadge('Not resolved', tone: Tone.danger), 'Neither listed nor explained'),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(children: [
        SizedBox(width: 100, child: Text(_time.format(u.at), style: text.bodySmall)),
        SizedBox(width: 130, child: Align(alignment: Alignment.centerLeft, child: badge)),
        Expanded(
          child: Text('$detail${u.resolvedBy != null ? ' · ${u.resolvedBy}' : ''}', style: text.bodyMedium),
        ),
        SizedBox(
          width: 170,
          child: Align(
            alignment: Alignment.centerRight,
            child: u.hasSnapshot
                ? TextButton.icon(
                    onPressed: () => _showStill(context),
                    icon: const Icon(Icons.photo_outlined, size: 18),
                    label: const Text('View blurred still'),
                  )
                : Text(u.snapshotDeleted ? 'Still deleted (retention)' : 'No still received',
                    style: text.bodySmall),
          ),
        ),
      ]),
    );
  }

  Future<void> _showStill(BuildContext context) async {
    final oversight = context.read<OversightRepository>();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Boarding at ${_time.format(boarding.at)}'),
        content: SizedBox(
          width: 520,
          child: FutureBuilder(
            future: oversight.snapshot(boarding.eventId),
            builder: (_, snap) {
              if (snap.hasError) {
                final e = snap.error;
                return Text(e is ApiException ? e.message : 'The still could not be loaded.');
              }
              if (!snap.hasData) {
                return const SizedBox(height: 200, child: Center(child: CircularProgressIndicator()));
              }
              return Column(mainAxisSize: MainAxisSize.min, children: [
                Image.memory(snap.data!, fit: BoxFit.contain),
                const SizedBox(height: AppSpacing.sm),
                Text('Faces are blurred on the phone. Shown to the Terminal Manager only.',
                    style: Theme.of(ctx).textTheme.bodySmall),
              ]);
            },
          ),
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
      ),
    );
  }
}
