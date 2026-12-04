// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Settings: project format, sample rate, transport preferences and the export
// panel (render to WAV with progress, cancel, and the engine's last error).
import 'package:flutter/material.dart';

import '../state/project_model.dart';
import '../state/export_settings.dart';
import '../state/session_controller.dart';
import '../theme/adaptive.dart';
import '../theme/tokens.dart';
import '../widgets/brand_logo.dart';
import '../state/workspace_presets.dart';
import '../widgets/console.dart';
import '../widgets/workspace_split.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.controller});

  final SessionController controller;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  /// The export choices live here rather than in the document: they describe one
  /// export, not the project, and a user who exports a mono reference should not
  /// find next week's export silently mono as well.
  ExportSettings _export = const ExportSettings();

  SessionController get controller => widget.controller;

  @override
  Widget build(BuildContext context) {
    final project = controller.project;
    if (project == null)
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    final settings = project.settings;
    // Two resizable columns (R-WS-01): project/audio preferences on one side,
    // export/diagnostics on the other, so a long device list never pushes the
    // export panel off the bottom of a phone.
    return WorkspaceSplit(
      layout: WorkspacePresets.set,
      onLayoutChanged: (layout) => WorkspaceLayoutStore().save(layout),
      builder: (context, region, extent) {
        if (region.id == 'audio') {
          return _column(extent, _audioPanels(context, settings));
        }
        return _column(extent, _projectPanels(project, settings));
      },
    );
  }

  Widget _column(double extent, List<Widget> children) {
    return SizedBox(
      width: extent,
      child: ListView(
        padding: const EdgeInsets.all(DwhSpacing.md),
        children: children,
      ),
    );
  }

  List<Widget> _projectPanels(
    ProjectModel project,
    ProjectSettings settings,
  ) {
    return [
        // App identity. The mark is the official supplied artwork
        // (brand-source/logo.svg), shown unmodified at its native ratio.
        ConsolePanel(
          header: Text('ABOUT', style: DwhTypography.labelMd),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Center(child: BrandLogo(height: 72)),
              const SizedBox(height: DwhSpacing.sm),
              Center(
                child: Text(
                  'DHWONI  ${ProjectModel.appVersion}',
                  style: DwhTypography.monoSm.copyWith(
                    fontSize: 11,
                    color: DwhColors.textSecondary,
                  ),
                ),
              ),
              Center(
                child: Text(
                  'Audio post-production workstation',
                  style: DwhTypography.bodySm.copyWith(
                    fontSize: 10,
                    color: DwhColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: DwhSpacing.md),
        ConsolePanel(
          header: Text('PROJECT', style: DwhTypography.labelMd),
          child: Column(
            children: [
              ConsoleValueRow(label: 'Name', value: project.name),
              ConsoleValueRow(
                label: 'Format',
                value: 'v${project.formatVersion}',
              ),
              ConsoleValueRow(
                label: 'Rate',
                value: '${(settings.sampleRate / 1000).toStringAsFixed(1)} kHz',
              ),
              ConsoleValueRow(
                label: 'Bit depth',
                value: '${settings.bitDepth} bit',
              ),
              ConsoleValueRow(
                label: 'Frame rate',
                value: '${settings.frameRate.toStringAsFixed(2)} fps',
              ),
              ConsoleValueRow(
                label: 'Tracks',
                value: '${project.tracks.length} / 64',
              ),
            ],
          ),
        ),
        const SizedBox(height: DwhSpacing.md),
        ConsolePanel(
          header: Text('TRANSPORT', style: DwhTypography.labelMd),
          child: Column(
            children: [
              _SwitchRow(
                label: 'Snap',
                value: settings.snapEnabled,
                onChanged: controller.setSnap,
              ),
              _SwitchRow(
                label: 'Loop',
                value: settings.loopEnabled,
                onChanged: (v) => controller.setLoop(v),
              ),
              // Requested and granted are shown separately and never
              // conflated (R-SET-03). A device that gave us something else is
              // reported as a mismatch rather than quietly rounded off.
              ConsoleValueRow(
                label: 'Buffer req',
                value: '${settings.bufferFrames} frames',
              ),
              ConsoleValueRow(
                label: 'Buffer granted',
                value: controller.grantedBufferFrames == 0
                    ? 'unknown (no live output)'
                    : '${controller.grantedBufferFrames} frames',
              ),
              ConsoleValueRow(
                label: 'Rate req',
                value: '${settings.sampleRate} Hz',
              ),
              ConsoleValueRow(
                label: 'Rate granted',
                value: controller.hardwareRate == 0
                    ? 'unsupported'
                    : '${controller.hardwareRate} Hz',
              ),
              if (controller.deviceRateMismatch)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'Device resampled: requested \${controller.requestedRate} Hz, '
                    'granted \${controller.hardwareRate} Hz.',
                    style: DwhTypography.monoSm.copyWith(
                      fontSize: 9,
                      color: DwhColors.amber,
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: DwhSpacing.md),
      ];
  }

  List<Widget> _audioPanels(BuildContext context, ProjectSettings settings) {
    return [
        // R-SET-04: storage, autosave interval and recovery. Every control
        // below calls a real controller method.
        ConsolePanel(
          header: Text('STORAGE & AUTOSAVE', style: DwhTypography.labelMd),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    'INTERVAL',
                    style: DwhTypography.labelMd.copyWith(
                      fontSize: 10,
                      color: DwhColors.textSecondary,
                    ),
                  ),
                  const Spacer(),
                  for (final seconds in const [30, 60, 120, 300])
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: GestureDetector(
                        onTap: () => controller.updateSettings({
                          'autosave_seconds': seconds,
                        }),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: settings.autosaveSeconds == seconds
                                ? DwhColors.primary
                                : DwhColors.steel,
                            border: Border.all(
                              color: settings.autosaveSeconds == seconds
                                  ? DwhColors.primaryBlue
                                  : DwhColors.graphite,
                            ),
                          ),
                          child: Text(
                            '${seconds}s',
                            style: DwhTypography.monoSm.copyWith(
                              fontSize: 8,
                              color: settings.autosaveSeconds == seconds
                                  ? DwhColors.onPrimary
                                  : DwhColors.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              ConsoleValueRow(
                label: 'Last autosave',
                value: controller.lastAutosave == null
                    ? 'not yet this session'
                    : TimeOfDay.fromDateTime(controller.lastAutosave!).format(context),
              ),
              ConsoleValueRow(
                label: 'Project file',
                value: controller.projectFile == null
                    ? 'unsaved'
                    : controller.projectFile!.uri.pathSegments.last,
              ),
              const SizedBox(height: DwhSpacing.xs),
              ConsoleButton(
                label: 'AUTOSAVE NOW',
                icon: Icons.save,
                expand: true,
                onPressed: () async {
                  await controller.autosave();
                },
              ),
              const SizedBox(height: DwhSpacing.xs),
              ConsoleButton(
                label: 'CHECK FOR RECOVERY',
                expand: true,
                onPressed: () async {
                  final found = await controller.findRecovery();
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      backgroundColor: DwhColors.surface,
                      content: Text(
                        found == null
                            ? 'No interrupted session to recover.'
                            : 'An interrupted session was found. Open it from '
                                'the Project Browser.',
                        style: DwhTypography.bodySm,
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: DwhSpacing.xs),
              ConsoleButton(
                label: 'MARK SESSION CLEAN',
                expand: true,
                onPressed: () async {
                  await controller.finishCleanly();
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      backgroundColor: DwhColors.surface,
                      content: Text(
                        'Recovery copy cleared; this session will not be '
                        'offered at next launch.',
                        style: DwhTypography.bodySm,
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: DwhSpacing.md),
        ConsolePanel(
          header: Text('EXPORT', style: DwhTypography.labelMd),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Renders the full arrangement through the master chain at project '
                'sample rate and bit depth.',
                style: DwhTypography.bodySm.copyWith(
                  color: DwhColors.textSecondary,
                ),
              ),
              const SizedBox(height: DwhSpacing.sm),
              if (controller.renderProgress != null) ...[
                LinearProgressIndicator(
                  value: controller.renderProgress,
                  minHeight: 3,
                  backgroundColor: DwhColors.graphite,
                  color: DwhColors.primaryBlue,
                ),
                const SizedBox(height: DwhSpacing.xs),
                Text(
                  '${(((controller.renderProgress ?? 0)) * 100).toStringAsFixed(0)} %',
                  style: DwhTypography.monoSm,
                ),
                const SizedBox(height: DwhSpacing.xs),
                ConsoleButton(
                  label: 'CANCEL',
                  style: ConsoleButtonStyle.danger,
                  onPressed: controller.cancelRender,
                  expand: true,
                ),
              ] else ...[
                _ExportControls(
                  settings: _export,
                  projectRate: controller.sampleRateOfProject,
                  enabled: controller.renderProgress == null,
                  onChanged: (next) => setState(() => _export = next),
                  onChooseFolder: () => _chooseFolder(context),
                ),
                const SizedBox(height: DwhSpacing.sm),
                ConsoleButton(
                  key: const Key('render-mix-button'),
                  label: 'RENDER MIX',
                  icon: Icons.save_alt,
                  style: ConsoleButtonStyle.primary,
                  expand: true,
                  onPressed: () => _render(context),
                ),
              ],
              if (controller.lastRenderPath != null) ...[
                const SizedBox(height: DwhSpacing.sm),
                Text(
                  controller.lastRenderPath!,
                  style: DwhTypography.monoSm.copyWith(
                    fontSize: 9,
                    color: DwhColors.emerald,
                  ),
                ),
              ],
              if (controller.renderError != null) ...[
                const SizedBox(height: DwhSpacing.sm),
                Text(
                  controller.renderError!,
                  style: DwhTypography.monoSm.copyWith(
                    fontSize: 9,
                    color: DwhColors.crimson,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: DwhSpacing.md),
        // R-SET-05: diagnostics. Every line is read from the engine or the
        // platform, never estimated.
        ConsolePanel(
          header: Text('DIAGNOSTICS', style: DwhTypography.labelMd),
          child: Column(
            children: [
              ConsoleValueRow(
                label: 'Engine',
                value: controller.engineVersion,
              ),
              ConsoleValueRow(
                label: 'Phase',
                value: controller.phase.name,
              ),
              ConsoleValueRow(
                label: 'CPU',
                value:
                    '${(controller.transport.cpuLoad * 100).toStringAsFixed(1)} %',
              ),
              ConsoleValueRow(
                label: 'Underruns',
                value: '${controller.transport.underruns}',
              ),
              ConsoleValueRow(
                label: 'Master peak',
                value:
                    '${controller.meters.masterPeakDb.toStringAsFixed(1)} dBFS',
              ),
              ConsoleValueRow(
                label: 'Master LUFS',
                value: controller.masterLufs == null
                    ? 'below meter floor'
                    : controller.masterLufs!.toStringAsFixed(1),
              ),
              ConsoleValueRow(
                label: 'Clipping',
                value: controller.meters.masterClipping ? 'CLIP' : 'clear',
              ),
              ConsoleValueRow(
                label: 'Live output',
                value: controller.hardwareRate == 0
                    ? 'not running'
                    : 'running',
              ),
              if (controller.fatalError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    controller.fatalError!,
                    style: DwhTypography.monoSm.copyWith(
                      fontSize: 9,
                      color: DwhColors.crimson,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ];
  }

  /// Asks the platform for a folder (SAF `ACTION_OPEN_DOCUMENT_TREE`).
  ///
  /// When the platform channel is unavailable the export still works, into the
  /// app's exports folder, and the panel says so rather than pretending a choice
  /// was made.
  Future<void> _chooseFolder(BuildContext context) async {
    try {
      final chosen = await controller.chooseExportDirectory();
      if (!context.mounted) return;
      if (chosen == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No folder chosen; exports stay in the app folder.'),
          ),
        );
        return;
      }
      setState(() => _export = _export.copyWith(directory: chosen));
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not use that folder: $error')),
      );
    }
  }

  Future<void> _render(BuildContext context) async {
    final stamp = DateTime.now()
        .toIso8601String()
        .replaceAll(':', '-')
        .split('.')
        .first;
    // A default name is offered, but a name the user typed wins — even one that
    // needs sanitising, which happens in ExportSettings.
    final name = _export.name.trim().isEmpty
        ? 'dhwoni_mix_$stamp'
        : _export.name;
    try {
      await controller.renderMix(
        name: name,
        sampleFormat: _export.depth.sampleFormat,
        dither: _export.depth.canDither && _export.dither,
        normalize: _export.normalize,
        sampleRate: _export.sampleRate,
        channels: _export.channels,
        directory: _export.directory,
      );
    } catch (_) {
      // The controller already stored the message; the panel shows it.
    }
    if (!context.mounted) return;
    final verification = controller.lastRenderVerification;
    final path = controller.lastRenderPath;
    // Report what was actually measured in the file, not just that a path
    // exists. A success message with no numbers would hide a bad render.
    final String message;
    if (controller.renderError != null) {
      message = controller.renderError!;
    } else if (verification != null && verification.isValid) {
      final probe = verification.actual!;
      message =
          'Exported ${probe.durationSeconds.toStringAsFixed(2)} s · '
          '${probe.sampleRate} Hz · ${probe.channels} ch · '
          '${probe.bitDepth}-bit · peak '
          '${probe.peakDb.toStringAsFixed(1)} dBFS — verified by re-opening '
          'the file.';
    } else {
      message = 'Rendered to $path';
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: DwhColors.surface,
        content: Text(message, style: DwhTypography.bodySm),
      ),
    );
  }
}

/// The export controls (R-EXP-01/03): name, depth, rate, channels, folder.
///
/// Every control states its consequence in words. "48 kHz (project)" and
/// "48 kHz (resampled from 44.1 kHz)" are different promises, and only one of
/// them is true at a time.
class _ExportControls extends StatelessWidget {
  const _ExportControls({
    required this.settings,
    required this.projectRate,
    required this.onChanged,
    required this.onChooseFolder,
    required this.enabled,
  });

  final ExportSettings settings;
  final int projectRate;
  final ValueChanged<ExportSettings> onChanged;
  final VoidCallback onChooseFolder;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final rate = settings.effectiveRate(projectRate);
    return Column(
      key: const Key('export-controls'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _LabeledField(
          label: 'FILE NAME',
          child: TextFormField(
            key: const Key('export-name-field'),
            initialValue: settings.name,
            enabled: enabled,
            style: DwhTypography.monoSm.copyWith(
              fontSize: dwhMinFontSize,
              color: DwhColors.textPrimary,
            ),
            decoration: InputDecoration(
              isDense: true,
              helperText: settings.fileName,
              helperStyle: DwhTypography.monoSm.copyWith(
                fontSize: dwhMinFontSize,
                color: DwhColors.textSecondary,
              ),
              border: const OutlineInputBorder(),
            ),
            onChanged: (value) => onChanged(settings.copyWith(name: value)),
          ),
        ),
        const SizedBox(height: DwhSpacing.sm),
        _LabeledField(
          label: 'BIT DEPTH',
          child: Row(
            children: [
              for (final depth in ExportDepth.values)
                Padding(
                  padding: const EdgeInsets.only(right: DwhSpacing.xs),
                  child: GestureDetector(
                    key: Key('export-depth-${depth.bits}'),
                    onTap: enabled
                        ? () => onChanged(
                              settings.copyWith(
                                depth: depth,
                                // Dither has no meaning for float, so it is
                                // switched off rather than left on and ignored.
                                dither: depth.canDither && settings.dither,
                              ),
                            )
                        : null,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: DwhSpacing.sm,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: settings.depth == depth
                            ? DwhColors.primaryBlue
                            : DwhColors.surface,
                        border: Border.all(color: DwhColors.graphite),
                      ),
                      child: Text(
                        depth.label,
                        style: DwhTypography.monoSm.copyWith(
                          fontSize: dwhMinFontSize,
                          color: settings.depth == depth
                              ? DwhColors.textPrimary
                              : DwhColors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: DwhSpacing.sm),
        _LabeledField(
          label: 'SAMPLE RATE',
          child: Wrap(
            spacing: DwhSpacing.xs,
            runSpacing: DwhSpacing.xs,
            children: [
              _rateChip(
                context,
                label: '$projectRate (project)',
                value: null,
                enabled: enabled,
              ),
              for (final choice in ExportSettings.rateChoices)
                if (choice != projectRate)
                  _rateChip(
                    context,
                    label: choice == 44100 ? '44.1 kHz' : '${choice ~/ 1000} kHz',
                    value: choice,
                    enabled: enabled,
                  ),
            ],
          ),
        ),
        const SizedBox(height: DwhSpacing.sm),
        _LabeledField(
          label: 'CHANNELS',
          child: Row(
            children: [
              for (final channels in const [1, 2])
                Padding(
                  padding: const EdgeInsets.only(right: DwhSpacing.xs),
                  child: GestureDetector(
                    key: Key('export-channels-$channels'),
                    onTap: enabled
                        ? () => onChanged(settings.copyWith(channels: channels))
                        : null,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: DwhSpacing.sm,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: settings.channels == channels
                            ? DwhColors.primaryBlue
                            : DwhColors.surface,
                        border: Border.all(color: DwhColors.graphite),
                      ),
                      child: Text(
                        channels == 1 ? 'MONO' : 'STEREO',
                        style: DwhTypography.monoSm.copyWith(
                          fontSize: dwhMinFontSize,
                          color: settings.channels == channels
                              ? DwhColors.textPrimary
                              : DwhColors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: DwhSpacing.xs),
        Text(
          // Says what will actually happen, including the case that matters:
          // changing the rate means the render is resampled.
          settings.resamples(projectRate)
              ? 'The mix will be resampled from $projectRate Hz to $rate Hz.'
              : 'Written at the project rate of $projectRate Hz.',
          key: const Key('export-rate-note'),
          style: DwhTypography.bodySm.copyWith(
            fontSize: dwhMinFontSize,
            color: DwhColors.textSecondary,
          ),
        ),
        const SizedBox(height: DwhSpacing.sm),
        _LabeledField(
          label: 'DESTINATION',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                settings.directory?.path ?? 'App exports folder',
                key: const Key('export-destination'),
                style: DwhTypography.monoSm.copyWith(
                  fontSize: dwhMinFontSize,
                  color: DwhColors.textSecondary,
                ),
              ),
              const SizedBox(height: DwhSpacing.xs),
              ConsoleButton(
                key: const Key('export-choose-folder'),
                label: 'CHOOSE FOLDER',
                onPressed: enabled ? onChooseFolder : null,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _rateChip(
    BuildContext context, {
    required String label,
    required int? value,
    required bool enabled,
  }) {
    final selected = settings.sampleRate == value;
    return GestureDetector(
      key: Key('export-rate-${value ?? 'project'}'),
      onTap: enabled ? () => onChanged(settings.copyWith(sampleRate: value)) : null,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: DwhSpacing.sm,
          vertical: 6,
        ),
        decoration: BoxDecoration(
          color: selected ? DwhColors.primaryBlue : DwhColors.surface,
          border: Border.all(color: DwhColors.graphite),
        ),
        child: Text(
          label,
          style: DwhTypography.monoSm.copyWith(
            fontSize: dwhMinFontSize,
            color: selected
                ? DwhColors.textPrimary
                : DwhColors.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _LabeledField extends StatelessWidget {
  const _LabeledField({required this.label, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: DwhTypography.monoSm.copyWith(
            fontSize: dwhMinFontSize,
            color: DwhColors.textSecondary,
          ),
        ),
        const SizedBox(height: 4),
        child,
      ],
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: DwhTypography.bodySm.copyWith(fontSize: 11),
            ),
          ),
          ConsoleToggle(
            label: value ? 'ON' : 'OFF',
            selected: value,
            onChanged: (_) => onChanged(!value),
          ),
        ],
      ),
    );
  }
}
