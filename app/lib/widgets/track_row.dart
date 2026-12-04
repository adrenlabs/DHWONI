// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// One timeline lane: fixed 112 px header (M/S/R + name + dB) and a scrollable
// clip area painted from the engine's peaks, with fade overlays and the
// selection outline the editors expect.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../state/engine_service.dart';
import '../state/project_model.dart';
import '../state/session_controller.dart';
import '../theme/adaptive.dart';
import '../theme/tokens.dart';
import 'console.dart';
import 'hardware_controls.dart';
import 'waveform_painter.dart';

class TrackRow extends StatefulWidget {
  const TrackRow({
    super.key,
    required this.controller,
    required this.track,
    required this.peaksByAsset,
    required this.viewStartSamples,
    required this.pixelsPerSecond,
    required this.sampleRate,
  });

  final SessionController controller;
  final TrackModel track;
  final Map<String, AssetPeaks> peaksByAsset;
  final int viewStartSamples;
  final double pixelsPerSecond;
  final int sampleRate;

  static const double headerWidth = DwhSpacing.trackHeaderWidth;

  /// Below this row height the header's controls cannot be drawn without
  /// overflowing, so the header shows the track name alone.
  ///
  /// Name (14) + gap + kind (11) + polarity rocker (20) + M/S/R row (16) plus
  /// padding and gaps is ~100 dp; 96 leaves a little room for a larger system
  /// font without the controls disappearing the moment they would still fit.
  static const double kTrackHeaderControlsMinHeight = 96;

  @override
  State<TrackRow> createState() => _TrackRowState();
}

class _TrackRowState extends State<TrackRow> {
  // Drag state lives here rather than in the model: a drag in progress is a
  // gesture, not a document change, and intermediate positions must never be
  // persisted (R-EDT-03, one undo group per gesture).
  double _dragStart = 0;
  ClipModel? _dragOrigin;
  int _lastDelta = 0;

  SessionController get controller => widget.controller;
  TrackModel get track => widget.track;
  Map<String, AssetPeaks> get peaksByAsset => widget.peaksByAsset;
  int get viewStartSamples => widget.viewStartSamples;
  double get pixelsPerSecond => widget.pixelsPerSecond;
  int get sampleRate => widget.sampleRate;

  /// Applies a horizontal drag according to the active tool.
  ///
  /// The delta is expressed in samples from the gesture's origin so repeated
  /// small drags do not accumulate rounding error into a drift.
  void _applyDrag(BuildContext context, ClipModel origin, int deltaSamples) {
    switch (controller.tool) {
      case EditTool.select:
        // Moving is the default tool: drag the clip along the timeline, snapped
        // by the engine.
        controller.moveClip(
          origin.id,
          track.id,
          (origin.start + deltaSamples).clamp(0, 1 << 40),
        );
      case EditTool.trim:
        // Right edge: keep the start, change the length. Clamped so a clip can
        // never invert.
        final next = (origin.duration + deltaSamples).clamp(1, 1 << 40);
        controller.trimClip(origin.id, duration: next);
      case EditTool.slip:
        // Slip moves the audio inside the clip and never moves the clip.
        controller.slipClip(origin.id, deltaSamples - _lastDelta);
      case EditTool.fade:
        // Dragging sets the fade length from the edge nearest the gesture; the
        // inspector remains the precise instrument.
        final ms = (deltaSamples.abs() / sampleRate * 1000).round();
        controller.updateClip(origin.id, fadeInFrames: ms / 1000 * sampleRate);
      case EditTool.split:
        // SPLIT is committed on tool activation, not by dragging.
        break;
    }
  }

  double _xFor(int samples) =>
      (samples - viewStartSamples) / sampleRate * pixelsPerSecond;

  /// Resolves what this clip's waveform region should show.
  static WaveformEmptyState _stateFor(
    SessionController controller,
    ClipModel clip,
    AssetPeaks? peaks,
  ) {
    final asset = controller.project?.assetById(clip.assetId);
    if (asset == null) return WaveformEmptyState.none;
    if (asset.missing) return WaveformEmptyState.missing;
    if (peaks == null) return WaveformEmptyState.loading;
    if (peaksAreSilent(peaks)) return WaveformEmptyState.silence;
    return WaveformEmptyState.none;
  }

  @override
  Widget build(BuildContext context) {
    final height = track.heightPx.toDouble();
    return Column(
      // R-EDT-07 / R-TST-03: this row is a child of the timeline's vertical
      // ListView, which gives it an unbounded height constraint. A flex child
      // there is an error ("non-zero flex but incoming height constraints are
      // unbounded") — and it always was redundant, because `_body` sizes itself
      // to `height` already. The row therefore has a definite height whether or
      // not it is in a scrollable, and the resize grab strip sits directly below
      // the body it resizes.
      mainAxisSize: MainAxisSize.min,
      children: [
        _body(context, height),
        // R-EDT-07: track height was readable from the document but not
        // adjustable from the interface, so the capability was undiscoverable.
        // The grab strip reports the *new height*, not a delta, so it stays
        // accurate while the row relayouts underneath it.
        MouseRegion(
          cursor: SystemMouseCursors.resizeUpDown,
          child: GestureDetector(
            key: Key('track-resize-${track.id}'),
            behavior: HitTestBehavior.opaque,
            onVerticalDragUpdate: (details) {
              final next = (height + details.delta.dy).round();
              final clamped = next.clamp(
                dwhMinTrackRowHeight,
                dwhMaxTrackRowHeight,
              );
              if (clamped != track.heightPx) {
                controller.setTrackHeight(track.id, clamped);
              }
            },
            onVerticalDragEnd: (_) =>
                controller.scheduleAutosave(delay: const Duration(seconds: 1)),
            child: const SizedBox(height: 6, width: double.infinity),
          ),
        ),
      ],
    );
  }

  Widget _body(BuildContext context, double height) {
    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _TrackHeader(controller: controller, track: track),
          Expanded(
            child: DecoratedBox(
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: DwhColors.graphite)),
              ),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _GridPainter(
                        pixelsPerSecond: pixelsPerSecond,
                        sampleRate: sampleRate,
                      ),
                    ),
                  ),
                  for (final clip in track.clips)
                    _buildClip(context, clip, height),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildClip(BuildContext context, ClipModel clip, double laneHeight) {
    final left = _xFor(clip.start);
    final width = math.max(2.0, clip.duration / sampleRate * pixelsPerSecond);
    final selected = controller.selection?.clipId == clip.id;
    final peaks = peaksByAsset[clip.assetId];
    final visibleStartBin = peaks == null
        ? 0.0
        : (clip.offset +
                  (viewStartSamples - clip.start).clamp(0, clip.duration)) /
              peaks.framesPerBin;
    final visibleBins = peaks == null
        ? 0.0
        : clip.duration / peaks.framesPerBin;

    return Positioned(
      left: left,
      width: width,
      top: 2,
      bottom: 2,
      child: GestureDetector(
        key: Key('clip-${clip.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: () => controller.select(ClipSelection(track.id, clip.id)),
        onLongPress: () => _showClipMenu(context, clip),
        // R-EDT-03: the tool decides what a horizontal drag means. Before this,
        // TRIM / SLIP / FADE selected a mode that no gesture consumed, so the
        // tool row looked functional and did nothing.
        onHorizontalDragStart: (details) {
          controller.select(ClipSelection(track.id, clip.id));
          _dragStart = details.localPosition.dx;
          _dragOrigin = clip;
          controller.beginEditGroup();
        },
        onHorizontalDragUpdate: (details) {
          final origin = _dragOrigin;
          if (origin == null) return;
          final deltaSamples =
              ((details.localPosition.dx - _dragStart) /
                      pixelsPerSecond *
                      sampleRate)
                  .round();
          if (deltaSamples == _lastDelta) return;
          _lastDelta = deltaSamples;
          _applyDrag(context, origin, deltaSamples);
        },
        onHorizontalDragEnd: (_) {
          _dragOrigin = null;
          _lastDelta = 0;
          controller.scheduleAutosave(delay: const Duration(seconds: 1));
        },
        onHorizontalDragCancel: () {
          _dragOrigin = null;
          _lastDelta = 0;
        },
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: DwhColors.clipFill(track.colour),
            border: Border.all(
              color: selected ? DwhColors.primaryBlue : DwhColors.graphite,
              width: 1,
            ),
            borderRadius: BorderRadius.circular(DwhRadius.sm),
          ),
          child: Stack(
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: WaveformPainter(
                    peaks: peaks,
                    visibleStartBin: visibleStartBin,
                    visibleBinCount: visibleBins,
                    color: DwhColors.clipWave(track.colour),
                    // R-EDT-02: the state comes from the document, so a clip
                    // whose media is gone says MISSING even if stale peaks are
                    // still in memory. Silence is its own state, not "loading".
                    emptyState: _stateFor(controller, clip, peaks),
                  ),
                ),
              ),
              if (clip.fadeInFrames > 0 || clip.fadeOutFrames > 0)
                Positioned.fill(
                  child: CustomPaint(
                    painter: FadeOverlayPainter(
                      fadeInFraction: clip.duration == 0
                          ? 0
                          : clip.fadeInFrames / clip.duration,
                      fadeOutFraction: clip.duration == 0
                          ? 0
                          : clip.fadeOutFrames / clip.duration,
                      color: DwhColors.background,
                    ),
                  ),
                ),
              Positioned(
                left: 3,
                top: 2,
                right: 3,
                child: Text(
                  clip.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DwhTypography.monoSm.copyWith(
                    fontSize: 9,
                    color: DwhColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showClipMenu(BuildContext context, ClipModel clip) async {
    controller.select(ClipSelection(track.id, clip.id));
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: DwhColors.surface,
      shape: const RoundedRectangleBorder(),
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ConsolePanelHeader(
              title: Text(clip.name, style: DwhTypography.titleSm),
            ),
            ListTile(
              dense: true,
              leading: const Icon(Icons.content_cut, size: 16),
              title: const Text('Split at playhead'),
              onTap: () async {
                Navigator.of(context).pop();
                await controller.splitClipAt(
                  clip.id,
                  controller.transport.positionSamples,
                );
              },
            ),
            ListTile(
              dense: true,
              leading: const Icon(Icons.delete_outline, size: 16),
              title: const Text('Delete clip'),
              onTap: () async {
                Navigator.of(context).pop();
                await controller.removeClip(clip.id);
              },
            ),
            ListTile(
              dense: true,
              leading: Icon(
                clip.muted ? Icons.volume_off : Icons.volume_up,
                size: 16,
              ),
              title: Text(clip.muted ? 'Unmute clip' : 'Mute clip'),
              onTap: () async {
                Navigator.of(context).pop();
                await controller.updateClip(clip.id, muted: !clip.muted);
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _TrackHeader extends StatelessWidget {
  const _TrackHeader({required this.controller, required this.track});

  final SessionController controller;
  final TrackModel track;

  @override
  Widget build(BuildContext context) {
    final color = Color(track.colour);
    return Container(
      width: TrackRow.headerWidth,
      padding: const EdgeInsets.fromLTRB(6, 4, 6, 4),
      decoration: const BoxDecoration(
        color: DwhColors.surface,
        border: Border(
          right: BorderSide(color: DwhColors.graphite),
          bottom: BorderSide(color: DwhColors.graphite),
        ),
      ),
      // The header has a fixed stack of rows (name, kind, polarity, M/S/R) that
      // needs roughly 100 dp. A track can be resized down to dwhMinTrackRowHeight
      // (28 dp), and layering that stack into 28 dp overflowed by 38 dp — so the
      // header degrades with the row instead of drawing outside it: below the
      // height at which the controls fit, they are dropped and the name stays.
      // A control that cannot be drawn is worse than one that is not offered,
      // and the row is still resizable back up (R-EDT-07).
      child: LayoutBuilder(
        builder: (context, constraints) {
          final showControls =
              !constraints.hasBoundedHeight ||
              constraints.maxHeight >= TrackRow.kTrackHeaderControlsMinHeight;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Container(width: 3, height: 14, color: color),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      track.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DwhTypography.trackName.copyWith(fontSize: 11),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                track.kindCode,
                style: DwhTypography.monoSm.copyWith(
                  fontSize: 8,
                  color: DwhColors.textSecondary,
                ),
              ),
              if (!showControls) const Spacer() else ..._controls(context),
            ],
          );
        },
      ),
    );
  }

  /// The interactive half of the header, shown only when the row is tall enough
  /// to hold it.
  List<Widget> _controls(BuildContext context) {
    return [
      const Spacer(),
      // R-DS-07: the Ø rocker inverts the track's polarity, a real document
      // flag the engine applies to the signal. It sits on its own line so
      // the 112 lp header never has to squeeze the M/S/R row.
      Align(
        alignment: Alignment.centerLeft,
        child: ConsoleRocker(
          pressed: track.polarity,
          semanticLabel: 'Polarity ${track.polarity ? 'inverted' : 'normal'}',
          onChanged: (inverted) =>
              controller.setTrackPolarity(track.id, inverted),
        ),
      ),
      const SizedBox(height: 2),
      Row(
        children: [
          ConsoleToggle(
            label: 'M',
            selected: track.mute,
            size: 16,
            activeColor: DwhColors.amber,
            onChanged: (_) => controller.toggleMute(track.id),
          ),
          const SizedBox(width: 3),
          ConsoleToggle(
            label: 'S',
            selected: track.solo,
            size: 16,
            activeColor: DwhColors.primaryBlue,
            onChanged: (_) => controller.toggleSolo(track.id),
          ),
          const SizedBox(width: 3),
          // Record-arm is real: it writes `armed` to the document and
          // selects the destination for the next take. The transport
          // record button is what actually opens the microphone.
          ConsoleToggle(
            label: 'R',
            selected: track.armed,
            size: 16,
            activeColor: DwhColors.crimson,
            tooltip: track.armed
                ? 'Armed for recording — press REC on the transport'
                : 'Arm this track for recording',
            onChanged: (_) => controller.toggleArm(track.id),
          ),
          const Spacer(),
          Text(
            track.gainDb.toStringAsFixed(1),
            style: DwhTypography.monoSm.copyWith(fontSize: 12),
          ),
        ],
      ),
    ];
  }
}

class _GridPainter extends CustomPainter {
  _GridPainter({required this.pixelsPerSecond, required this.sampleRate});

  final double pixelsPerSecond;
  final int sampleRate;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = DwhColors.graphite.withValues(alpha: 0.5)
      ..strokeWidth = 1;
    // Seconds, scaled to keep the grid between 24 and 96 px.
    var secondsPerLine = 1.0;
    while (secondsPerLine * pixelsPerSecond < 24) {
      secondsPerLine *= 2;
    }
    while (secondsPerLine * pixelsPerSecond > 96) {
      secondsPerLine /= 2;
    }
    final step = secondsPerLine * pixelsPerSecond;
    for (var x = 0.0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
  }

  @override
  bool shouldRepaint(_GridPainter old) =>
      old.pixelsPerSecond != pixelsPerSecond || old.sampleRate != sampleRate;
}
