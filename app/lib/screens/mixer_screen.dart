// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Mixer: one channel strip per track (fader, pan, M/S, inserts, meter) plus the
// master strip. Every control writes straight through to the engine.
import 'package:flutter/material.dart';

import '../state/engine_service.dart';
import '../state/project_model.dart';
import '../state/session_controller.dart';
import '../theme/adaptive.dart';
import '../theme/tokens.dart';
import '../widgets/effect_editor.dart';
import '../state/workspace_presets.dart';
import '../widgets/console.dart';
import '../widgets/rotary_knob.dart';
import '../widgets/workspace_split.dart';

class MixerScreen extends StatelessWidget {
  const MixerScreen({super.key, required this.controller});

  final SessionController controller;

  @override
  Widget build(BuildContext context) {
    final project = controller.project;
    if (project == null) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }
    final meters = controller.meters;

    // Strips and master are two regions of one resizable surface (R-WS-01), so
    // the user can give the master more room on a small phone instead of
    // scrolling past every channel to reach it.
    return WorkspaceSplit(
      layout: WorkspacePresets.mix,
      onLayoutChanged: (layout) => WorkspaceLayoutStore().save(layout),
      builder: (context, region, extent) {
        if (region.id == 'master') {
          return Container(
            width: extent,
            decoration: const BoxDecoration(
              color: DwhColors.background,
              border: Border(
                left: BorderSide(color: DwhColors.graphite, width: 1),
              ),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: _MasterStrip(
                controller: controller,
                bus: project.masterBus,
                meters: meters,
              ),
            ),
          );
        }
        return Column(
          children: [
            Container(
              height: 28,
              padding: const EdgeInsets.symmetric(horizontal: DwhSpacing.md),
              decoration: const BoxDecoration(
                color: DwhColors.surface,
                border: Border(bottom: BorderSide(color: DwhColors.graphite)),
              ),
              child: Row(
                children: [
                  ConsoleLabel('${project.tracks.length} CH'),
                  ConsoleLabel(
                    '${project.settings.sampleRate ~/ 1000} k / '
                    '${project.settings.bitDepth} bit',
                  ),
                ],
              ),
            ),
            Expanded(
              // R-DS-10: the strips need more height than a landscape phone
              // has, so the strip row scrolls vertically as well as
              // horizontally. A single scrollable per axis, nested, keeps both
              // gestures independent instead of fighting in the arena.
              child: SingleChildScrollView(
                child: SizedBox(
                  height: kMixerStripMinHeight + 2 * DwhSpacing.sm,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.all(DwhSpacing.sm),
                    children: [
                      for (var i = 0; i < project.tracks.length; ++i)
                        _ChannelStrip(
                          controller: controller,
                          track: project.tracks[i],
                          meter: i < meters.tracks.length
                              ? meters.tracks[i]
                              : const TrackMeter(
                                  peakDb: -120,
                                  rmsDb: -120,
                                  clipping: false,
                                ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Key on the outermost strip container so tests can measure the real width.
Key ChannelStripKey(String trackId) => Key('mixer-strip-$trackId');

/// The shortest a channel strip may be drawn.
///
/// Derived from its tallest content: the 140 lp fader plus the header, the
/// toggle row, the pan pot and the routing line. Used as a minimum so the strip
/// never compresses its controls on a short landscape viewport.
const double kMixerStripMinHeight = 372;

class _ChannelStrip extends StatelessWidget {
  const _ChannelStrip({
    required this.controller,
    required this.track,
    required this.meter,
  });

  final SessionController controller;
  final TrackModel track;
  final TrackMeter meter;

  /// Opens the parameter editor for one effect (R-FX-04).
  ///
  /// A sheet rather than a route: the mixer stays visible behind it, so a user
  /// sweeping a parameter can see the change in context.
  Future<void> _showEffectEditor(
    BuildContext context,
    TrackModel track,
    EffectModel effect,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: DwhColors.background,
      isScrollControlled: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        maxChildSize: 0.9,
        builder: (context, scrollController) => ListView(
          controller: scrollController,
          padding: const EdgeInsets.all(DwhSpacing.md),
          children: [
            // Rebuilt from the live controller so a sweep updates the readout
            // immediately instead of showing a stale value until reopen.
            ListenableBuilder(
              listenable: controller,
              builder: (context, _) {
                final live = controller.project
                    ?.trackById(track.id)
                    ?.effects
                    .where((e) => e.id == effect.id)
                    .firstOrNull;
                if (live == null) {
                  return Text(
                    'This effect is no longer in the chain.',
                    style: DwhTypography.bodySm.copyWith(
                      color: DwhColors.textSecondary,
                    ),
                  );
                }
                return EffectEditor(
                  controller: controller,
                  trackId: track.id,
                  effect: live,
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // R-MIX-01: the strip width comes from the adaptive contract, never a
    // literal. The spec explicitly rejects a 76 lp strip, which is what this
    // used to be — at that width three toggles and a fader cannot coexist.
    return Container(
      key: ChannelStripKey(track.id),
      width: DwhSpacing.stripMinWidth,
      margin: const EdgeInsets.only(right: DwhSpacing.xs),
      decoration: BoxDecoration(
        color: DwhColors.surface,
        border: Border.all(color: DwhColors.graphite),
      ),
      // R-DS-10: a phone in landscape has ~360 lp of height, and a strip of
      // name, kind, M/S/R, pan pot, fader and meter needs more than that. The
      // strip therefore states its own height rather than inheriting an
      // unbounded one from the horizontal list, and the mixer scrolls to reach
      // the rest. Nothing is clipped and no text is shrunk to make it fit
      // (DS §5 forbids that).
      child: SizedBox(
        height: kMixerStripMinHeight,
        child: Column(
          children: [
            Container(height: 3, color: Color(track.colour)),
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 6, 6, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    track.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: DwhTypography.trackName.copyWith(
                      fontSize: dwhMinFontSize,
                    ),
                  ),
                  Text(
                    track.kindCode,
                    style: DwhTypography.monoSm.copyWith(
                      fontSize: dwhMinFontSize,
                      color: DwhColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ConsoleToggle(
                  label: 'M',
                  selected: track.mute,
                  activeColor: DwhColors.amber,
                  onChanged: (_) => controller.toggleMute(track.id),
                ),
                const SizedBox(width: 4),
                ConsoleToggle(
                  label: 'S',
                  selected: track.solo,
                  onChanged: (_) => controller.toggleSolo(track.id),
                ),
              ],
            ),
            const SizedBox(height: DwhSpacing.sm),
            // inserts
            SizedBox(
              height: 54,
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                children: [
                  for (final effect in track.effects)
                    GestureDetector(
                      key: Key('fx-slot-${track.id}-${effect.id}'),
                      // R-FX-04: tapping the slot opens the parameter editor. It
                      // used to only toggle bypass, which left every parameter
                      // unreachable. Bypass now lives in the editor itself, so one
                      // gesture is not overloaded with two jobs.
                      onTap: () => _showEffectEditor(context, track, effect),
                      onLongPress: () => controller.toggleEffect(
                        track.id,
                        effect.id,
                        !effect.enabled,
                      ),
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 2),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 3,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: effect.enabled
                              ? DwhColors.steel
                              : DwhColors.background,
                          border: Border.all(
                            color: effect.enabled
                                ? DwhColors.primaryBlue
                                : DwhColors.graphite,
                          ),
                        ),
                        child: Text(
                          effect.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: DwhTypography.monoSm.copyWith(
                            fontSize: dwhMinFontSize,
                            color: effect.enabled
                                ? DwhColors.textPrimary
                                : DwhColors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  if (track.effects.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'NO INSERTS',
                        style: DwhTypography.monoSm.copyWith(
                          fontSize: dwhMinFontSize,
                          color: DwhColors.textSecondary,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: DwhSpacing.xs),
            // Pan is a real detented encoder, not a generic slider (Release Spec:
            // functional rotary encoders). One gesture = one undo group.
            RotaryKnob(
              value: track.pan.clamp(-1.0, 1.0),
              min: -1,
              max: 1,
              detent: 0,
              size: 34,
              label: 'PAN',
              onChangeStart: controller.beginEditGroup,
              onChanged: (value) => controller.setTrackPan(track.id, value),
              onChangeEnd: () => controller.scheduleAutosave(
                delay: const Duration(seconds: 1),
              ),
              onReset: () => controller.setTrackPan(track.id, 0),
            ),
            // Sends and output routing: a compact strip under the pan pot that
            // opens the send panel for this channel.
            _SendSummary(
              controller: controller,
              track: track,
              onTap: () => _showSendPanel(context, controller, track),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: DwhSpacing.xs),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    ConsoleFader(
                      valueDb: track.gainDb,
                      height: 140,
                      onChangeStart: controller.beginEditGroup,
                      onChanged: (value) =>
                          controller.setTrackGain(track.id, value),
                      onChangeEnd: () => controller.scheduleAutosave(
                        delay: const Duration(seconds: 1),
                      ),
                      onReset: () => controller.setTrackGain(track.id, 0),
                    ),
                    const SizedBox(width: 4),
                    SizedBox(
                      width: 6,
                      child: ConsoleMeter(
                        peakDb: meter.peakDb,
                        // The engine reports per-track RMS; pass it so the meter
                        // shows a measured average instead of reusing the peak.
                        rmsDb: meter.rmsDb,
                        peakHoldDb: meter.peakHoldDb,
                        clipped: meter.clipping,
                        vertical: true,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Text(
              '${track.gainDb >= 0 ? '+' : ''}${track.gainDb.toStringAsFixed(1)}',
              style: DwhTypography.monoSm.copyWith(fontSize: dwhMinFontSize),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Text(
                track.outputBusId.isEmpty ? 'MSTR' : 'BUS',
                style: DwhTypography.monoSm.copyWith(
                  fontSize: dwhMinFontSize,
                  color: DwhColors.cyan,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shows how many sends a channel has and where its output goes, and opens the
/// send/routing panel. The label reflects real model state, so an unrouted
/// channel says MASTER rather than implying a bus that does not exist.
class _SendSummary extends StatelessWidget {
  const _SendSummary({
    required this.controller,
    required this.track,
    required this.onTap,
  });

  final SessionController controller;
  final TrackModel track;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final active = track.sends.where((s) => s.enabled).length;
    final routed = track.outputBusId.isNotEmpty;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 2),
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
        decoration: BoxDecoration(
          color: DwhColors.surface,
          border: Border.all(
            color: active > 0 ? DwhColors.primaryBlue : DwhColors.graphite,
          ),
        ),
        child: Column(
          children: [
            Text(
              active > 0 ? 'SND $active' : 'SND —',
              style: DwhTypography.monoSm.copyWith(
                fontSize: dwhMinFontSize,
                color: active > 0
                    ? DwhColors.primaryBlue
                    : DwhColors.textSecondary,
              ),
            ),
            Text(
              routed ? 'BUS' : 'MSTR',
              style: DwhTypography.monoSm.copyWith(
                fontSize: dwhMinFontSize,
                color: routed ? DwhColors.amber : DwhColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Send and output-routing panel for one channel.
///
/// Every row here maps to a real engine operation: send level → `update_send`,
/// enable/disable → `update_send`, add → `add_send`, remove → `remove_send`,
/// output → `update_track.output_bus_id`.
Future<void> _showSendPanel(
  BuildContext context,
  SessionController controller,
  TrackModel track,
) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: DwhColors.surface,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheetState) {
        // Read the live model each build so a change made in the sheet is
        // visible immediately rather than after a reopen.
        final live = controller.project?.trackById(track.id) ?? track;
        final buses = controller.routableBuses;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(DwhSpacing.sm),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(live.name, style: DwhTypography.titleSm),
                    Text(
                      'SENDS',
                      style: DwhTypography.labelMd.copyWith(
                        fontSize: dwhMinFontSize,
                        color: DwhColors.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: DwhSpacing.sm),
                // ---- output routing
                ConsoleLabel('OUTPUT'),
                const SizedBox(height: DwhSpacing.xs),
                Wrap(
                  spacing: DwhSpacing.xs,
                  runSpacing: DwhSpacing.xs,
                  children: [
                    _routeChip(
                      label: 'MASTER',
                      selected: live.outputBusId.isEmpty,
                      onTap: () async {
                        await controller.setTrackOutput(live.id, '');
                        setSheetState(() {});
                      },
                    ),
                    for (final bus in buses)
                      _routeChip(
                        label: bus.name.toUpperCase(),
                        selected: live.outputBusId == bus.id,
                        onTap: () async {
                          await controller.setTrackOutput(live.id, bus.id);
                          setSheetState(() {});
                        },
                      ),
                    if (buses.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Text(
                          'No aux buses yet — add one to route this channel.',
                          style: DwhTypography.bodySm.copyWith(
                            fontSize: dwhMinFontSize,
                            color: DwhColors.textSecondary,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: DwhSpacing.sm),
                // ---- sends
                ConsoleLabel('SENDS (${live.sends.length}/8)'),
                const SizedBox(height: DwhSpacing.xs),
                if (live.sends.isEmpty)
                  Text(
                    'No sends. Add one to feed an aux bus.',
                    style: DwhTypography.bodySm.copyWith(
                      fontSize: dwhMinFontSize,
                      color: DwhColors.textSecondary,
                    ),
                  ),
                for (final send in live.sends)
                  Padding(
                    padding: const EdgeInsets.only(bottom: DwhSpacing.xs),
                    child: Row(
                      children: [
                        GestureDetector(
                          onTap: () async {
                            await controller.toggleSend(
                              live.id,
                              send.busId,
                              !send.enabled,
                            );
                            setSheetState(() {});
                          },
                          child: Container(
                            width: 30,
                            height: 30,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: send.enabled
                                  ? DwhColors.primaryBlue
                                  : DwhColors.steel,
                              border: Border.all(color: DwhColors.graphite),
                            ),
                            child: Text(
                              send.enabled ? 'ON' : 'OFF',
                              style: DwhTypography.monoSm.copyWith(
                                fontSize: dwhMinFontSize,
                                color: send.enabled
                                    ? DwhColors.onPrimary
                                    : DwhColors.textSecondary,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: DwhSpacing.xs),
                        Expanded(
                          child: Text(
                            _busName(controller, send.busId),
                            style: DwhTypography.trackName,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        SizedBox(
                          width: 96,
                          child: SliderTheme(
                            data: SliderTheme.of(ctx).copyWith(
                              trackHeight: 2,
                              thumbShape: const RoundSliderThumbShape(
                                enabledThumbRadius: 6,
                              ),
                              overlayShape: SliderComponentShape.noOverlay,
                            ),
                            child: Slider(
                              value: send.levelDb.clamp(-60.0, 12.0),
                              min: -60,
                              max: 12,
                              onChanged: (v) => controller.setSendLevel(
                                live.id,
                                send.busId,
                                v,
                              ),
                              onChangeEnd: (_) => controller.scheduleAutosave(
                                delay: const Duration(seconds: 1),
                              ),
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 46,
                          child: Text(
                            '${send.levelDb.toStringAsFixed(1)}',
                            textAlign: TextAlign.right,
                            style: DwhTypography.monoSm.copyWith(
                              fontSize: dwhMinFontSize,
                            ),
                          ),
                        ),
                        GestureDetector(
                          onTap: () async {
                            await controller.removeSend(live.id, send.busId);
                            setSheetState(() {});
                          },
                          child: const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 4),
                            child: Icon(
                              Icons.close,
                              size: 14,
                              color: DwhColors.crimson,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: DwhSpacing.xs),
                Wrap(
                  spacing: DwhSpacing.xs,
                  runSpacing: DwhSpacing.xs,
                  children: [
                    for (final bus in buses)
                      if (!live.sends.any((s) => s.busId == bus.id))
                        ConsoleButton(
                          label: '+ ${bus.name.toUpperCase()}',
                          onPressed: live.sends.length >= 8
                              ? null
                              : () async {
                                  await controller.addSend(live.id, bus.id);
                                  setSheetState(() {});
                                },
                        ),
                    ConsoleButton(
                      label: '+ NEW BUS',
                      style: ConsoleButtonStyle.primary,
                      onPressed: () async {
                        final id = await controller.addBus(
                          'Aux ${controller.routableBuses.length + 1}',
                        );
                        if (id != null) {
                          await controller.addSend(live.id, id);
                        }
                        setSheetState(() {});
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

String _busName(SessionController controller, String busId) {
  for (final bus in controller.project?.buses ?? const <BusModel>[]) {
    if (bus.id == busId) return bus.name;
  }
  return busId;
}

Widget _routeChip({
  required String label,
  required bool selected,
  required VoidCallback onTap,
}) {
  return GestureDetector(
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: selected ? DwhColors.primary : DwhColors.steel,
        border: Border.all(
          color: selected ? DwhColors.primaryBlue : DwhColors.graphite,
        ),
      ),
      child: Text(
        label,
        style: DwhTypography.monoSm.copyWith(
          fontSize: dwhMinFontSize,
          color: selected ? DwhColors.onPrimary : DwhColors.textSecondary,
        ),
      ),
    ),
  );
}

class _MasterStrip extends StatelessWidget {
  const _MasterStrip({
    required this.controller,
    required this.bus,
    required this.meters,
  });

  final SessionController controller;
  final BusModel? bus;
  final MeterSnapshot meters;

  @override
  Widget build(BuildContext context) {
    return Container(
      // The master widens with the channels so its readout is not the narrowest
      // thing on screen (R-MIX-10).
      width: DwhSpacing.stripMinWidth + 24,
      decoration: BoxDecoration(
        color: DwhColors.steel,
        border: Border.all(color: DwhColors.primaryBlue),
      ),
      child: Column(
        children: [
          Container(height: 3, color: DwhColors.primaryBlue),
          Padding(
            padding: const EdgeInsets.all(6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'MASTER',
                  style: DwhTypography.titleSm.copyWith(fontSize: 12),
                ),
                // A readout that shows "—" when the engine is at its meter
                // floor is honest; printing -70.0 would look like a measurement.
                Text(
                  controller.masterLufs == null
                      ? '— LKFS'
                      : '${controller.masterLufs!.toStringAsFixed(1)} LKFS',
                  style: DwhTypography.monoSm.copyWith(
                    fontSize: dwhMinFontSize,
                    color: controller.masterLufs == null
                        ? DwhColors.textSecondary
                        : DwhColors.emerald,
                  ),
                ),
                // Held peak, tap to clear the hold and the clip latch.
                GestureDetector(
                  onTap: controller.resetMeters,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      // Three different measurements appear on this strip and
                      // they are not interchangeable: LKFS above is a K-weighted
                      // loudness, this is a sample peak hold, and the bar is
                      // instantaneous. Each says which it is (A-08).
                      meters.masterClipping
                          ? 'CLIP · TAP TO RESET'
                          : 'PK ${meters.masterPeakHoldDb.toStringAsFixed(1)}',
                      style: DwhTypography.monoSm.copyWith(
                        fontSize: dwhMinFontSize,
                        color: meters.masterClipping
                            ? DwhColors.crimson
                            : DwhColors.textSecondary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          for (final effect in bus?.effects ?? const <EffectModel>[])
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
                decoration: BoxDecoration(
                  color: DwhColors.surface,
                  border: Border.all(color: DwhColors.graphite),
                ),
                child: Text(
                  effect.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DwhTypography.monoSm.copyWith(
                    fontSize: dwhMinFontSize,
                  ),
                ),
              ),
            ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: DwhSpacing.xs),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ConsoleFader(
                    valueDb: bus?.gainDb ?? 0,
                    height: 140,
                    onChangeStart: controller.beginEditGroup,
                    onChanged: (value) =>
                        controller.updateSettings({'master_gain_db': value}),
                    onChangeEnd: () => controller.scheduleAutosave(
                      delay: const Duration(seconds: 1),
                    ),
                    onReset: () =>
                        controller.updateSettings({'master_gain_db': 0.0}),
                  ),
                  const SizedBox(width: 4),
                  SizedBox(
                    width: 8,
                    child: ConsoleMeter(
                      peakDb: meters.masterPeakDb,
                      peakHoldDb: meters.masterPeakHoldDb,
                      clipped: meters.masterClipping,
                      vertical: true,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              '${meters.masterPeakDb.toStringAsFixed(1)} dBTP',
              style: DwhTypography.monoSm.copyWith(fontSize: dwhMinFontSize),
            ),
          ),
        ],
      ),
    );
  }
}
