// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Edit workspace: monitor/timecode header, timeline ruler, track lanes, tool row
// and the clip inspector. Tools are functional: SPLIT splits the selection at the
// playhead, TRIM/FADE open the numeric inspector, SLIP nudges the source offset.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../state/engine_service.dart';
import '../state/project_model.dart';
import '../state/session_controller.dart';
import '../state/workspace_layout.dart';
import '../state/layout_manager.dart';
import '../widgets/workspace_split.dart';
import '../theme/adaptive.dart';
import '../theme/tokens.dart';
import '../widgets/console.dart';
import '../widgets/numeric_field.dart';
import '../widgets/automation_lane.dart';
import '../widgets/track_row.dart';

class EditWorkspace extends StatefulWidget {
  const EditWorkspace({super.key, required this.controller});

  final SessionController controller;

  @override
  State<EditWorkspace> createState() => _EditWorkspaceState();
}

class _EditWorkspaceState extends State<EditWorkspace> {
  /// Which automation lanes are shown (view state, not saved).
  final AutomationLaneVisibility _laneVisibility = AutomationLaneVisibility();

  /// Timeline | inspector, horizontally split and user-resizable.
  WorkspaceLayout _layout = const WorkspaceLayout(
    id: 'edit-split',
    name: 'EDIT',
    root: LayoutNode.split(
      axis: SplitAxis.horizontal,
      fractions: [0.68, 0.32],
      children: [
        // Minimums are chosen so the pair fits a 320 dp phone *including* the
        // 44 dp divider: 148 + 128 + 44 = 320. Any larger and the narrowest
        // supported device would be forced into focus mode on first launch.
        LayoutNode.leaf(
          RegionSpec(id: 'timeline', title: 'Timeline', minSize: 148),
        ),
        LayoutNode.leaf(
          RegionSpec(id: 'inspector', title: 'Inspector', minSize: 128),
        ),
      ],
    ),
  );

  final ScrollController _timelineScroll = ScrollController();
  final Map<String, AssetPeaks> _peaks = <String, AssetPeaks>{};
  final Map<String, int> _peaksLevel = <String, int>{};
  final int _viewStartSamples = 0;

  SessionController get controller => widget.controller;

  /// Save, name, apply or reset this workspace's arrangement (R-WS-06).
  ///
  /// The sheet states the orientation it is acting on, because portrait and
  /// landscape keep separate layouts (R-WS-09) and a user looking at a phone is
  /// not thinking about which one they are editing.
  Future<void> _showLayoutSheet(BuildContext context) async {
    final orientation = _orientation ?? WorkspaceOrientation.portrait;
    final manager = LayoutManager(workspaceId: 'edit');
    final nameController = TextEditingController();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: DwhColors.surface,
      isScrollControlled: true,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (sheetContext, setSheetState) {
            return Padding(
              padding: EdgeInsets.only(
                left: DwhSpacing.md,
                right: DwhSpacing.md,
                top: DwhSpacing.md,
                bottom:
                    MediaQuery.viewInsetsOf(sheetContext).bottom +
                    DwhSpacing.md,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'LAYOUT — ${orientation.label}',
                    style: DwhTypography.labelMd.copyWith(
                      color: DwhColors.textSecondary,
                      fontSize: dwhMinFontSize,
                    ),
                  ),
                  const SizedBox(height: DwhSpacing.sm),
                  TextField(
                    key: const Key('layout-name-field'),
                    controller: nameController,
                    style: DwhTypography.monoSm.copyWith(
                      fontSize: dwhMinFontSize,
                    ),
                    decoration: const InputDecoration(
                      isDense: true,
                      labelText: 'NAME THIS LAYOUT',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: DwhSpacing.sm),
                  ConsoleButton(
                    key: const Key('layout-save-named'),
                    label: 'SAVE AS',
                    style: ConsoleButtonStyle.primary,
                    expand: true,
                    onPressed: () async {
                      final ok = await manager.saveNamed(
                        _layout,
                        orientation,
                        nameController.text,
                      );
                      if (!sheetContext.mounted) return;
                      if (!ok) {
                        ScaffoldMessenger.of(sheetContext).showSnackBar(
                          const SnackBar(
                            content: Text('Give the layout a name first.'),
                          ),
                        );
                        return;
                      }
                      setSheetState(() {});
                    },
                  ),
                  const SizedBox(height: DwhSpacing.sm),
                  FutureBuilder<List<NamedLayout>>(
                    future: manager.namedLayouts(orientation),
                    builder: (context, snapshot) {
                      final named = snapshot.data ?? const <NamedLayout>[];
                      if (named.isEmpty) {
                        return Text(
                          'No saved layouts yet.',
                          key: const Key('layout-empty-note'),
                          style: DwhTypography.bodySm.copyWith(
                            fontSize: dwhMinFontSize,
                            color: DwhColors.textSecondary,
                          ),
                        );
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final entry in named)
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    entry.name,
                                    key: Key('layout-named-\${entry.key}'),
                                    style: DwhTypography.monoSm.copyWith(
                                      fontSize: dwhMinFontSize,
                                    ),
                                  ),
                                ),
                                ConsoleButton(
                                  key: Key('layout-apply-\${entry.key}'),
                                  label: 'APPLY',
                                  onPressed: () async {
                                    await manager.applyNamed(
                                      entry,
                                      orientation,
                                    );
                                    final loaded = await manager.layoutFor(
                                      orientation,
                                    );
                                    if (!mounted) return;
                                    setState(() => _layout = loaded);
                                    if (sheetContext.mounted) {
                                      Navigator.of(sheetContext).pop();
                                    }
                                  },
                                ),
                                const SizedBox(width: DwhSpacing.xs),
                                ConsoleButton(
                                  key: Key('layout-delete-\${entry.key}'),
                                  label: 'DELETE',
                                  style: ConsoleButtonStyle.danger,
                                  onPressed: () async {
                                    await manager.deleteNamed(entry);
                                    setSheetState(() {});
                                  },
                                ),
                              ],
                            ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: DwhSpacing.md),
                  ConsoleButton(
                    key: const Key('layout-reset'),
                    label: 'RESET TO PRESET',
                    style: ConsoleButtonStyle.danger,
                    expand: true,
                    onPressed: () async {
                      await manager.reset(orientation);
                      final preset = await manager.layoutFor(orientation);
                      if (!mounted) return;
                      setState(() => _layout = preset);
                      if (sheetContext.mounted)
                        Navigator.of(sheetContext).pop();
                    },
                  ),
                ],
              ),
            );
          },
        );
      },
    );
    nameController.dispose();
  }

  /// Loads the arrangement saved for the orientation the screen is in.
  ///
  /// This is the half that was missing for R-WS-07: the editor saved on every
  /// drag but started from the hard-coded default each launch, so a customised
  /// split lasted until the app was closed.
  Future<void> _loadLayoutFor(WorkspaceOrientation orientation) async {
    final layout = await LayoutManager(workspaceId: 'edit')
        .layoutFor(orientation);
    if (!mounted || _orientation == orientation) return;
    setState(() => _layout = layout);
  }

  WorkspaceOrientation? _orientation;

  @override
  void initState() {
    super.initState();
    controller.addListener(_controllerChanged);
    _loadMissingPeaks();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Orientation comes from the viewport, not from a rotation notification: the
    // two disagree while a rotation is animating, and the layout should follow
    // what is actually on screen (R-WS-09).
    final size = MediaQuery.sizeOf(context);
    final orientation = WorkspaceOrientation.of(size);
    if (orientation != _orientation) {
      _orientation = orientation;
      _loadLayoutFor(orientation);
    }
  }

  @override
  void dispose() {
    controller.removeListener(_controllerChanged);
    _timelineScroll.dispose();
    super.dispose();
  }

  void _controllerChanged() {
    if (!mounted) return;
    _loadMissingPeaks();
  }

  /// Pulls the finest pyramid level that still yields at least one bin per
  /// pixel, then caches it until the zoom changes.
  void _loadMissingPeaks() {
    final project = controller.project;
    if (project == null || controller.phase != AppPhase.ready) return;
    final level = _levelForZoom();
    for (final asset in project.assets) {
      final cachedLevel = _peaksLevel[asset.id];
      if (_peaks.containsKey(asset.id) && cachedLevel == level) continue;
      try {
        final totalBins = (asset.frames / _binScale(level)).ceil();
        if (totalBins <= 0) continue;
        final peaks = controller.readPeaks(
          asset.id,
          level: level,
          firstBin: 0,
          bins: math.min(totalBins, 200000),
        );
        if (peaks != null) {
          _peaks[asset.id] = peaks;
          _peaksLevel[asset.id] = level;
        }
      } catch (_) {
        // A missing pyramid is not fatal: the clip paints as "DECODING".
      }
    }
    if (mounted) setState(() {});
  }

  int _levelForZoom() {
    final binPerPixel =
        controller.sampleRateOfProject / controller.pixelsPerSecond;
    if (binPerPixel < 64) return 0;
    if (binPerPixel < 512) return 1;
    if (binPerPixel < 4096) return 2;
    return 3;
  }

  int _binScale(int level) => switch (level) {
    0 => 1,
    1 => 64,
    2 => 512,
    _ => 4096,
  };

  @override
  Widget build(BuildContext context) {
    final project = controller.project;
    final sampleRate = controller.sampleRateOfProject;
    return Column(
      children: [
        if (controller.timelineBanner.isNotEmpty)
          Container(
            width: double.infinity,
            color: DwhColors.steel,
            padding: const EdgeInsets.symmetric(
              horizontal: DwhSpacing.md,
              vertical: DwhSpacing.xs,
            ),
            child: Text(
              controller.timelineBanner,
              style: DwhTypography.monoSm.copyWith(
                fontSize: 10,
                color: DwhColors.amber,
              ),
            ),
          ),
        _MonitorHeader(controller: controller),
        // R-WS-06: the arrangements the user can keep. A single button, because
        // customising a split is a frequent thing to want to undo and a rare
        // thing to want to browse.
        Align(
          alignment: Alignment.centerRight,
          child: ConsoleButton(
            key: const Key('layout-menu'),
            label: 'LAYOUT',
            icon: Icons.dashboard_customize,
            onPressed: () => _showLayoutSheet(context),
          ),
        ),
        Expanded(
          child: project == null
              ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
              : WorkspaceSplit(
                  layout: _layout,
                  onLayoutChanged: (layout) {
                    // Persist a customised split under this orientation, so
                    // portrait and landscape keep their own arrangements and
                    // neither overwrites the other (R-WS-07, R-WS-09).
                    _layout = layout;
                    LayoutManager(workspaceId: 'edit').saveArrangement(
                      layout,
                      _orientation ?? WorkspaceOrientation.portrait,
                    );
                  },
                  builder: (context, region, extent) {
                    if (region.id == 'inspector') {
                      return _ClipInspector(
                        controller: controller,
                        width: extent,
                      );
                    }
                    return Column(
                      children: [
                        _Ruler(
                          pixelsPerSecond: controller.pixelsPerSecond,
                          viewStartSamples: _viewStartSamples,
                          sampleRate: sampleRate,
                          positionSamples: controller.transport.positionSamples,
                          onSeek: (samples) =>
                              controller.seekToSamples(samples),
                        ),
                        Expanded(
                          child: ListView.builder(
                            controller: _timelineScroll,
                            itemCount: project.tracks.length,
                            // The track row and the automation lanes below it
                            // are one list item, so a track and its
                            // automation scroll and reorder together
                            // (R-AUT-01).
                            itemBuilder: (context, index) => _TrackWithLanes(
                              controller: controller,
                              track: project.tracks[index],
                              peaksByAsset: _peaks,
                              viewStartSamples: _viewStartSamples,
                              pixelsPerSecond: controller.pixelsPerSecond,
                              sampleRate: sampleRate,
                              laneVisibility: _laneVisibility,
                            ),
                          ),
                        ),
                        _ToolRow(controller: controller),
                      ],
                    );
                  },
                ),
        ),
      ],
    );
  }
}

/// A track row with its visible automation lanes underneath.
///
/// The lane selector lives in the track header's automation button; it is part
/// of the row so the two never disagree about which target is selected.
class _TrackWithLanes extends StatelessWidget {
  const _TrackWithLanes({
    required this.controller,
    required this.track,
    required this.peaksByAsset,
    required this.viewStartSamples,
    required this.pixelsPerSecond,
    required this.sampleRate,
    required this.laneVisibility,
  });

  final SessionController controller;
  final TrackModel track;
  final Map<String, AssetPeaks> peaksByAsset;
  final int viewStartSamples;
  final double pixelsPerSecond;
  final int sampleRate;
  final AutomationLaneVisibility laneVisibility;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: laneVisibility,
      builder: (context, _) {
        final targets = AutomationLaneModel.targets;
        final shown = [
          for (final t in targets)
            if (laneVisibility.isVisible(track.id, t)) t,
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TrackRow(
              controller: controller,
              track: track,
              peaksByAsset: peaksByAsset,
              viewStartSamples: viewStartSamples,
              pixelsPerSecond: pixelsPerSecond,
              sampleRate: sampleRate,
            ),
            // A compact selector, one button per target, so showing a lane is a
            // tap rather than a menu: the whole point is to be able to see the
            // automation while working.
            _LaneSelector(
              controller: controller,
              track: track,
              visibility: laneVisibility,
            ),
            for (final target in shown)
              AutomationLaneRow(
                controller: controller,
                track: track,
                target: target,
                viewStartSamples: viewStartSamples,
                pixelsPerSecond: pixelsPerSecond,
                sampleRate: sampleRate,
                visibility: laneVisibility,
              ),
          ],
        );
      },
    );
  }
}

/// Which lane a track's edits go to (R-AUT-01), and whether it is shown.
class _LaneSelector extends StatelessWidget {
  const _LaneSelector({
    required this.controller,
    required this.track,
    required this.visibility,
  });

  final SessionController controller;
  final TrackModel track;
  final AutomationLaneVisibility visibility;

  @override
  Widget build(BuildContext context) {
    final selected = visibility.selectedTarget(track.id);
    return Container(
      color: DwhColors.surface,
      padding: const EdgeInsets.only(left: AutomationLaneRow.headerWidth),
      // One button per automation target. On a narrow phone the four labels do
      // not fit beside the track header — they overflowed the row by ~300 dp at
      // 320 dp wide — so the selector scrolls horizontally instead. Scrolling is
      // the honest answer here: the alternative is dropping targets, which would
      // make an automation lane unreachable on a small screen (R-AUT-02).
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final target in AutomationLaneModel.targets)
              GestureDetector(
                key: Key('automation-select-${track.id}-$target'),
                behavior: HitTestBehavior.opaque,
                onTap: () => visibility.selectTarget(track.id, target),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 32),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: selected == target
                            ? DwhColors.emerald
                            : Colors.transparent,
                        width: 2,
                      ),
                    ),
                  ),
                  child: Text(
                    automationTargetLabels[target] ?? 'AUTO',
                    style: DwhTypography.monoSm.copyWith(
                      fontSize: dwhMinFontSize,
                      color: selected == target
                          ? DwhColors.emerald
                          : DwhColors.textSecondary,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _MonitorHeader extends StatelessWidget {
  const _MonitorHeader({required this.controller});

  final SessionController controller;

  @override
  Widget build(BuildContext context) {
    final project = controller.project;
    // A fixed 96 px box clipped its own contents by 58 px on a 390 dp phone:
    // the timecode plus three value rows need more than that. Minimum height
    // keeps the console proportions, and letting it grow means the header can
    // never clip a readout — DESIGN_SYSTEM.md forbids cut-off values, and a
    // clipped timecode is the single most damaging one to lose.
    return Container(
      constraints: const BoxConstraints(minHeight: 96),
      padding: const EdgeInsets.symmetric(
        horizontal: DwhSpacing.md,
        vertical: DwhSpacing.sm,
      ),
      decoration: const BoxDecoration(
        color: DwhColors.background,
        border: Border(bottom: BorderSide(color: DwhColors.graphite)),
      ),
      child: Row(
        children: [
          // 16:9 monitor reference frame. Height is bounded explicitly: now
          // that the header has no fixed height, an AspectRatio inside an
          // unbounded Row has no reference height and would throw at layout.
          // Responsive monitor frame: on a 320 dp phone a fixed 72 lp 16:9 box
          // (128 lp wide) plus the readout column overflowed by 27 lp. The
          // frame shrinks with the viewport and disappears only when there is
          // genuinely no room, so the timecode — the value a user needs most —
          // is never the thing that gets clipped.
          // MediaQuery, not LayoutBuilder: inside a Row the incoming width
          // constraint is unbounded, so a LayoutBuilder reports Infinity and
          // would always decide there is room.
          Builder(
            builder: (context) {
              final showFrame = MediaQuery.sizeOf(context).width >= 360;
              if (!showFrame) return const SizedBox.shrink();
              return SizedBox(
                height: 72,
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Container(
                    decoration: BoxDecoration(
                      color: DwhColors.surface,
                      border: Border.all(color: DwhColors.graphite),
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Text(
                          'VID REF',
                          style: DwhTypography.monoSm.copyWith(
                            fontSize: 9,
                            color: DwhColors.textSecondary,
                          ),
                        ),
                        Align(
                          alignment: Alignment.bottomLeft,
                          child: Padding(
                            padding: const EdgeInsets.all(3),
                            child: Text(
                              controller.positionLabel,
                              style: DwhTypography.monoSm.copyWith(fontSize: 8),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(width: DwhSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  controller.positionLabel,
                  style: DwhTypography.monoTimecode.copyWith(fontSize: 20),
                ),
                ConsoleValueRow(
                  label: 'Rate',
                  value:
                      '${project?.settings.frameRate.toStringAsFixed(2) ?? '24.00'} fps',
                ),
                ConsoleValueRow(
                  label: 'Format',
                  value:
                      '${(controller.sampleRateOfProject / 1000).toStringAsFixed(1)} k / ${project?.settings.bitDepth ?? 24} bit',
                ),
                ConsoleValueRow(
                  label: 'LKFS',
                  value: controller.meters.masterLufs.toStringAsFixed(1),
                ),
                ConsoleValueRow(
                  label: 'PEAK dBFS',
                  value: controller.meters.masterPeakHoldDb.toStringAsFixed(1),
                ),
                ConsoleValueRow(
                  label: 'RMS dBFS',
                  value: controller.meters.masterRmsDb.toStringAsFixed(1),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Ruler extends StatelessWidget {
  const _Ruler({
    required this.pixelsPerSecond,
    required this.viewStartSamples,
    required this.sampleRate,
    required this.positionSamples,
    required this.onSeek,
  });

  final double pixelsPerSecond;
  final int viewStartSamples;
  final int sampleRate;
  final int positionSamples;
  final ValueChanged<int> onSeek;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: DwhSpacing.rulerHeight,
      child: Row(
        children: [
          Container(
            width: TrackRow.headerWidth,
            height: DwhSpacing.rulerHeight,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            alignment: Alignment.centerLeft,
            decoration: const BoxDecoration(
              color: DwhColors.steel,
              border: Border(
                right: BorderSide(color: DwhColors.graphite),
                bottom: BorderSide(color: DwhColors.graphite),
              ),
            ),
            child: ConsoleLabel('TC'),
          ),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (details) {
                final seconds = details.localPosition.dx / pixelsPerSecond;
                onSeek(viewStartSamples + (seconds * sampleRate).round());
              },
              child: CustomPaint(
                painter: _RulerPainter(
                  pixelsPerSecond: pixelsPerSecond,
                  viewStartSamples: viewStartSamples,
                  sampleRate: sampleRate,
                  positionSamples: positionSamples,
                ),
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RulerPainter extends CustomPainter {
  _RulerPainter({
    required this.pixelsPerSecond,
    required this.viewStartSamples,
    required this.sampleRate,
    required this.positionSamples,
  });

  final double pixelsPerSecond;
  final int viewStartSamples;
  final int sampleRate;
  final int positionSamples;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = DwhColors.steel);
    final tick = Paint()
      ..color = DwhColors.graphite
      ..strokeWidth = 1;
    var secondsPerTick = 1.0;
    while (secondsPerTick * pixelsPerSecond < 40) {
      secondsPerTick *= 2;
    }
    final startSeconds = viewStartSamples / sampleRate;
    final firstTick = (startSeconds / secondsPerTick).floor() * secondsPerTick;
    final labelStyle = DwhTypography.monoSm.copyWith(
      fontSize: 8,
      color: DwhColors.textSecondary,
    );
    for (
      var t = firstTick;
      t < startSeconds + size.width / pixelsPerSecond;
      t += secondsPerTick
    ) {
      final x = (t - startSeconds) * pixelsPerSecond;
      canvas.drawLine(Offset(x, size.height - 6), Offset(x, size.height), tick);
      final painter = TextPainter(
        text: TextSpan(text: _label(t), style: labelStyle),
        textDirection: TextDirection.ltr,
      )..layout();
      painter.paint(canvas, Offset(x + 2, 2));
    }
    final playheadX =
        (positionSamples - viewStartSamples) / sampleRate * pixelsPerSecond;
    if (playheadX >= 0 && playheadX <= size.width) {
      canvas.drawRect(
        Rect.fromLTWH(playheadX, 0, 1, size.height),
        Paint()..color = DwhColors.primaryBlue,
      );
      canvas.drawPath(
        Path()
          ..moveTo(playheadX - 4, 0)
          ..lineTo(playheadX + 4, 0)
          ..lineTo(playheadX, 5)
          ..close(),
        Paint()..color = DwhColors.primaryBlue,
      );
    }
  }

  String _label(double seconds) {
    final total = seconds.round();
    final m = total ~/ 60;
    final s = total % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  bool shouldRepaint(_RulerPainter old) =>
      old.positionSamples != positionSamples ||
      old.viewStartSamples != viewStartSamples ||
      old.pixelsPerSecond != pixelsPerSecond;
}

/// Divisions the toolbar offers (R-EDT-06). Whole numbers only: these are the
/// subdivisions a musician actually uses.
const List<int> _kSnapDivisions = [1, 2, 4, 8, 16, 32];

class _ZoomButton extends StatelessWidget {
  const _ZoomButton({
    required this.keyValue,
    required this.icon,
    required this.onTap,
  });

  final String keyValue;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: Key(keyValue),
      onTap: onTap,
      child: Container(
        width: 32,
        height: 28,
        alignment: Alignment.center,
        margin: const EdgeInsets.only(left: DwhSpacing.xs),
        decoration: BoxDecoration(
          color: DwhColors.steel,
          border: Border.all(color: DwhColors.graphite),
        ),
        child: Icon(icon, size: 14, color: DwhColors.textPrimary),
      ),
    );
  }
}

class _ToolRow extends StatelessWidget {
  const _ToolRow({required this.controller});

  final SessionController controller;

  static const _tools = <(EditTool, String)>[
    (EditTool.select, 'SEL'),
    (EditTool.trim, 'TRIM'),
    (EditTool.split, 'SPLIT'),
    (EditTool.slip, 'SLIP'),
    (EditTool.fade, 'FADE'),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: DwhSpacing.sm),
      decoration: const BoxDecoration(
        color: DwhColors.surface,
        border: Border(top: BorderSide(color: DwhColors.graphite)),
      ),
      // The tool row carries five tools plus SNAP, its division and the tempo:
      // roughly 430 dp of content in a row that must fit a 320 dp phone. It
      // overflowed by 381 dp on a 390 dp viewport. It scrolls horizontally
      // rather than dropping anything, because every control here — the active
      // tool, the snap grid the engine actually uses, the project tempo — is a
      // control the user needs to reach on the narrowest supported device.
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (tool, label) in _tools)
              Padding(
                padding: const EdgeInsets.only(right: DwhSpacing.xs),
                child: GestureDetector(
                  onTap: () => _activate(tool),
                  child: AnimatedContainer(
                    duration: DwhMotion.stateChange,
                    height: 24,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: controller.tool == tool
                          ? DwhColors.primary
                          : DwhColors.steel,
                      border: Border.all(color: DwhColors.graphite),
                    ),
                    child: Text(
                      label,
                      style: DwhTypography.monoSm.copyWith(
                        fontSize: 12,
                        color: controller.tool == tool
                            ? DwhColors.onPrimary
                            : DwhColors.textSecondary,
                      ),
                    ),
                  ),
                ),
              ),
            const SizedBox(width: DwhSpacing.md),
            GestureDetector(
              onTap: () => controller.setSnap(!controller.snapEnabled),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: DwhSpacing.sm,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: controller.snapEnabled
                      ? DwhColors.primary
                      : DwhColors.steel,
                  border: Border.all(color: DwhColors.graphite),
                ),
                child: Text(
                  'SNAP',
                  style: DwhTypography.monoSm.copyWith(
                    fontSize: 12,
                    color: controller.snapEnabled
                        ? DwhColors.onPrimary
                        : DwhColors.textSecondary,
                  ),
                ),
              ),
            ),
            const SizedBox(width: DwhSpacing.xs),
            // R-EDT-06: the division is the grid the engine actually snaps to.
            // It is useless to offer one without a way to change it, and it reads
            // as "1/16" so the number means something.
            GestureDetector(
              key: const Key('snap-division'),
              onTap: controller.snapEnabled
                  ? () {
                      final index = _kSnapDivisions.indexOf(
                        controller.snapDivision,
                      );
                      final next =
                          _kSnapDivisions[(index < 0 ? 0 : index + 1) %
                              _kSnapDivisions.length];
                      controller.setSnapDivision(next);
                    }
                  : null,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: DwhSpacing.sm,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: controller.snapEnabled
                      ? DwhColors.steel
                      : DwhColors.graphite,
                  border: Border.all(color: DwhColors.graphite),
                ),
                child: Text(
                  '1/${controller.snapDivision}',
                  style: DwhTypography.monoSm.copyWith(
                    fontSize: 12,
                    color: controller.snapEnabled
                        ? DwhColors.textPrimary
                        : DwhColors.textSecondary,
                  ),
                ),
              ),
            ),
            const SizedBox(width: DwhSpacing.xs),
            GestureDetector(
              key: const Key('tempo-control'),
              onTap: () => _editTempo(context),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: DwhSpacing.sm,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: DwhColors.steel,
                  border: Border.all(color: DwhColors.graphite),
                ),
                child: Text(
                  '${controller.bpm.round()} BPM',
                  style: DwhTypography.monoSm.copyWith(
                    fontSize: 12,
                    color: DwhColors.textPrimary,
                  ),
                ),
              ),
            ),
            const SizedBox(width: DwhSpacing.xs),
            // R-EDT-05: zoom out / in, anchored on the playhead.
            _ZoomButton(
              keyValue: 'zoom-out',
              icon: Icons.remove,
              onTap: () => controller.zoomAroundPlayhead(1 / 1.5),
            ),
            _ZoomButton(
              keyValue: 'zoom-in',
              icon: Icons.add,
              onTap: () => controller.zoomAroundPlayhead(1.5),
            ),
          ],
        ),
      ),
    );
  }

  /// Tempo entry, clamped by the controller to 20-400 bpm.
  Future<void> _editTempo(BuildContext context) async {
    final text = TextEditingController(text: controller.bpm.round().toString());
    final value = await showDialog<double>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Tempo'),
        content: TextField(
          key: const Key('tempo-field'),
          controller: text,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'BPM'),
          onSubmitted: (v) => Navigator.of(context).pop(double.tryParse(v)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('CANCEL'),
          ),
          TextButton(
            key: const Key('tempo-confirm'),
            onPressed: () =>
                Navigator.of(context).pop(double.tryParse(text.text)),
            child: const Text('SET'),
          ),
        ],
      ),
    );
    if (value == null) return;
    await controller.setTempo(value);
  }

  void _activate(EditTool tool) {
    controller.setTool(tool);
    final selection = controller.selection;
    if (selection == null) return;
    switch (tool) {
      case EditTool.split:
        controller.splitClipAt(
          selection.clipId,
          controller.transport.positionSamples,
        );
      case EditTool.trim:
      case EditTool.fade:
      case EditTool.select:
      case EditTool.slip:
        break;
    }
  }
}

class _ClipInspector extends StatelessWidget {
  const _ClipInspector({required this.controller, this.width = 132});

  final SessionController controller;

  /// Supplied by the resizable workspace; the old hardcoded 132 is now only a
  /// fallback so this widget stays usable outside the split.
  final double width;

  @override
  Widget build(BuildContext context) {
    final selection = controller.selection;
    final project = controller.project;
    final clip = project == null || selection == null
        ? null
        : project.clipById(selection.clipId);
    return Container(
      width: width,
      decoration: const BoxDecoration(
        color: DwhColors.surface,
        border: Border(left: BorderSide(color: DwhColors.graphite)),
      ),
      child: clip == null
          ? Padding(
              padding: const EdgeInsets.all(DwhSpacing.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ConsoleLabel('Clip'),
                  const SizedBox(height: DwhSpacing.sm),
                  Text('No clip selected', style: DwhTypography.bodySm),
                ],
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(DwhSpacing.sm),
              children: [
                ConsoleLabel('Clip'),
                const SizedBox(height: 2),
                Text(
                  clip.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: DwhTypography.trackName.copyWith(fontSize: 12),
                ),
                const SizedBox(height: DwhSpacing.sm),
                // R-EDT-09: these are editable, not just displayed. The nudge
                // buttons remain for coarse work; typing is what a user reaches
                // for when they already know the number.
                DwhNumericField(
                  label: 'Gain',
                  unit: ' dB',
                  value: clip.gainDb,
                  min: -60,
                  max: 24,
                  decimals: 1,
                  onCommit: (v) => controller.updateClip(clip.id, gainDb: v),
                ),
                DwhNumericField(
                  label: 'Fade in',
                  unit: ' ms',
                  value:
                      clip.fadeInFrames / controller.sampleRateOfProject * 1000,
                  min: 0,
                  max: 10000,
                  decimals: 0,
                  onCommit: (ms) => controller.updateClip(
                    clip.id,
                    fadeInFrames: ms / 1000 * controller.sampleRateOfProject,
                  ),
                ),
                DwhNumericField(
                  label: 'Fade out',
                  unit: ' ms',
                  value:
                      clip.fadeOutFrames /
                      controller.sampleRateOfProject *
                      1000,
                  min: 0,
                  max: 10000,
                  decimals: 0,
                  onCommit: (ms) => controller.updateClip(
                    clip.id,
                    fadeOutFrames: ms / 1000 * controller.sampleRateOfProject,
                  ),
                ),
                ConsoleValueRow(
                  label: 'Length',
                  value: controller.timecodeFor(clip.duration),
                ),
                const SizedBox(height: DwhSpacing.sm),
                _NudgeButton(
                  label: 'GAIN +1 dB',
                  onPressed: () =>
                      controller.updateClip(clip.id, gainDb: clip.gainDb + 1),
                ),
                _NudgeButton(
                  label: 'GAIN -1 dB',
                  onPressed: () =>
                      controller.updateClip(clip.id, gainDb: clip.gainDb - 1),
                ),
                _NudgeButton(
                  label: 'FADE 25 ms',
                  onPressed: () => controller.updateClip(
                    clip.id,
                    fadeInFrames: 0.025 * controller.sampleRateOfProject,
                    fadeOutFrames: 0.025 * controller.sampleRateOfProject,
                  ),
                ),
                _NudgeButton(
                  label: 'SLIP +10 ms',
                  onPressed: () => controller.slipClip(
                    clip.id,
                    (0.01 * controller.sampleRateOfProject).round(),
                  ),
                ),
                _NudgeButton(
                  label: 'SLIP -10 ms',
                  onPressed: () => controller.slipClip(
                    clip.id,
                    -(0.01 * controller.sampleRateOfProject).round(),
                  ),
                ),
                _NudgeButton(
                  label: clip.muted ? 'UNMUTE' : 'MUTE',
                  onPressed: () =>
                      controller.updateClip(clip.id, muted: !clip.muted),
                ),
              ],
            ),
    );
  }
}

class _NudgeButton extends StatelessWidget {
  const _NudgeButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: DwhSpacing.xs),
      child: SizedBox(
        height: 26,
        child: ConsoleButton(
          label: label,
          expand: true,
          style: ConsoleButtonStyle.secondary,
          onPressed: onPressed,
        ),
      ),
    );
  }
}
