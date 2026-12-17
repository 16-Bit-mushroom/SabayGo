import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/design/components/components.dart';
import '../../core/design/tokens.dart';
import '../../core/network/api_exception.dart';
import '../../data/repositories/device_repository.dart';
import '../../data/repositories/dispatch_repository.dart';
import '../../viewmodels/auth_provider.dart';
import '../setup/step_frame.dart';

/// Phones (brief 5.5): A2Z's pool of in-van phones. The Terminal Manager
/// adds a phone (its token is shown once) and retires it; the office checks
/// a phone out to a Dispatcher and van after the setup check, and records
/// its return and condition. The phone's last report shows here: battery,
/// temperature, camera and GPS.
class PhonesScreen extends StatefulWidget {
  const PhonesScreen({super.key, this.onChanged});

  /// Setup's queue counts again when a phone is added or retired.
  final VoidCallback? onChanged;

  @override
  State<PhonesScreen> createState() => _PhonesScreenState();
}

class _PhonesScreenState extends State<PhonesScreen> {
  late final DeviceRepository _devices = context.read<DeviceRepository>();
  List<Phone>? _phones;
  bool _loading = true;
  int _blank = 0;
  String? _error;

  /// Which phones show: those in use (in the office or out with a van), or
  /// the retired ones, whose records stay (30 Nov).
  String _show = 'active';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      // Retired phones stay on the page, behind the Retired filter.
      final phones = await _devices.list(includeRetired: true);
      if (mounted) setState(() => _phones = phones);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final manager = context.read<AuthProvider>().profile?.role.isManager ?? false;
    final phones = _phones ?? const <Phone>[];
    final active = [for (final p in phones) if (p.status != 'retired') p];
    final retired = [for (final p in phones) if (p.status == 'retired') p];
    final shown = _show == 'retired' ? retired : active;
    return StepFrame(
      title: 'Phones',
      description: 'The phones that ride in the vans. Add each phone once and enter its set-up code in its app, '
          'run its checklist, then check it out to a Dispatcher and van.',
      actions: [RefreshButton(onPressed: _load, busy: _loading)],
      list: _loading && _phones == null
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? LoadError(message: _error!, onRetry: _load)
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  // The same switch as Operators & vans, with the count on each side.
                  SegmentedButton<String>(
                    segments: [
                      ButtonSegment(value: 'active', label: Text('Active (${active.length})')),
                      ButtonSegment(value: 'retired', label: Text('Retired (${retired.length})')),
                    ],
                    selected: {_show},
                    showSelectedIcon: false,
                    onSelectionChanged: (v) => setState(() => _show = v.first),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Expanded(
                    child: shown.isEmpty
                        ? _show == 'retired'
                            ? const EmptyState(
                                icon: Icons.phone_android,
                                title: 'No retired phones',
                                hint: 'A phone retired here stays on this list, with its records.')
                            : EmptyState(
                                icon: Icons.phone_android,
                                title: 'No phones in use',
                                hint: manager
                                    ? 'Press Add phone above. Its set-up code is shown once.'
                                    : 'The Terminal Manager adds each phone once.')
                        : ListView.separated(
                            itemCount: shown.length,
                            separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.md),
                            itemBuilder: (_, i) => _PhoneCard(phone: shown[i], manager: manager, onChanged: _changed),
                          ),
                  ),
                ]),
      addLabel: 'Add phone',
      addForm: manager ? SidePanel(title: 'Add phone', child: _AddPhoneForm(key: ValueKey(_blank), onSave: _add)) : null,
    );
  }

  Future<void> _changed() async {
    await _load();
    widget.onChanged?.call();
  }

  Future<void> _add(String model, String android) async {
    String? token;
    final ok = await runAction(
        context, () async => token = await _devices.add(model: model, android: android), 'Phone added.');
    if (!ok || !mounted) return;
    await showToken(context, token!);
    setState(() => _blank++);
    await _changed();
  }
}

/// The phone's token, shown once: it goes into the phone's app now.
Future<void> showToken(BuildContext context, String token) => showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        icon: Icon(Icons.key, color: AppColors.warning),
        title: const Text('The phone\'s set-up code'),
        content: SizedBox(
          width: 460,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Enter it in the phone\'s app now. It is shown only this once and the system '
                'does not keep a readable copy. Make a new one if it is lost.'),
            const SizedBox(height: AppSpacing.md),
            SelectableText(token, style: const TextStyle(fontFamily: 'monospace', fontSize: 15)),
          ]),
        ),
        actions: [
          TextButton.icon(
            onPressed: () => Clipboard.setData(ClipboardData(text: token)),
            icon: const Icon(Icons.copy, size: 18),
            label: const Text('Copy'),
          ),
          FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Done')),
        ],
      ),
    );

class _PhoneCard extends StatelessWidget {
  const _PhoneCard({required this.phone, required this.manager, required this.onChanged});
  final Phone phone;
  final bool manager;
  final VoidCallback onChanged;

  static final _when = DateFormat('d MMM, h:mm a');
  static final _clock = DateFormat('h:mm a');

  @override
  Widget build(BuildContext context) {
    final p = phone;
    final out = p.checkout;
    final badge = switch (p.status) {
      'checked_out' => const StatusBadge('Out with a van', tone: Tone.info),
      'retired' => const StatusBadge('Retired'),
      _ => const StatusBadge('In the office', tone: Tone.success),
    };
    final report = p.status == 'retired'
        ? 'Retired: out of the pool for good. Its records stay.'
        : p.lastReportAt == null
        ? 'No report yet'
        : [
            'Last report ${_when.format(p.lastReportAt!)}',
            if (p.batteryPct != null) 'battery ${p.batteryPct} %',
            if (p.batteryTempC != null) '${p.batteryTempC!.toStringAsFixed(1)} °C',
            if (p.cameraOk != null) p.cameraOk! ? 'camera working' : 'camera NOT working',
            if (p.gpsOk != null) p.gpsOk! ? 'GPS working' : 'GPS NOT working',
          ].join(' · ');
    return Panel(
      title: [p.model, if (p.androidVersion != null) 'Android ${p.androidVersion}'].join(' · '),
      icon: Icons.phone_android,
      trailing: badge,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // The trip the phone counts for, as the server files its door
        // events, with that trip's van and Dispatcher, said once (28 Nov:
        // a van and a Dispatcher of the phone's own could disagree with it).
        if (out != null) ...[
          if (p.countingFor?.routeName case final route?) FactLine(Icons.videocam_outlined, cameraName(route)),
          if (p.countingFor case final t?)
            FactLine(Icons.airport_shuttle_outlined,
                'Counting for ${_clock.format(t.departure)} · ${t.label} · ${out.plateNumber}'
                '${t.cameraOnly ? ' · camera only, no Dispatcher' : t.dispatcherName != null ? ' · Dispatcher ${t.dispatcherName}' : ''}')
          else
            FactLine(Icons.airport_shuttle_outlined,
                'On ${out.plateNumber}, which has no trip now: its counts wait for the van\'s next trip.'),
          FactLine(Icons.schedule, 'Out since ${_when.format(out.at)}'),
          if (p.countingFor?.dispatcherId case final d? when d != out.dispatcherId)
            FactLine(
                Icons.warning_amber_rounded,
                '${out.dispatcherName == null ? 'Taken out with no Dispatcher, and this trip has one' : 'Taken out by ${out.dispatcherName}, not this trip\'s Dispatcher'}. Record the return and '
                'check it out with the trip to match.',
                colour: AppColors.warning),
        ],
        FactLine(Icons.monitor_heart_outlined, report,
            colour: p.silent && p.status == 'checked_out' ? AppColors.danger : null),
        if (p.silent && p.status == 'checked_out')
          FactLine(Icons.wifi_off, 'Silent: no report within the set gap. The trip may go Unaudited.',
              colour: AppColors.danger),
        const SizedBox(height: AppSpacing.sm),
        Wrap(spacing: AppSpacing.sm, children: [
          if (p.status == 'in_office')
            FilledButton.tonalIcon(
              onPressed: () => _checkout(context),
              icon: const Icon(Icons.outbox_outlined, size: 18),
              label: const Text('Check out'),
            ),
          if (p.status == 'checked_out')
            FilledButton.tonalIcon(
              onPressed: () => _return(context),
              icon: const Icon(Icons.move_to_inbox_outlined, size: 18),
              label: const Text('Record return'),
            ),
          if (manager && p.status != 'retired') ...[
            OutlinedButton(onPressed: () => _newToken(context), child: const Text('New set-up code')),
            if (p.status == 'in_office')
              OutlinedButton(
                onPressed: () => _retire(context),
                style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
                child: const Text('Retire'),
              ),
          ],
        ]),
      ]),
    );
  }

  Future<void> _checkout(BuildContext context) async {
    final devices = context.read<DeviceRepository>();
    final tripId = await showDialog<String>(context: context, builder: (_) => const _CheckoutDialog());
    if (tripId == null || !context.mounted) return;
    var warnings = const <String>[];
    final ok = await runAction(context, () async {
      warnings = await devices.checkout(phone.deviceId, tripId: tripId);
    }, 'Phone checked out.');
    if (!ok || !context.mounted) return;
    onChanged();
    if (warnings.isEmpty) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: Icon(Icons.warning_amber_rounded, color: AppColors.warning),
        title: const Text('Checked out, with warnings'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final w in warnings) Padding(padding: const EdgeInsets.only(bottom: AppSpacing.sm), child: Text('• $w')),
        ]),
        actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
      ),
    );
  }

  Future<void> _return(BuildContext context) async {
    final devices = context.read<DeviceRepository>();
    final note = await askText(context,
        title: 'Record the phone\'s return',
        intro: 'The phone is back in the office. Note its condition.',
        label: 'Condition',
        confirmLabel: 'Record return',
        required: false);
    if (note == null || !context.mounted) return;
    if (await runAction(context, () => devices.giveBack(phone.deviceId, note: note), 'Return recorded.')) {
      onChanged();
    }
  }

  Future<void> _newToken(BuildContext context) async {
    final devices = context.read<DeviceRepository>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Make a new set-up code?'),
        content: const Text('The phone\'s old code stops working at once. Enter the new one in the '
            'phone\'s app.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Make new code')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    String? token;
    if (await runAction(context, () async => token = await devices.reissueToken(phone.deviceId),
            'New set-up code made.') &&
        context.mounted) {
      await showToken(context, token!);
    }
  }

  Future<void> _retire(BuildContext context) async {
    final devices = context.read<DeviceRepository>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Retire this phone?'),
        content: const Text('It leaves the pool for good and uploads nothing more. Its records stay.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger, foregroundColor: AppColors.onFill),
            child: const Text('Retire'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    if (await runAction(context, () => devices.retire(phone.deviceId), 'Phone retired.')) onChanged();
  }
}

/// A phone for the pool: its model, and the Android version if known.
class _AddPhoneForm extends StatefulWidget {
  const _AddPhoneForm({super.key, required this.onSave});
  final Future<void> Function(String model, String android) onSave;

  @override
  State<_AddPhoneForm> createState() => _AddPhoneFormState();
}

class _AddPhoneFormState extends State<_AddPhoneForm> {
  final _model = TextEditingController();
  final _android = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _model.dispose();
    _android.dispose();
    super.dispose();
  }

  Future<void> _save(bool _) async {
    setState(() => _busy = true);
    await widget.onSave(_model.text.trim(), _android.text.trim());
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(
        controller: _model,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(labelText: 'Model', hintText: 'realme 8 5G'),
      ),
      const SizedBox(height: AppSpacing.md),
      TextField(controller: _android, decoration: const InputDecoration(labelText: 'Android version (optional)')),
      const SizedBox(height: AppSpacing.sm),
      Text('Its set-up code is shown once, right after it is added: have the phone at hand.',
          style: Theme.of(context).textTheme.bodySmall),
      FormButtons(
        adding: false,
        busy: _busy,
        saveLabel: 'Add phone',
        onSave: _model.text.trim().length >= 2 ? _save : null,
      ),
    ]);
  }
}

/// One choice: the trip the phone goes with. Its van and its Dispatcher
/// come from the trip, so the phone can never be out with a van or a
/// Dispatcher the trip does not have (28 Nov).
class _CheckoutDialog extends StatefulWidget {
  const _CheckoutDialog();

  @override
  State<_CheckoutDialog> createState() => _CheckoutDialogState();
}

class _CheckoutDialogState extends State<_CheckoutDialog> {
  static final _clock = DateFormat('h:mm a');
  List<TripBoardEntry>? _ready;
  int _notReady = 0;
  String? _trip;
  String? _error;

  @override
  void initState() {
    super.initState();
    context.read<DispatchRepository>().tripBoard(DateTime.now()).then((trips) {
      if (!mounted) return;
      final live = [for (final t in trips) if (t.status != 'completed' && t.status != 'cancelled') t];
      setState(() {
        _ready = [for (final t in live) if (t.isAssigned) t]
          ..sort((a, b) => a.departureDatetime.compareTo(b.departureDatetime));
        _notReady = live.length - _ready!.length;
      });
    }, onError: (Object e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : '$e');
    });
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return AlertDialog(
      title: const Text('Check out the phone'),
      content: SizedBox(
        width: 460,
        child: _error != null
            ? Text(_error!)
            : _ready == null
                ? const SizedBox(height: 80, child: Center(child: CircularProgressIndicator()))
                : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Do the setup check first: auto-launch on, battery optimisation off, '
                        'location allowed all the time, the camera clear.'),
                    const SizedBox(height: AppSpacing.md),
                    if (_ready!.isEmpty)
                      Text('No trip today has a van and a Dispatcher yet. Give one on Trips first: '
                          'the phone goes with the trip\'s van and Dispatcher.', style: text.bodyMedium)
                    else
                      DropdownButtonFormField<String>(
                        initialValue: _trip,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Trip'),
                        items: [
                          for (final t in _ready!)
                            DropdownMenuItem(
                              value: t.tripId,
                              child: Text(
                                '${_clock.format(t.departureDatetime)} · ${t.plateNumber} · '
                                '${t.cameraOnly ? 'Camera only' : t.dispatcherName ?? ''} · ${t.tripLabel ?? t.routeName}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (v) => setState(() => _trip = v),
                      ),
                    const SizedBox(height: AppSpacing.sm),
                    Text('The phone goes with the trip\'s van and its Dispatcher, or with the van alone when '
                        'the trip is camera only.', style: text.bodySmall),
                    if (_notReady > 0)
                      Text(
                          '$_notReady trip${_notReady == 1 ? '' : 's'} today ${_notReady == 1 ? 'has' : 'have'} no van '
                          'or no Dispatcher yet and ${_notReady == 1 ? 'is' : 'are'} not listed.',
                          style: text.bodySmall),
                  ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: _trip != null ? () => Navigator.pop(context, _trip) : null,
          child: const Text('Check out'),
        ),
      ],
    );
  }
}
