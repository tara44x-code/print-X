import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:print_x/models/job_settings.dart';
import 'package:print_x/services/layout_engine.dart';
import 'package:print_x/services/sources.dart';
import 'package:print_x/theme/neon_theme.dart';
import 'package:print_x/widgets/neon.dart';
import 'package:print_x/widgets/sheet_preview.dart';
import 'package:shared_preferences/shared_preferences.dart';

// PNG بحجم 1×1
final _png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFBQIAX8jx0gAAAABJRU5ErkJggg==');

void main() {
  testWidgets('sheet preview and neon widgets render for every theme', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final controller = ThemeController();
    final sources = [
      PageSource(
          fileName: 'a.png',
          kind: SourceKind.image,
          bytes: _png,
          info: const SourceInfo(300, 200),
          thumb: _png),
    ];
    final sheets = layoutSheets([sources.first.info], [0], JobSettings());

    for (final palette in NeonPalette.all) {
      await controller.setPalette(palette);
      await tester.pumpWidget(NeonScope(
        controller: controller,
        child: MaterialApp(
          home: Scaffold(
            body: NeonBackground(
              child: Column(
                children: [
                  const GlowText('Print-X'),
                  NeonButton(label: 'طباعة', icon: Icons.print, onPressed: () {}),
                  NeonSegmented<FitMode>(
                    values: FitMode.values,
                    selected: FitMode.contain,
                    labelOf: (v) => v.label,
                    onChanged: (_) {},
                  ),
                  Expanded(
                    child: SheetPreview(sheet: sheets.first, sources: sources, gray: true),
                  ),
                ],
              ),
            ),
          ),
        ),
      ));
      await tester.pump();
      expect(find.text('Print-X'), findsOneWidget);
      expect(find.byType(SheetPreview), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });
}
