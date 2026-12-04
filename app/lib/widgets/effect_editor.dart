// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-FX-04: every effect parameter is editable with a numeric value.
//
// The engine has always carried per-parameter ranges, units and log flags; the
// mixer only ever let a user toggle an effect on and off, so the parameters were
// unreachable. This panel reads the ranges from the document rather than
// hard-coding them, so an effect's own definition decides what is legal.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../state/effect_presets.dart';
import '../state/project_model.dart';
import '../state/session_controller.dart';
import '../theme/adaptive.dart';
import '../theme/tokens.dart';
import 'eq_curve.dart';
import 'numeric_field.dart';

/// One row: a slider for the hand, a numeric field for the head.
///
/// Both write the same value through `setEffectParam`, which clamps against the
/// parameter's own min/max. A user who knows the number types it; a user who is
/// hunting sweeps it.
class EffectParamRow extends StatelessWidget {
  const EffectParamRow({
    super.key,
    required this.controller,
    required this.trackId,
    required this.effectId,
    required this.param,
    this.sliderHeight = 32,
  });

  final SessionController controller;
  final String trackId;
  final String effectId;
  final EffectParamModel param;
  final double sliderHeight;

  @override
  Widget build(BuildContext context) {
    // A logarithmic parameter (frequency, ratio) sweeps by octaves or decades;
    // a linear slider would spend most of its travel in the inaudible top end.
    final sliderValue = param.logarithmic
        ? _logPosition(param.value, param.min, param.max)
        : param.value.clamp(param.min, param.max);

    return Padding(
      padding: const EdgeInsets.only(bottom: DwhSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  param.label.isEmpty ? param.id : param.label,
                  style: DwhTypography.bodySm.copyWith(
                    color: DwhColors.textSecondary,
                  ),
                ),
              ),
              Text(
                _format(param.value, param.unit),
                key: Key('fx-value-$effectId-${param.id}'),
                style: DwhTypography.monoSm.copyWith(
                  fontSize: dwhMinFontSize,
                  color: DwhColors.textPrimary,
                ),
              ),
            ],
          ),
          SizedBox(
            height: sliderHeight,
            child: SliderTheme(
              data: SliderThemeData(
                trackHeight: 3,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                overlayShape: SliderComponentShape.noOverlay,
                activeTrackColor: DwhColors.primary,
                inactiveTrackColor: DwhColors.graphite,
                thumbColor: DwhColors.textPrimary,
              ),
              child: Slider(
                key: Key('fx-slider-$effectId-${param.id}'),
                value: sliderValue.clamp(
                  param.logarithmic ? 0.0 : param.min,
                  param.logarithmic ? 1.0 : param.max,
                ),
                min: param.logarithmic ? 0.0 : param.min,
                max: param.logarithmic ? 1.0 : param.max,
                onChangeStart: (_) => controller.beginEditGroup(),
                onChanged: (v) {
                  final actual = param.logarithmic
                      ? _logValue(v, param.min, param.max)
                      : v;
                  controller.setEffectParam(
                    trackId,
                    effectId,
                    param.id,
                    actual,
                    group: false,
                  );
                },
                onChangeEnd: (_) {
                  controller.scheduleAutosave(
                    delay: const Duration(seconds: 1),
                  );
                },
              ),
            ),
          ),
          DwhNumericField(
            label: param.label.isEmpty ? param.id : param.label,
            unit: param.unit.isEmpty ? '' : ' ${param.unit}',
            value: param.value,
            min: param.min,
            max: param.max,
            decimals: param.logarithmic ? 1 : 2,
            onCommit: (v) =>
                controller.setEffectParam(trackId, effectId, param.id, v),
          ),
          if (param.value != param.defaultValue)
            Align(
              alignment: Alignment.centerRight,
              child: GestureDetector(
                key: Key('fx-reset-$effectId-${param.id}'),
                onTap: () =>
                    controller.resetEffectParam(trackId, effectId, param.id),
                child: Text(
                  'RESET',
                  style: DwhTypography.monoSm.copyWith(
                    fontSize: dwhMinFontSize,
                    color: DwhColors.cyan,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Formats a value with its unit, without inventing precision.
  static String _format(double value, String unit) {
    final text = value.abs() >= 100
        ? value.toStringAsFixed(0)
        : value.toStringAsFixed(value == value.roundToDouble() ? 0 : 2);
    return unit.isEmpty ? text : '$text $unit';
  }

  /// Logarithmic position -> value. Guards zero/negative bounds, which a
  /// linear-only parameter should never reach but a malformed document could.
  static double _logValue(double position, double min, double max) {
    if (min <= 0 || max <= 0 || max <= min) {
      return min + position * (max - min);
    }
    return min * math.pow(max / min, position).toDouble();
  }

  /// Value -> logarithmic position, the inverse of [_logValue].
  static double _logPosition(double value, double min, double max) {
    if (min <= 0 || max <= 0 || max <= min || value <= 0) {
      if (max <= min) return 0;
      return ((value - min) / (max - min)).clamp(0.0, 1.0);
    }
    final position = math.log(value / min) / math.log(max / min);
    return position.clamp(0.0, 1.0);
  }
}

/// A panel listing every parameter of one effect.
class EffectEditor extends StatefulWidget {
  const EffectEditor({
    super.key,
    required this.controller,
    required this.trackId,
    required this.effect,
    this.presetStore,
  });

  final SessionController controller;
  final String trackId;
  final EffectModel effect;

  /// Injected by tests; in the app the store resolves the documents directory.
  final EffectPresetStore? presetStore;

  @override
  State<EffectEditor> createState() => _EffectEditorState();
}

class _EffectEditorState extends State<EffectEditor> {
  late final EffectPresetStore _store =
      widget.presetStore ?? EffectPresetStore();
  List<EffectPreset> _presets = const [];
  String? _status;

  SessionController get controller => widget.controller;
  String get trackId => widget.trackId;
  EffectModel get effect => widget.effect;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final presets = await _store.load();
    if (!mounted) return;
    setState(() => _presets = presets);
  }

  Future<void> _savePreset() async {
    // Named after the track and effect so a list of presets is identifiable
    // without opening each one; the timestamp keeps names unique.
    final name =
        '${effect.name} '
        '${DateTime.now().toIso8601String().substring(11, 19)}';
    final next = await _store.save(EffectPreset.fromEffect(effect, name: name));
    if (!mounted) return;
    setState(() {
      _presets = next;
      _status = 'Saved preset "$name"';
    });
  }

  Future<void> _applyPreset(EffectPreset preset) async {
    // A preset restores the whole effect, not just the values: an equaliser
    // preset applied over a compressor would otherwise hide its own controls.
    // The live effect is replaced at the same slot, with all parameters arriving
    // in one edit so a single undo puts the old effect back.
    final chain =
        controller.project?.trackById(trackId)?.effects ??
        const <EffectModel>[];
    final index = chain.indexWhere((e) => e.id == effect.id);
    await controller.removeEffect(trackId, effect.id);
    await controller.addEffect(
      trackId: trackId,
      type: preset.type,
      index: index >= 0 ? index : null,
      params: preset.params,
      mix: preset.mix,
    );
    if (!mounted) return;
    setState(() => _status = 'Loaded preset "${preset.name}"');
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      key: Key('effect-editor-${effect.id}'),
      padding: const EdgeInsets.all(DwhSpacing.sm),
      decoration: BoxDecoration(
        color: DwhColors.surface,
        border: Border.all(color: DwhColors.graphite),
      ),
      // A compressor can expose a dozen parameters, which is taller than the
      // bottom sheet on a short phone. The panel scrolls rather than shrinking
      // text below the minimum readable size or clipping the last controls.
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    effect.name,
                    style: DwhTypography.titleSm.copyWith(fontSize: 14),
                  ),
                ),
                // Bypass is a real document edit, and it is stated in words so the
                // state is readable without interpreting a colour.
                GestureDetector(
                  key: Key('fx-bypass-${effect.id}'),
                  onTap: () => controller.toggleEffect(
                    trackId,
                    effect.id,
                    !effect.enabled,
                  ),
                  child: Text(
                    effect.enabled ? 'ON' : 'BYPASSED',
                    style: DwhTypography.monoSm.copyWith(
                      fontSize: dwhMinFontSize,
                      color: effect.enabled
                          ? DwhColors.emerald
                          : DwhColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: DwhSpacing.xs),
            // Preset controls (R-FX-06). Save snapshots exactly what is on screen;
            // the chips below load a stored preset over this slot.
            Row(
              children: [
                Expanded(
                  child: Text(
                    _status ?? 'Presets',
                    key: const Key('fx-preset-status'),
                    style: DwhTypography.monoSm.copyWith(
                      fontSize: dwhMinFontSize,
                      color: DwhColors.textSecondary,
                    ),
                  ),
                ),
                TextButton(
                  key: Key('fx-preset-save-${effect.id}'),
                  onPressed: _savePreset,
                  child: Text(
                    'SAVE PRESET',
                    style: DwhTypography.monoSm.copyWith(
                      fontSize: dwhMinFontSize,
                      color: DwhColors.emerald,
                    ),
                  ),
                ),
              ],
            ),
            if (_presets.isNotEmpty)
              Wrap(
                spacing: DwhSpacing.xs,
                runSpacing: DwhSpacing.xs,
                children: [
                  for (final preset in _presets)
                    InkWell(
                      key: Key('fx-preset-load-${preset.id}'),
                      onTap: () => _applyPreset(preset),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: DwhSpacing.xs,
                          vertical: 2,
                        ),
                        child: Text(
                          preset.name,
                          style: DwhTypography.monoSm.copyWith(
                            fontSize: dwhMinFontSize,
                            color: DwhColors.textPrimary,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            // The curve is drawn only for the parametric EQ, and it is drawn
            // from the effect's own parameters (R-FX-08), so moving a GAIN
            // slider above reshapes it as the value changes.
            if (effect.type == 'parametric_eq') ...[
              const SizedBox(height: DwhSpacing.sm),
              EqCurve(
                effect: effect,
                sampleRate: (controller.project?.settings.sampleRate ?? 48000)
                    .toDouble(),
              ),
            ],
            const SizedBox(height: DwhSpacing.sm),
            if (effect.params.isEmpty)
              Text(
                'This effect exposes no parameters.',
                style: DwhTypography.bodySm.copyWith(
                  color: DwhColors.textSecondary,
                ),
              )
            else
              for (final param in effect.params)
                EffectParamRow(
                  controller: controller,
                  trackId: trackId,
                  effectId: effect.id,
                  param: param,
                ),
          ],
        ),
      ),
    );
  }
}
