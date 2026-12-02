import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../../core/design/components/app_card.dart';
import '../../core/design/components/empty_state.dart';
import '../../core/design/components/status_chip.dart';
import '../../core/design/tokens.dart';
import '../../core/network/api_client.dart';
import '../../core/network/api_exception.dart';
import '../../data/repositories/tracking_repository.dart';

/// The vans on the road, for a passenger waiting by it (the owner's
/// decision of 1 Dec 2026).
///
/// A van's 15 % is paid at the terminal for a full van, so once it has left
/// the driver may stop for anyone; the passenger waves it down and pays
/// the driver in cash. The map shows every van that has left, each with
/// the seats it has left from its door camera -- or "?" when that camera is
/// not reporting, never a guess. Refreshed every 15 s.
class RoadMapScreen extends StatefulWidget {
  const RoadMapScreen({super.key, this.tiles = true});

  /// Off in widget tests, which have no network for the map's tiles.
  final bool tiles;

  @override
  State<RoadMapScreen> createState() => _RoadMapScreenState();
}

class _RoadMapScreenState extends State<RoadMapScreen> {
  late final TrackingRepository _repo = TrackingRepository(context.read<ApiClient>());
  List<RoadVan>? _vans;
  String? _error;
  Timer? _poll;

  static const _davao = LatLng(7.0731, 125.6128);

  @override
  void initState() {
    super.initState();
    _load();
    _poll = Timer.periodic(const Duration(seconds: 15), (_) => _load());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final vans = await _repo.road();
      if (mounted) {
        setState(() {
          _vans = vans;
          _error = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'The vans could not be loaded. Check your connection.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final vans = _vans;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Vans on the road'),
        actions: [IconButton(tooltip: 'Refresh', onPressed: _load, icon: const Icon(Icons.refresh))],
      ),
      body: SafeArea(
        child: vans == null && _error == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.only(bottom: AppSpacing.section),
                children: [
                  SizedBox(height: 280, child: _map(vans ?? const [])),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(AppSpacing.gutter, AppSpacing.lg, AppSpacing.gutter, AppSpacing.md),
                    child: Text(
                      'Wave a van down and pay the driver in cash. The seats left come from '
                      'the van\'s door camera.',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                  if (_error != null && vans == null)
                    AppEmptyState(
                      icon: Icons.cloud_off,
                      title: 'Could not load the vans',
                      body: _error!,
                      fillViewport: false,
                      action: FilledButton(onPressed: _load, child: const Text('Try again')),
                    )
                  else if (vans!.isEmpty)
                    const AppEmptyState(
                      icon: Icons.airport_shuttle_outlined,
                      title: 'No vans on the road',
                      body: 'A van shows here once it has left the terminal.',
                      fillViewport: false,
                    )
                  else
                    for (final v in vans)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(AppSpacing.gutter, 0, AppSpacing.gutter, AppSpacing.md),
                        child: _VanCard(van: v),
                      ),
                ],
              ),
      ),
    );
  }

  Widget _map(List<RoadVan> vans) {
    final points = [for (final v in vans) LatLng(v.latitude, v.longitude)];
    return FlutterMap(
      options: MapOptions(
        initialCenter: points.isEmpty ? _davao : points.first,
        initialZoom: points.isEmpty ? 9 : 11,
        initialCameraFit: points.length < 2
            ? null
            : CameraFit.coordinates(coordinates: points, padding: const EdgeInsets.all(48), maxZoom: 13),
      ),
      children: [
        if (widget.tiles)
          TileLayer(
            urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
            // OSM's tile policy asks for an identifying agent.
            userAgentPackageName: 'ph.edu.umindanao.sabaygo',
          ),
        MarkerLayer(markers: [
          for (final v in vans)
            Marker(
              point: LatLng(v.latitude, v.longitude),
              width: 84,
              height: 34,
              child: _SeatPill(van: v),
            ),
        ]),
        // Attribution is a licence condition of the tiles (ODbL).
        const RichAttributionWidget(attributions: [TextSourceAttribution('OpenStreetMap contributors')]),
      ],
    );
  }
}

/// The van on the map: its seats left, in a pill.
class _SeatPill extends StatelessWidget {
  const _SeatPill({required this.van});
  final RoadVan van;

  @override
  Widget build(BuildContext context) {
    final left = van.seatsLeft;
    final open = left != null && left > 0;
    final label = switch (left) { null => '?', 0 => 'Full', 1 => '1 seat', final n => '$n seats' };
    return Semantics(
      label: '${van.plateNumber ?? 'Van'}, ${van.seatsLabel}',
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: open ? AppColors.primary : AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.full),
          border: Border.all(color: AppColors.primary, width: 1.5),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        // A marker has a fixed box on the map: at large text the pill's
        // words shrink to fit it rather than spill out (the list below
        // carries the same words at full size).
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.airport_shuttle, size: 16, color: open ? Colors.white : AppColors.primary),
            const SizedBox(width: 4),
            Text(label, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13,
                color: open ? Colors.white : AppColors.primary)),
          ]),
        ),
      ),
    );
  }
}

/// One van in the list: plate and route, where it is, and its seats.
class _VanCard extends StatelessWidget {
  const _VanCard({required this.van});
  final RoadVan van;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final left = van.seatsLeft;
    final tone = left == null ? StatusTone.muted : left == 0 ? StatusTone.warning : StatusTone.success;
    final ago = DateTime.now().difference(van.recordedAt).inMinutes;
    final where = [
      if (van.nearestStopName != null) 'Near ${van.nearestStopName}',
      if (van.nextStopName != null)
        van.nextStopMinutes == null
            ? 'next stop ${van.nextStopName}'
            : 'at ${van.nextStopName} in ${van.nextStopMinutes} min',
    ].join(' · ');
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Text('${van.plateNumber ?? 'Van'} · ${van.routeName}',
                style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: AppSpacing.sm),
          Flexible(child: StatusChip(van.seatsLabel, tone: tone)),
        ]),
        if (where.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(where, style: text.bodyMedium),
        ],
        if (van.isStale) ...[
          const SizedBox(height: AppSpacing.xs),
          Text('Last seen ${ago < 1 ? 'just now' : '$ago min ago'}: it may have moved on.',
              style: text.bodySmall?.copyWith(color: AppColors.warning)),
        ],
      ]),
    );
  }
}
