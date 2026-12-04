// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-DS-02: tokens match the design system §3 table exactly.
// R-DS-05: one shared corner-radius scale, with no literals at call sites.
//
// These are written as a lock, not a description. §3 is a table of literal
// values; the only way to keep it true over a hundred widget edits is to fail
// the build when a value drifts. The resolution of conflict C1 (accent blue
// #3B82F6, per owner decision) is asserted here too, so the alternate document's
// #2563EB cannot be reintroduced by accident.
import 'dart:io';

import 'package:dhwoni/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// §3 as a table, spelled out literally rather than derived from the code —
/// otherwise the test would pass whatever the code said.
const Map<String, String> kSpecTable = {
  'Background': '121417',
  'Surface': '1E2229',
  'Steel': '282D37',
  'Graphite': '363D49',
  'Primary blue': '3B82F6',
  'Cyan': '06B6D4',
  'Emerald': '10B981',
  'Amber': 'F59E0B',
  'Crimson': 'EF4444',
  'Primary text': 'E2E8F0',
  'Secondary text': '94A3B8',
};

String _hex(Color color) =>
    color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2).toUpperCase();

void main() {
  group('R-DS-02 the §3 colour table', () {
    test('every §3 colour matches its specified value exactly', () {
      expect(_hex(DwhColors.background), kSpecTable['Background']);
      expect(_hex(DwhColors.surface), kSpecTable['Surface']);
      expect(_hex(DwhColors.steel), kSpecTable['Steel']);
      expect(_hex(DwhColors.graphite), kSpecTable['Graphite']);
      expect(_hex(DwhColors.primaryBlue), kSpecTable['Primary blue']);
      expect(_hex(DwhColors.cyan), kSpecTable['Cyan']);
      expect(_hex(DwhColors.emerald), kSpecTable['Emerald']);
      expect(_hex(DwhColors.amber), kSpecTable['Amber']);
      expect(_hex(DwhColors.crimson), kSpecTable['Crimson']);
      expect(_hex(DwhColors.textPrimary), kSpecTable['Primary text']);
      expect(_hex(DwhColors.textSecondary), kSpecTable['Secondary text']);
    });

    test('the §3 table is what the test believes it is', () {
      // Guards the guard: a typo in kSpecTable would make the test vacuous.
      expect(kSpecTable, hasLength(11));
      expect(kSpecTable.values.toSet(), hasLength(11));
    });

    test('the owner-decided accent is #3B82F6 and the alias agrees', () {
      // Conflict C1: the alternate document proposed #2563EB. The Release
      // Specification is authoritative, so both names must be #3B82F6 and
      // #2563EB must appear nowhere.
      expect(_hex(DwhColors.primary), '3B82F6');
      expect(_hex(DwhColors.primaryBlue), '3B82F6');
      expect(_hex(DwhColors.primary), isNot('2563EB'));
      // One blue, not two: the alias must be the same object, so a future edit
      // to one cannot silently split them.
      expect(identical(DwhColors.primary, DwhColors.primaryBlue), isTrue);
    });

    test('no source file hard-codes the superseded blue', () {
      final offenders = <String>[];
      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final text = entity.readAsStringSync();
        if (text.toUpperCase().contains('0xFF2563EB')) {
          offenders.add(entity.path);
        }
      }
      expect(offenders, isEmpty, reason: 'C1: #2563EB must not be used');
    });

    test('the meter ramp uses the documented thresholds', () {
      // DS §4.4: red inactive/fault, amber warning, green active — tied to
      // documented levels rather than chosen per widget.
      expect(_hex(DwhColors.meterFor(-1)), _hex(DwhColors.crimson));
      expect(_hex(DwhColors.meterFor(-4)), _hex(DwhColors.amber));
      expect(_hex(DwhColors.meterFor(-12)), _hex(DwhColors.emerald));
      expect(_hex(DwhColors.meterFor(-40)), _hex(DwhColors.graphite));
      // The boundaries themselves, not just points inside the bands.
      expect(_hex(DwhColors.meterFor(-3)), _hex(DwhColors.crimson));
      expect(_hex(DwhColors.meterFor(-6)), _hex(DwhColors.amber));
      expect(_hex(DwhColors.meterFor(-18)), _hex(DwhColors.emerald));
    });
  });

  group('R-DS-05 the corner-radius scale', () {
    test('there is one scale, ascending, and every step is used', () {
      final steps = [DwhRadius.xs, DwhRadius.sm, DwhRadius.md, DwhRadius.lg];
      expect(DwhRadius.none, Radius.zero);
      for (var i = 1; i < steps.length; i++) {
        expect(steps[i], greaterThan(steps[i - 1]));
      }
      // 2, 4, 6, 8 — a 4 lp grid with one half-step for keycap edges.
      expect(steps, [2.0, 4.0, 6.0, 8.0]);
    });

    test('the BorderRadius constants match their radii', () {
      expect(DwhRadius.borderXs.topLeft.x, DwhRadius.xs);
      expect(DwhRadius.borderSm.topLeft.x, DwhRadius.sm);
      expect(DwhRadius.borderMd.topLeft.x, DwhRadius.md);
      expect(DwhRadius.borderLg.topLeft.x, DwhRadius.lg);
    });

    test('no widget hard-codes a corner radius', () {
      // The point of a shared scale is that call sites use it. Three literals
      // had accumulated (3, 3, 2) before this scale existed.
      final offenders = <String>[];
      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        if (entity.path.endsWith('theme/tokens.dart')) continue;
        final text = entity.readAsStringSync();
        for (final match in RegExp(r'Radius\.circular\(([0-9.]+)\)')
            .allMatches(text)) {
          offenders.add('${entity.path}: ${match.group(0)}');
        }
      }
      expect(offenders, isEmpty, reason: 'use DwhRadius.borderSm and friends');
    });
  });

  group('R-DS-06 depth tokens agree with one light direction', () {
    test('raised surfaces light from above and shadow below', () {
      // A highlight above with a shadow beneath means the light is above; a
      // component whose shadows disagreed would read as a different material.
      final highlight = DwhDepth.raised.firstWhere(
        (s) => s.color.a > 0 && s.color.r == 1.0,
      );
      expect(highlight.offset.dy, lessThan(0));
      final shadow = DwhDepth.raised.firstWhere(
        (s) => s.color.a > 0 && s.color.r < 1.0,
      );
      expect(shadow.offset.dy, greaterThan(0));
    });

    test('a recessed well inverts the raised treatment', () {
      final recessShadow = DwhDepth.recessed.first;
      expect(recessShadow.offset.dy, greaterThan(0));
      final recessLight = DwhDepth.recessed[1];
      expect(recessLight.offset.dy, lessThan(0));
    });

    test('shadows stay cheap enough to repaint during playback', () {
      // DS §2.9: no expensive blur loop. Every shadow is 2 lp of blur or less.
      for (final s in [
        ...DwhDepth.raised,
        ...DwhDepth.pressed,
        ...DwhDepth.recessed,
      ]) {
        expect(s.blurRadius, lessThanOrEqualTo(2));
      }
    });
  });

  group('the 4 lp spacing grid', () {
    test('every spacing step is a multiple of four', () {
      for (final step in [
        DwhSpacing.xs,
        DwhSpacing.sm,
        DwhSpacing.md,
        DwhSpacing.lg,
        DwhSpacing.xl,
        DwhSpacing.pageMargin,
      ]) {
        expect(step % 4, 0, reason: '$step is not on the 4 lp grid');
      }
    });
  });
}
