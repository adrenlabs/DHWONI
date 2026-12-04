// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Insert editor: picks a track, lists its chain, and edits the selected plug-in's
// parameters with the engine's own ranges. Writes are undo-grouped per drag.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../state/project_model.dart';
import '../state/session_controller.dart';
import '../theme/tokens.dart';
import '../state/workspace_presets.dart';
import '../widgets/console.dart';
import '../widgets/workspace_split.dart';

class PluginsScreen extends StatefulWidget {
  const PluginsScreen({super.key, required this.controller});

  final SessionController controller;

  @override
  State<PluginsScreen> createState() => _PluginsScreenState();
}

class _PluginsScreenState extends State<PluginsScreen> {
  String? _trackId;
  String? _effectId;

  SessionController get controller => widget.controller;

  @override
  Widget build(BuildContext context) {
    final project = controller.project;
    if (project == null)
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    final track =
        (_trackId == null ? null : project.trackById(_trackId!)) ??
        project.tracks.firstOrNull;
    if (track == null) {
      return Center(child: Text('No tracks', style: DwhTypography.bodySm));
    }
    final effect = track.effects.firstWhere(
      (e) => e.id == _effectId,
      orElse: () => track.effects.firstOrNull ?? _emptyEffect,
    );
    final hasEffect = effect.id.isNotEmpty;

    // Insert chain and parameter editor are resizable regions (R-WS-01) rather
    // than a fixed 96 px rail: on a phone the parameter editor needs every pixel
    // it can get, and a fixed rail silently steals 96 of them.
    return WorkspaceSplit(
      layout: WorkspacePresets.fx,
      onLayoutChanged: (layout) => WorkspaceLayoutStore().save(layout),
      builder: (context, region, extent) {
        if (region.id == 'chain') return _chainRegion(project, track, extent);
        return _editorRegion(project, track, effect, hasEffect);
      },
    );
  }

  Widget _chainRegion(ProjectModel project, TrackModel track, double extent) {
        return SizedBox(
          width: extent,
          child: ColoredBox(
            color: DwhColors.surface,
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: DwhSpacing.xs),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
                  child: ConsoleLabel('Tracks'),
                ),
                for (final t in project.tracks)
                  GestureDetector(
                    onTap: () => setState(() {
                      _trackId = t.id;
                      _effectId = null;
                    }),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      color: t.id == track.id
                          ? DwhColors.steel
                          : Colors.transparent,
                      child: Row(
                        children: [
                          Container(
                            width: 2,
                            height: 10,
                            color: Color(t.colour),
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              t.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: DwhTypography.bodySm.copyWith(
                                fontSize: 10,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
  }

  Widget _editorRegion(
    ProjectModel project,
    TrackModel track,
    EffectModel effect,
    bool hasEffect,
  ) {
        return Column(
            children: [
              Container(
                height: 32,
                padding: const EdgeInsets.symmetric(horizontal: DwhSpacing.sm),
                decoration: const BoxDecoration(
                  color: DwhColors.background,
                  border: Border(bottom: BorderSide(color: DwhColors.graphite)),
                ),
                child: Row(
                  children: [
                    Text(track.name, style: DwhTypography.titleSm),
                    const SizedBox(width: DwhSpacing.sm),
                    Text(
                      '${track.effects.length}/12 INSERTS',
                      style: DwhTypography.monoSm.copyWith(fontSize: 9),
                    ),
                    const Spacer(),
                    SizedBox(
                      height: 24,
                      child: ConsoleButton(
                        label: 'ADD',
                        style: ConsoleButtonStyle.primary,
                        // The engine caps a chain at 12 inserts; refusing up
                        // front is honest, offering a button that fails is not.
                        onPressed: track.effects.length >= 12
                            ? null
                            : () => _showEffectPicker(track),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(
                height: 30,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(
                    horizontal: DwhSpacing.xs,
                  ),
                  children: [
                    for (var i = 0; i < track.effects.length; i++)
                      _insertChip(track, track.effects[i], i, effect),
                  ],
                ),
              ),
              Expanded(
                child: !hasEffect
                    ? Center(
                        child: Text(
                          'Select an insert to edit',
                          style: DwhTypography.bodySm.copyWith(
                            color: DwhColors.textSecondary,
                          ),
                        ),
                      )
                    : _EffectEditor(
                        controller: controller,
                        track: track,
                        effect: effect,
                      ),
              ),
            ],
          );
  }

  /// One insert chip: tap to select, long-press for reorder/remove.
  ///
  /// Reorder and remove are real engine operations (`move_effect`,
  /// `remove_effect`), not UI-only reordering of a local list.
  Widget _insertChip(
    TrackModel track,
    EffectModel e,
    int index,
    EffectModel selected,
  ) {
    final isSelected = e.id == selected.id;
    return GestureDetector(
      onTap: () => setState(() => _effectId = e.id),
      onLongPress: () => _showInsertMenu(track, e, index),
      child: Container(
        margin: const EdgeInsets.only(right: 4, top: 4, bottom: 4),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isSelected ? DwhColors.primary : DwhColors.steel,
          border: Border.all(
            color: e.enabled ? DwhColors.primaryBlue : DwhColors.graphite,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Insert number, as printed on a console strip.
            Text(
              '${index + 1}',
              style: DwhTypography.monoSm.copyWith(
                fontSize: 8,
                color: isSelected
                    ? DwhColors.onPrimary
                    : DwhColors.textSecondary,
              ),
            ),
            const SizedBox(width: 4),
            Text(
              e.name,
              style: DwhTypography.monoSm.copyWith(
                fontSize: 9,
                color: isSelected
                    ? DwhColors.onPrimary
                    : DwhColors.textSecondary,
              ),
            ),
            if (!e.enabled) ...[
              const SizedBox(width: 3),
              Text(
                'BYP',
                style: DwhTypography.monoSm.copyWith(
                  fontSize: 7,
                  color: DwhColors.amber,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _showInsertMenu(TrackModel track, EffectModel e, int index) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: DwhColors.surface,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              dense: true,
              title: Text(e.name, style: DwhTypography.titleSm),
              subtitle: Text(
                'INSERT ${index + 1} OF ${track.effects.length}',
                style: DwhTypography.monoSm.copyWith(
                  fontSize: 9,
                  color: DwhColors.textSecondary,
                ),
              ),
            ),
            const Divider(height: 1),
            ListTile(
              dense: true,
              enabled: index > 0,
              leading: const Icon(Icons.arrow_left, size: 18),
              title: const Text('MOVE EARLIER'),
              onTap: index > 0 ? () => Navigator.of(ctx).pop('earlier') : null,
            ),
            ListTile(
              dense: true,
              enabled: index < track.effects.length - 1,
              leading: const Icon(Icons.arrow_right, size: 18),
              title: const Text('MOVE LATER'),
              onTap: index < track.effects.length - 1
                  ? () => Navigator.of(ctx).pop('later')
                  : null,
            ),
            ListTile(
              dense: true,
              leading: const Icon(Icons.power_settings_new, size: 18),
              title: Text(e.enabled ? 'BYPASS' : 'ENABLE'),
              onTap: () => Navigator.of(ctx).pop('toggle'),
            ),
            ListTile(
              dense: true,
              leading: Icon(Icons.delete_outline,
                  size: 18, color: DwhColors.crimson),
              title: Text('REMOVE',
                  style: TextStyle(color: DwhColors.crimson)),
              onTap: () => Navigator.of(ctx).pop('remove'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'earlier':
        await controller.moveEffect(track.id, e.id, index - 1);
      case 'later':
        await controller.moveEffect(track.id, e.id, index + 1);
      case 'toggle':
        await controller.toggleEffect(track.id, e.id, !e.enabled);
      case 'remove':
        await controller.removeEffect(track.id, e.id);
        if (mounted && _effectId == e.id) setState(() => _effectId = null);
    }
  }

  /// Insert browser. Only types the engine can build are listed.
  Future<void> _showEffectPicker(TrackModel track) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: DwhColors.surface,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(
              dense: true,
              title: Text('ADD INSERT'),
            ),
            const Divider(height: 1),
            for (final entry in SessionController.effectCatalogue)
              ListTile(
                dense: true,
                title: Text(entry.label, style: DwhTypography.trackName),
                onTap: () => Navigator.of(ctx).pop(entry.type),
              ),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    await controller.addEffect(trackId: track.id, type: choice);
    // Select whatever was just appended, so the parameter panel follows the
    // user's action instead of staying on the previous insert.
    final updated = controller.project?.trackById(track.id);
    if (mounted && updated != null && updated.effects.isNotEmpty) {
      setState(() => _effectId = updated.effects.last.id);
    }
  }

  static const _emptyEffect = EffectModel(
    id: '',
    name: '',
    type: '',
    enabled: false,
    params: <EffectParamModel>[],
  );
}

class _EffectEditor extends StatelessWidget {
  const _EffectEditor({
    required this.controller,
    required this.track,
    required this.effect,
  });

  final SessionController controller;
  final TrackModel track;
  final EffectModel effect;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: DwhSpacing.sm,
            vertical: DwhSpacing.xs,
          ),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: DwhColors.graphite)),
          ),
          child: Row(
            children: [
              Expanded(child: Text(effect.name, style: DwhTypography.titleMd)),
              ConsoleToggle(
                label: effect.enabled ? 'ON' : 'OFF',
                selected: effect.enabled,
                onChanged: (_) => controller.toggleEffect(
                  track.id,
                  effect.id,
                  !effect.enabled,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(
              horizontal: DwhSpacing.md,
              vertical: DwhSpacing.sm,
            ),
            children: [
              for (final param in effect.params)
                _ParamSlider(
                  controller: controller,
                  trackId: track.id,
                  effect: effect,
                  param: param,
                ),
              if (track.automation.isNotEmpty) ...[
                const SizedBox(height: DwhSpacing.md),
                ConsoleLabel('Automation'),
                const SizedBox(height: DwhSpacing.xs),
                for (final lane in track.automation)
                  ConsoleValueRow(
                    label: lane.effectId.isEmpty ? 'track' : lane.effectId,
                    value:
                        '${lane.points.length} pts · ${lane.enabled ? 'ON' : 'OFF'}',
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _ParamSlider extends StatefulWidget {
  const _ParamSlider({
    required this.controller,
    required this.trackId,
    required this.effect,
    required this.param,
  });

  final SessionController controller;
  final String trackId;
  final EffectModel effect;
  final EffectParamModel param;

  @override
  State<_ParamSlider> createState() => _ParamSliderState();
}

class _ParamSliderState extends State<_ParamSlider> {
  double? _dragValue;

  SessionController get controller => widget.controller;

  @override
  Widget build(BuildContext context) {
    final param = widget.param;
    final value = _dragValue ?? param.value;
    final range = param.max - param.min;
    final display = param.unit.isEmpty
        ? value.toStringAsFixed(range < 10 ? 2 : 1)
        : '${value.toStringAsFixed(range < 10 ? 2 : 1)} ${param.unit}';
    return Padding(
      padding: const EdgeInsets.only(bottom: DwhSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  param.id,
                  style: DwhTypography.bodySm.copyWith(fontSize: 10),
                ),
              ),
              Text(display, style: DwhTypography.monoSm.copyWith(fontSize: 10)),
              const SizedBox(width: 4),
              GestureDetector(
                onTap: () {
                  final def = param.defaultValue;
                  controller.setEffectParam(
                    widget.trackId,
                    widget.effect.id,
                    param.id,
                    def,
                  );
                },
                child: const Icon(
                  Icons.restart_alt,
                  size: 13,
                  color: DwhColors.textSecondary,
                ),
              ),
            ],
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
              overlayShape: SliderComponentShape.noOverlay,
            ),
            child: Slider(
              value: value.clamp(param.min, param.max),
              min: param.min,
              max: math.max(param.max, param.min + 0.0001),
              onChanged: (v) => setState(() => _dragValue = v),
              onChangeStart: (_) => widget.controller.beginEditGroup(),
              onChangeEnd: (v) {
                setState(() => _dragValue = null);
                widget.controller.setEffectParam(
                  widget.trackId,
                  widget.effect.id,
                  param.id,
                  v,
                );
                widget.controller.endEditGroup();
              },
            ),
          ),
        ],
      ),
    );
  }
}
