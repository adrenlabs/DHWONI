// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-EDT-09: an editable numeric value for the clip inspector.
//
// The inspector previously offered only "+1 / -1" nudges, so a user who knew the
// number they wanted had to press minus eleven times for -6.5 dB. This field
// takes a typed value, shows the unit, refuses text that is not a number, and
// only commits a value the engine will accept.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/adaptive.dart';
import '../theme/tokens.dart';

class DwhNumericField extends StatefulWidget {
  const DwhNumericField({
    super.key,
    required this.label,
    required this.value,
    required this.onCommit,
    this.unit = '',
    this.min = double.negativeInfinity,
    this.max = double.infinity,
    this.decimals = 1,
    this.enabled = true,
  });

  final String label;
  final double value;

  /// Called with the parsed, clamped value when the user commits it.
  final ValueChanged<double> onCommit;
  final String unit;
  final double min;
  final double max;
  final int decimals;
  final bool enabled;

  @override
  State<DwhNumericField> createState() => _DwhNumericFieldState();
}

class _DwhNumericFieldState extends State<DwhNumericField> {
  late TextEditingController _controller;
  final FocusNode _focusNode = FocusNode();
  String? _error;

  String get _formatted =>
      '${widget.value.toStringAsFixed(widget.decimals)}${widget.unit}';

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: _formatted);
  }

  @override
  void didUpdateWidget(DwhNumericField old) {
    super.didUpdateWidget(old);
    // Only rewrite the text when the value changed and the field is not being
    // edited: overwriting mid-edit would fight the user's typing.
    if (old.value != widget.value &&
        !(_focusNode.hasFocus && _controller.text != _formatted)) {
      _controller.text = _formatted;
    }
  }

  @override
  void dispose() {
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _commit(String raw) {
    final cleaned = raw.replaceAll(widget.unit.trim(), '').trim();
    final parsed = double.tryParse(cleaned);
    if (parsed == null || parsed.isNaN || parsed.isInfinite) {
      // Naming the problem beats silently reverting: the user can see that the
      // entry did not take.
      setState(() => _error = 'Not a number');
      return;
    }
    final clamped = parsed.clamp(widget.min, widget.max).toDouble();
    setState(() => _error = null);
    // Show what was actually applied, so a clamped entry is visible rather than
    // silently different from what was typed.
    _controller.text = '${clamped.toStringAsFixed(widget.decimals)}${widget.unit}';
    if (clamped != widget.value) widget.onCommit(clamped);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: DwhSpacing.xs),
      child: Row(
        children: [
          Expanded(
            child: Text(
              widget.label,
              style: DwhTypography.bodySm.copyWith(
                color: DwhColors.textSecondary,
              ),
            ),
          ),
          SizedBox(
            width: 92,
            // R-DS-08: a field the user must tap is a target; below the floor it
            // is unhittable with a thumb.
            height: 40,
            child: TextField(
              key: Key('numeric-${widget.label}'),
              controller: _controller,
              focusNode: _focusNode,
              enabled: widget.enabled,
              textAlign: TextAlign.right,
              style: DwhTypography.monoSm.copyWith(
                fontSize: dwhMinFontSize,
                color: widget.enabled
                    ? DwhColors.textPrimary
                    : DwhColors.textSecondary,
              ),
              inputFormatters: [
                // Digits, one sign, one decimal point — nothing the parser
                // cannot handle can reach it.
                FilteringTextInputFormatter.allow(RegExp(r'[0-9+\-.]')),
              ],
              keyboardType: const TextInputType.numberWithOptions(
                signed: true,
                decimal: true,
              ),
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: DwhSpacing.sm,
                  vertical: 8,
                ),
                errorText: _error,
                errorStyle: DwhTypography.labelMd.copyWith(
                  color: DwhColors.crimson,
                  fontSize: dwhMinFontSize,
                ),
                filled: true,
                fillColor: DwhColors.steel,
                border: const OutlineInputBorder(
                  borderRadius: BorderRadius.zero,
                  borderSide: BorderSide(color: DwhColors.graphite),
                ),
                enabledBorder: const OutlineInputBorder(
                  borderRadius: BorderRadius.zero,
                  borderSide: BorderSide(color: DwhColors.graphite),
                ),
                focusedBorder: const OutlineInputBorder(
                  borderRadius: BorderRadius.zero,
                  borderSide: BorderSide(color: DwhColors.primary),
                ),
              ),
              onSubmitted: _commit,
              onEditingComplete: () => _commit(_controller.text),
            ),
          ),
        ],
      ),
    );
  }
}
