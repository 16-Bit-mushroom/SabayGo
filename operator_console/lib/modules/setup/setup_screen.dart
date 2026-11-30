import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/design/components/components.dart';
import '../../core/design/tokens.dart';
import '../../data/repositories/device_repository.dart';
import '../../data/repositories/dispatch_repository.dart';
import '../../data/repositories/fleet_repository.dart';
import '../../data/repositories/policy_repository.dart';
import '../../data/repositories/route_repository.dart';
import '../../data/repositories/schedule_repository.dart';
import '../../viewmodels/auth_provider.dart';
import '../phones/phones_screen.dart';
import '../policy_editor/screens/policy_editor_screen.dart';
import 'fares_step.dart';
import 'operators_vans_step.dart';
import 'routes_step.dart';
import 'setup_status.dart';
import 'staff_step.dart';
import 'terminals_step.dart';

/// Setup: everything A2Z needs before the first trip, on one page (UI
/// redesign v3). The steps are a pila -- the terminal's van queue -- in
/// the order the system needs them, and the head of the queue is what to
/// do now. Each step's records are entered beside its list, so a first-day
/// set-up never jumps between pages; the same page serves later edits.
///
/// Done, to do and blocked are read from the database, never assumed: a
/// list that could not be read says so instead of passing as empty.
class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key, required this.onOpenTimetable});

  /// A step another page asked Setup to open on (12 Nov: the Timetable's
  /// "Add a new route" lands on Setup › Route, not on whatever step Setup
  /// last showed). Read once when Setup opens, then cleared.
  static SetupStep? requested;

  /// With [requested]: open that step's add form too.
  static bool requestAdd = false;

  /// The timetable lives in the Trips area (11 Nov); the set-up queue's
  /// Timetable step opens it there.
  final VoidCallback onOpenTimetable;

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  late final bool _manager = context.read<AuthProvider>().profile?.role.isManager ?? false;
  late final List<SetupStep> _steps = [
    for (final s in SetupStep.values)
      if (_manager || !s.managerOnly) s,
  ];
  SetupFacts? _facts;
  SetupStep? _step;

  /// The requested step opens with its add form, the first time only.
  bool _addOnOpen = false;

  @override
  void initState() {
    super.initState();
    if (SetupScreen.requested case final s?) {
      if (_steps.contains(s)) {
        _step = s;
        _addOnOpen = SetupScreen.requestAdd;
      }
      SetupScreen.requested = null;
      SetupScreen.requestAdd = false;
    }
    _count();
  }

  /// Reads what each step judges by. One list failing blanks its own step.
  Future<void> _count() async {
    final routeRepo = context.read<RouteRepository>();
    final dispatch = context.read<DispatchRepository>();
    final fleet = context.read<FleetRepository>();
    final schedule = context.read<ScheduleRepository>();
    final devices = context.read<DeviceRepository>();
    final policies = context.read<PolicyRepository>();
    Future<T?> attempt<T>(Future<T> f) => f.then<T?>((v) => v).catchError((_) => null);
    Future<T?> managerOnly<T>(Future<T> Function() f) => _manager ? attempt(f()) : Future<T?>.value(null);

    final r = await Future.wait([
      managerOnly(routeRepo.terminals),
      attempt(dispatch.listRoutes()),
      attempt(fleet.listOperators()),
      attempt(fleet.listVans()),
      attempt(fleet.listCrew()),
      managerOnly(schedule.listTemplates),
      attempt(devices.list()),
      managerOnly(policies.list),
    ]);
    final routes = r[1] as List<RouteSummary>?;
    final fares = <String, List<Fare>>{};
    if (_manager && routes != null) {
      final lists = await Future.wait([for (final x in routes) attempt(routeRepo.fares(x.routeId))]);
      for (var i = 0; i < routes.length; i++) {
        if (lists[i] != null) fares[routes[i].routeId] = lists[i]!;
      }
    }
    if (!mounted) return;
    setState(() {
      _facts = SetupFacts(
        terminals: r[0] as List<Terminal>?,
        routes: routes,
        fares: fares,
        operators: r[2] as List<OperatorRecord>?,
        vans: r[3] as List<Van>?,
        crew: r[4] as List<StaffMember>?,
        templates: r[5] as List<ScheduleTemplate>?,
        phones: r[6] as List<Phone>?,
        policies: r[7] as List<Policy>?,
      );
      _step ??= _head ?? _steps.first;
    });
  }

  StepStatus _status(SetupStep s) =>
      _facts?.of(s) ?? const StepStatus(SetupState.todo, 'Counting…');

  /// The first required step not done: what to do now. Null when every
  /// required step is done.
  SetupStep? get _head {
    if (_facts == null) return null;
    for (final s in _steps) {
      if (!s.optional && _status(s).state != SetupState.done) return s;
    }
    return null;
  }

  void _open(SetupStep s) {
    setState(() {
      _step = s;
      _addOnOpen = false;
    });
    _count();
  }

  Widget _body(SetupStep step) => switch (step) {
        SetupStep.terminals => TerminalsStep(onChanged: _count),
        SetupStep.route => RoutesStep(onChanged: _count, onOpenStep: _open, startAdding: _addOnOpen),
        SetupStep.fares => FaresStep(onChanged: _count, onOpenStep: _open),
        SetupStep.operatorsVans => OperatorsVansStep(onChanged: _count),
        SetupStep.staff => StaffStep(onChanged: _count),
        // One home for the timetable: the Trips area, beside the trips it
        // makes. The queue only points there while set-up is under way.
        SetupStep.timetable => Panel(
            child: EmptyState(
              icon: Icons.event_repeat,
              title: 'Trip schedules are kept with the trips',
              hint: 'Add them on Trips › Trip Schedules. This step is done as soon as one is in use.',
              action: FilledButton.icon(
                onPressed: widget.onOpenTimetable,
                icon: const Icon(Icons.open_in_new, size: 18),
                label: const Text('Open Trip Schedules'),
              ),
            ),
          ),
        SetupStep.phones => PhonesScreen(onChanged: _count),
        SetupStep.rules => const PolicyEditorScreen(),
      };

  @override
  Widget build(BuildContext context) {
    final step = _step;
    final head = _head;
    final required = [for (final s in _steps) if (!s.optional) s];
    final done = required.where((s) => _status(s).state == SetupState.done).length;
    // The Cashier's queue holds only their own steps, so "ready" is the
    // Terminal Manager's to see.
    final ready = _manager && _facts != null && head == null;
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.xxl),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        PageHeader(
          title: 'Setup',
          description: !_manager
              ? 'The vans, staff and phones on A2Z\'s roster. The Terminal Manager keeps the terminals, '
                  'route and fares.'
              : ready
                  ? 'The cooperative\'s records. They change rarely: the day\'s work is on Trips and Money.'
                  : 'Everything A2Z needs before the first trip: $done of ${required.length} done. '
                      'A tab with a dot still needs something; Next opens it.',
          actions: [
            if (!ready && head != null && head != step)
              OutlinedButton.icon(
                onPressed: () => _open(head),
                icon: const Icon(Icons.arrow_forward, size: 18),
                label: Text('Next: ${head.label}'),
              ),
          ],
        ),
        Expanded(
          // The steps as tabs across the top, always (30 Nov: the numbered
          // queue on the left that showed while a step was unfinished moved
          // the whole menu the moment a record went, a phone retired). A
          // step with something left to do carries the ochre dot and says
          // what in its tooltip; the header counts the steps done and
          // offers Next.
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _RecordTabs(
              steps: [for (final s in _steps) if (s != SetupStep.timetable) s],
              status: _status,
              selected: step,
              onOpen: _open,
              counted: _facts != null,
            ),
            if (_manager && !(_facts?.sosNumbersSet ?? true))
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.md),
                child: Row(children: [
                  Icon(Icons.warning_amber_rounded, size: 18, color: AppColors.warning),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text('Emergency texts are off: no SOS numbers are set. An SOS is still recorded, '
                        'but nobody is texted.', style: Theme.of(context).textTheme.bodySmall),
                  ),
                  TextButton(onPressed: () => _open(SetupStep.rules), child: const Text('Set the SOS numbers')),
                ]),
              ),
            const SizedBox(height: AppSpacing.lg),
            // The tabs and the open step are separate stops for Tab.
            Expanded(
              child: FocusTraversalGroup(
                child: step == null
                    ? const Center(child: CircularProgressIndicator())
                    : KeyedSubtree(key: ValueKey(step), child: _body(step)),
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}

/// Set-up done: the records as tabs across the top, each with what it
/// holds in its tooltip; the selected one underlined in green, as the
/// Trips area's tabs are.
class _RecordTabs extends StatelessWidget {
  const _RecordTabs({
    required this.steps,
    required this.status,
    required this.selected,
    required this.onOpen,
    required this.counted,
  });
  final List<SetupStep> steps;
  final StepStatus Function(SetupStep) status;
  final SetupStep? selected;
  final ValueChanged<SetupStep> onOpen;

  /// The steps' records have been read: until then no tab is marked, so
  /// the dots do not flash on every tab while Setup is counting.
  final bool counted;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.divider))),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final s in steps)
            Builder(builder: (context) {
              final on = s == selected;
              final st = status(s);
              final warn = counted && (st.warning || st.state == SetupState.todo || st.state == SetupState.blocked);
              return _RecordTab(label: s.label, note: st.note, on: on, warn: warn, onTap: () => onOpen(s));
            }),
        ]),
      ),
    );
  }
}

/// One record tab. Under the pointer the label sits on the see-through
/// wash and a faint underline previews where the selected bar will be;
/// selected, the bar is solid green and the label bold. 48 px high, the
/// whole pill the target. A record with something left to do carries the
/// ochre dot and says what in its tooltip.
class _RecordTab extends StatefulWidget {
  const _RecordTab({required this.label, required this.note, required this.on, required this.warn, required this.onTap});
  final String label;
  final String note;
  final bool on;
  final bool warn;
  final VoidCallback onTap;

  @override
  State<_RecordTab> createState() => _RecordTabState();
}

class _RecordTabState extends State<_RecordTab> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final speed = still ? Duration.zero : AppDuration.quick;
    final on = widget.on;
    return Tooltip(
      message: widget.note,
      waitDuration: const Duration(milliseconds: 500),
      child: Semantics(
        button: true,
        selected: on,
        label: '${widget.label}${widget.warn ? ', needs attention: ${widget.note}' : ''}',
        excludeSemantics: true,
        child: Padding(
          padding: const EdgeInsets.only(right: AppSpacing.xs),
          child: InkWell(
            onTap: widget.onTap,
            onHover: (h) => setState(() => _hover = h),
            hoverColor: Colors.transparent,
            borderRadius: BorderRadius.circular(AppRadius.sm),
            child: AnimatedContainer(
              duration: speed,
              constraints: const BoxConstraints(minHeight: AppSizing.minTouchTarget),
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
              decoration: BoxDecoration(
                color: _hover && !on ? AppColors.hoverWash : Colors.transparent,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(AppRadius.sm)),
                border: Border(
                  bottom: BorderSide(
                    color: on ? AppColors.primary : (_hover ? AppColors.primary.withValues(alpha: 0.35) : Colors.transparent),
                    width: 2.5,
                  ),
                ),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                AnimatedDefaultTextStyle(
                  duration: speed,
                  style: text.bodyMedium!.copyWith(
                      fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                      color: on || _hover ? AppColors.primary : AppColors.textPrimary),
                  child: Text(widget.label),
                ),
                if (widget.warn) ...[
                  const SizedBox(width: 6),
                  Container(
                      width: 7,
                      height: 7,
                      decoration: const BoxDecoration(color: AppColors.warning, shape: BoxShape.circle)),
                ],
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
