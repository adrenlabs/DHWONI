// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// The console shell: a persistent transport bar over five workspaces (Edit,
// Mixer, Plugins, Browser, Settings). Every tab is a real screen talking to the
// engine; nothing here is a mock.
import 'package:flutter/material.dart';

import '../state/recording_service.dart';
import '../state/session_controller.dart';
import '../theme/adaptive.dart';
import '../theme/tokens.dart';
import '../widgets/console.dart';
import '../widgets/hardware_controls.dart';
import 'browser_screen.dart';
import 'edit_workspace.dart';
import 'mixer_screen.dart';
import 'plugins_screen.dart';
import 'settings_screen.dart';

class WorkspaceShell extends StatefulWidget {
  const WorkspaceShell({super.key, required this.controller});

  final SessionController controller;

  @override
  State<WorkspaceShell> createState() => _WorkspaceShellState();
}

class _WorkspaceShellState extends State<WorkspaceShell>
    with WidgetsBindingObserver {
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
        // Backgrounded: write a crash copy and release the audio device so
        // another app can use it. This is the path that survives a kill.
        widget.controller.autosave();
        widget.controller.nativeAudio.stop();
      case AppLifecycleState.inactive:
        // Transiently unfocused (call, notification shade): keep the device
        // but make sure nothing is lost.
        widget.controller.scheduleAutosave(delay: const Duration(seconds: 1));
      case AppLifecycleState.detached:
        // Real end of session: nothing to recover next time.
        widget.controller.finishCleanly();
      case AppLifecycleState.resumed:
      case AppLifecycleState.hidden:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _ConsoleTopBar(controller: widget.controller),
            Expanded(
              child: AnimatedSwitcher(
                duration: DwhMotion.panelSlide,
                switchInCurve: DwhMotion.panelCurve,
                child: switch (_tab) {
                  0 => EditWorkspace(
                    key: const ValueKey(0),
                    controller: widget.controller,
                  ),
                  1 => MixerScreen(
                    key: const ValueKey(1),
                    controller: widget.controller,
                  ),
                  2 => PluginsScreen(
                    key: const ValueKey(2),
                    controller: widget.controller,
                  ),
                  3 => BrowserScreen(
                    key: const ValueKey(3),
                    controller: widget.controller,
                  ),
                  _ => SettingsScreen(
                    key: const ValueKey(4),
                    controller: widget.controller,
                  ),
                },
              ),
            ),
            _TransportBar(controller: widget.controller),
            _TabBar(
              index: _tab,
              onChanged: (index) => setState(() => _tab = index),
            ),
          ],
        ),
      ),
    );
  }
}

class _ConsoleTopBar extends StatelessWidget {
  const _ConsoleTopBar({required this.controller});

  final SessionController controller;

  @override
  Widget build(BuildContext context) {
    final project = controller.project;
    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: DwhSpacing.md),
      decoration: const BoxDecoration(
        color: DwhColors.surface,
        border: Border(bottom: BorderSide(color: DwhColors.graphite)),
      ),
      child: Row(
        children: [
          Text(
            'DHWONI',
            style: DwhTypography.titleMd.copyWith(letterSpacing: 1.2),
          ),
          const SizedBox(width: DwhSpacing.md),
          Container(width: 1, height: 16, color: DwhColors.graphite),
          const SizedBox(width: DwhSpacing.md),
          Expanded(
            child: Text(
              project?.name ?? '—',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: DwhTypography.bodySm.copyWith(
                color: DwhColors.textPrimary,
              ),
            ),
          ),
          if (controller.busy)
            Padding(
              padding: const EdgeInsets.only(right: DwhSpacing.sm),
              child: SizedBox(
                width: 10,
                height: 10,
                child: CircularProgressIndicator(
                  strokeWidth: 1.5,
                  // A spinner says "something is happening"; a value says how
                  // much is left. When the engine reports a fraction, use it.
                  value: controller.importProgress,
                ),
              ),
            ),
          _IconAction(
            icon: Icons.undo,
            enabled: controller.canUndo,
            onPressed: controller.undo,
            tooltip: 'Undo',
          ),
          _IconAction(
            icon: Icons.redo,
            enabled: controller.canRedo,
            onPressed: controller.redo,
            tooltip: 'Redo',
          ),
        ],
      ),
    );
  }
}

class _IconAction extends StatelessWidget {
  const _IconAction({
    required this.icon,
    required this.onPressed,
    required this.tooltip,
    this.enabled = true,
  });

  final IconData icon;
  final VoidCallback onPressed;
  final String tooltip;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: enabled ? onPressed : null,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Icon(
            icon,
            size: 16,
            color: enabled ? DwhColors.textPrimary : DwhColors.graphite,
          ),
        ),
      ),
    );
  }
}

class _TransportBar extends StatelessWidget {
  const _TransportBar({required this.controller});

  final SessionController controller;

  @override
  Widget build(BuildContext context) {
    final transport = controller.transport;
    final playing = transport.isPlaying;
    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: DwhSpacing.md),
      decoration: const BoxDecoration(
        color: DwhColors.surface,
        border: Border(top: BorderSide(color: DwhColors.graphite)),
      ),
      child: Row(
        children: [
          GestureDetector(
            onTap: controller.stop,
            child: Container(
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: DwhColors.steel,
                border: Border.all(color: DwhColors.graphite),
                borderRadius: BorderRadius.circular(DwhRadius.sm),
              ),
              child: const Icon(Icons.stop, size: 14),
            ),
          ),
          const SizedBox(width: DwhSpacing.sm),
          GestureDetector(
            onTap: controller.togglePlay,
            child: AnimatedContainer(
              duration: DwhMotion.stateChange,
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: playing ? DwhColors.primary : DwhColors.steel,
                border: Border.all(
                  color: playing ? DwhColors.primaryBlue : DwhColors.graphite,
                ),
                borderRadius: BorderRadius.circular(DwhRadius.md),
              ),
              child: Icon(playing ? Icons.pause : Icons.play_arrow, size: 20),
            ),
          ),
          const SizedBox(width: DwhSpacing.sm),
          // Record: opens the microphone and writes a real take. It shows the
          // live input level while running, and refuses with a stated reason
          // rather than lighting up when capture cannot start.
          _RecordButton(controller: controller),
          const SizedBox(width: DwhSpacing.xs),
          // R-REC-03: which microphone the next take uses, and whether the
          // performer hears it. Both are real: the selector sets the platform
          // input, and monitoring routes captured input into the engine output.
          _InputButton(controller: controller),
          const SizedBox(width: DwhSpacing.sm),
          // R-DS-07: the power switch is the audio engine's start/stop. If the
          // platform refuses, the switch returns to OFF and says why, rather
          // than showing ON over silence.
          ConsolePowerSwitch(
            isOn: controller.audioRunning,
            failureReason: controller.audioPowerError,
            onToggle: (on) async {
              final messenger = ScaffoldMessenger.maybeOf(context);
              final reached = await controller.setAudioPower(on);
              if (messenger != null && on && !reached) {
                messenger.showSnackBar(
                  SnackBar(
                    backgroundColor: DwhColors.surface,
                    content: Text(
                      controller.audioPowerError ??
                          'The audio engine did not start.',
                      style: DwhTypography.bodySm,
                    ),
                  ),
                );
              }
            },
          ),
          const SizedBox(width: DwhSpacing.sm),
          // R-DS-07: the jog wheel scrubs the real playhead. Its index turns
          // with the position, so it reports where the transport is rather than
          // merely accepting input.
          ConsoleJog(
            positionSamples: transport.positionSamples,
            sampleRate: controller.sampleRateOfProject,
            size: 48,
            onScrub: controller.seekToSamples,
          ),
          const SizedBox(width: DwhSpacing.md),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  controller.positionLabel,
                  style: DwhTypography.monoTimecode,
                ),
                Text(
                  playing
                      ? 'PLAYING'
                      : transport.isPaused
                      ? 'PAUSED'
                      : 'STOPPED',
                  style: DwhTypography.monoSm.copyWith(
                    fontSize: 9,
                    letterSpacing: 1,
                    color: playing
                        ? DwhColors.emerald
                        : DwhColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              ConsoleLabel('MSTR'),
              const SizedBox(height: 4),
              SizedBox(
                width: 56,
                child: ConsoleMeter(
                  peakDb: controller.meters.masterPeakDb,
                  clipped: controller.meters.masterClipping,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${controller.meters.masterPeakDb.toStringAsFixed(1)} dB',
                style: DwhTypography.monoSm.copyWith(fontSize: 9),
              ),
            ],
          ),
          const SizedBox(width: DwhSpacing.sm),
          _IconAction(
            icon: Icons.repeat,
            enabled: true,
            tooltip: 'Loop',
            onPressed: controller.toggleLoop,
          ),
        ],
      ),
    );
  }
}

class _TabBar extends StatelessWidget {
  const _TabBar({required this.index, required this.onChanged});

  final int index;
  final ValueChanged<int> onChanged;

  static const _labels = <String>['EDIT', 'MIX', 'FX', 'MEDIA', 'SET'];

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 52,
      decoration: const BoxDecoration(
        color: DwhColors.background,
        border: Border(top: BorderSide(color: DwhColors.graphite)),
      ),
      child: Row(
        children: [
          for (var i = 0; i < _labels.length; ++i)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(i),
                child: Container(
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    border: Border(
                      top: BorderSide(
                        color: index == i
                            ? DwhColors.primaryBlue
                            : Colors.transparent,
                        width: 2,
                      ),
                    ),
                  ),
                  child: Text(
                    _labels[i],
                    style: DwhTypography.monoSm.copyWith(
                      fontSize: 10,
                      letterSpacing: 1,
                      color: index == i
                          ? DwhColors.textPrimary
                          : DwhColors.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Input selector and monitor switch (R-REC-03).
///
/// A single small button rather than two controls in the transport, because the
/// transport is already dense on a phone. It opens a sheet that lists the
/// microphones the platform reports, marks the one in use, and carries the
/// monitor switch.
class _InputButton extends StatelessWidget {
  const _InputButton({required this.controller});

  final SessionController controller;

  @override
  Widget build(BuildContext context) {
    final monitored = controller.monitorEnabled;
    return GestureDetector(
      key: const Key('input-selector'),
      behavior: HitTestBehavior.opaque,
      onTap: () => _open(context),
      child: Container(
        width: 40,
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: monitored ? DwhColors.emerald : DwhColors.steel,
          border: Border.all(
            color: monitored ? DwhColors.emerald : DwhColors.graphite,
          ),
          borderRadius: BorderRadius.circular(DwhRadius.md),
        ),
        child: Icon(
          monitored ? Icons.headphones : Icons.mic_none,
          size: 16,
          color: monitored ? DwhColors.onPrimary : DwhColors.textSecondary,
        ),
      ),
    );
  }

  Future<void> _open(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: DwhColors.surface,
      isScrollControlled: true,
      builder: (sheetContext) => _InputSheet(controller: controller),
    );
  }
}

/// The body of the input sheet: a device list and the monitor switch.
class _InputSheet extends StatefulWidget {
  const _InputSheet({required this.controller});

  final SessionController controller;

  @override
  State<_InputSheet> createState() => _InputSheetState();
}

class _InputSheetState extends State<_InputSheet> {
  List<InputDevice>? _devices;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final devices = await widget.controller.listRecordingInputs();
    if (!mounted) return;
    setState(() {
      _devices = devices;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final devices = _devices ?? const <InputDevice>[];
    final monitorAvailable = widget.controller.monitorAvailable;
    return Padding(
      padding: EdgeInsets.only(
        left: DwhSpacing.md,
        right: DwhSpacing.md,
        top: DwhSpacing.md,
        bottom: MediaQuery.viewInsetsOf(context).bottom + DwhSpacing.md,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConsoleLabel('INPUT'),
          const SizedBox(height: DwhSpacing.sm),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: DwhSpacing.md),
              child: LinearProgressIndicator(minHeight: 2),
            )
          else if (devices.isEmpty)
            // An empty list is a real answer, so it is said plainly rather than
            // shown as an error: the platform is using its default input.
            Text(
              'This device reports no selectable inputs. '
              'Recording will use the system default microphone.',
              key: const Key('input-none-note'),
              style: DwhTypography.bodySm.copyWith(fontSize: dwhMinFontSize),
            )
          else
            for (final device in devices)
              Padding(
                padding: const EdgeInsets.only(bottom: DwhSpacing.xs),
                child: GestureDetector(
                  key: Key('input-device-${device.type}-${device.address}'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () async {
                    final ok = await widget.controller.selectRecordingInput(
                      device,
                    );
                    if (!mounted) return;
                    if (!ok) {
                      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                        const SnackBar(
                          content: Text('That input is no longer available.'),
                        ),
                      );
                    }
                    await _load();
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: DwhSpacing.sm,
                      vertical: DwhSpacing.sm,
                    ),
                    decoration: BoxDecoration(
                      color: device.selected
                          ? DwhColors.steel
                          : Colors.transparent,
                      border: Border.all(
                        color: device.selected
                            ? DwhColors.emerald
                            : DwhColors.graphite,
                      ),
                      borderRadius: DwhRadius.borderSm,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          device.selected
                              ? Icons.radio_button_checked
                              : Icons.radio_button_unchecked,
                          size: 16,
                          color: device.selected
                              ? DwhColors.emerald
                              : DwhColors.textSecondary,
                        ),
                        const SizedBox(width: DwhSpacing.sm),
                        Expanded(
                          child: Text(
                            device.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: DwhTypography.bodySm.copyWith(
                              fontSize: dwhMinFontSize,
                            ),
                          ),
                        ),
                        if (device.isDefault)
                          ConsoleLabel(
                            'DEFAULT',
                            color: DwhColors.textSecondary,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
          const SizedBox(height: DwhSpacing.md),
          // The monitor switch. Hidden entirely when the engine cannot route
          // input: a switch that does nothing is what R-REC-06 forbids, and it
          // is better absent than inert.
          if (monitorAvailable) ...[
            ConsoleToggle(
              key: const Key('monitor-toggle'),
              label: 'MON',
              selected: widget.controller.monitorEnabled,
              onChanged: (on) async {
                final ok = await widget.controller.setMonitorEnabled(on);
                if (!mounted) return;
                if (!ok) {
                  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                    const SnackBar(
                      content: Text('The engine could not route monitoring.'),
                    ),
                  );
                }
                setState(() {});
              },
            ),
            const SizedBox(height: DwhSpacing.xs),
            Text(
              'Hear the input while recording. Monitoring is added after the '
              'master meter, so it never changes the level you see.',
              style: DwhTypography.bodySm.copyWith(
                fontSize: dwhMinFontSize,
                color: DwhColors.textSecondary,
              ),
            ),
          ] else
            Text(
              'Monitoring is unavailable until the audio engine is running.',
              key: const Key('monitor-unavailable-note'),
              style: DwhTypography.bodySm.copyWith(
                fontSize: dwhMinFontSize,
                color: DwhColors.textSecondary,
              ),
            ),
        ],
      ),
    );
  }
}

/// Transport record button (R-REC-01/03).
///
/// While recording it displays the measured input peak, so a take that is
/// silently receiving nothing is visible immediately instead of being
/// discovered after the fact.
class _RecordButton extends StatelessWidget {
  const _RecordButton({required this.controller});

  final SessionController controller;

  Future<void> _onTap(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    if (controller.isRecording) {
      final ok = await controller.stopRecording();
      final error = controller.recordingError;
      messenger.showSnackBar(
        SnackBar(
          backgroundColor: DwhColors.surface,
          content: Text(
            ok
                ? 'Take placed on the timeline.'
                : (error ?? 'The take could not be completed.'),
            style: DwhTypography.bodySm,
          ),
        ),
      );
      return;
    }
    final started = await controller.startRecording();
    if (!started) {
      messenger.showSnackBar(
        SnackBar(
          backgroundColor: DwhColors.surface,
          content: Text(
            controller.recordingError ?? 'Recording could not start.',
            style: DwhTypography.bodySm,
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final recording = controller.isRecording;
    final peak = controller.inputPeakDb;
    return GestureDetector(
      onTap: () => _onTap(context),
      child: AnimatedContainer(
        duration: DwhMotion.stateChange,
        width: 40,
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: recording ? DwhColors.crimson : DwhColors.steel,
          border: Border.all(
            color: recording ? DwhColors.crimson : DwhColors.graphite,
          ),
          borderRadius: BorderRadius.circular(DwhRadius.md),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              recording ? Icons.stop : Icons.fiber_manual_record,
              size: recording ? 14 : 16,
              color: recording ? DwhColors.onPrimary : DwhColors.crimson,
            ),
            if (recording)
              Text(
                peak <= -119 ? '—' : peak.toStringAsFixed(0),
                style: DwhTypography.monoSm.copyWith(
                  fontSize: 6,
                  color: DwhColors.onPrimary,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
