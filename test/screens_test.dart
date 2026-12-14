// يرسم كل الشاشات بمقاسات موبايل وكمبيوتر ويحفظها كصور (goldens) للمراجعة.
// أي خطأ في التخطيط (overflow) يُفشل الاختبار.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:print_x/app_state.dart';
import 'package:print_x/screens/home_screen.dart';
import 'package:print_x/screens/documents_screen.dart';
import 'package:print_x/screens/scan_screen.dart';
import 'package:print_x/screens/photo_studio_screen.dart';
import 'package:print_x/models/studio.dart';
import 'package:print_x/services/magic_wand.dart';
import 'magic_wand_test.dart' as wand;
import 'package:print_x/screens/passport_screen.dart';
import 'package:print_x/screens/print_setup_screen.dart';
import 'package:print_x/screens/settings_screen.dart';
import 'package:print_x/services/layout_engine.dart';
import 'package:print_x/services/sources.dart';
import 'package:print_x/theme/neon_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

Uint8List _samplePng(int w, int h, int seed) {
  final im = img.Image(width: w, height: h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      im.setPixelRgb(x, y, (x * 255 ~/ w + seed * 60) % 256,
          (y * 255 ~/ h + seed * 30) % 256, (seed * 90 + 120) % 256);
    }
  }
  return img.encodePng(im);
}

Future<void> _loadFonts() async {
  final candidates = [
    '/usr/share/fonts/truetype/noto/NotoNaskhArabic-Regular.ttf',
    '/usr/share/fonts/truetype/noto/NotoSansArabic-Regular.ttf',
    '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',
    'C:/Windows/Fonts/arial.ttf',
  ];
  final loader = FontLoader('TestFont');
  for (final path in candidates) {
    final f = File(path);
    if (f.existsSync()) {
      loader.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
    }
  }
  await loader.load();
  debugFontFamilyOverride = 'TestFont';

  final root = Platform.environment['FLUTTER_ROOT'];
  if (root != null) {
    final icons = File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (icons.existsSync()) {
      final l = FontLoader('MaterialIcons')
        ..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())));
      await l.load();
    }
  }
}

Widget _app(ThemeController theme, AppState state, Widget home) {
  return NeonScope(
    controller: theme,
    child: AppScope(
      state: state,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme.theme,
        builder: (context, child) =>
            Directionality(textDirection: TextDirection.rtl, child: child!),
        home: home,
      ),
    ),
  );
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await _loadFonts();
  });

  AppState stateWithPages() {
    final state = AppState();
    final pngs = [_samplePng(300, 200, 1), _samplePng(200, 300, 2), _samplePng(240, 340, 3)];
    for (var i = 0; i < pngs.length; i++) {
      final dims = i == 0 ? (300, 200) : (i == 1 ? (200, 300) : (240, 340));
      state.sources.add(PageSource(
        fileName: 'photo_${i + 1}.png',
        kind: SourceKind.image,
        bytes: pngs[i],
        info: SourceInfo(dims.$1 * 2.0, dims.$2 * 2.0),
        thumb: pngs[i],
      ));
    }
    return state;
  }

  Future<void> shot(WidgetTester tester, String name, Widget home,
      {Size size = const Size(390, 844), String theme = 'cyber', AppState? state}) async {
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final t = ThemeController()..palette = NeonPalette.byId(theme);
    await tester.pumpWidget(_app(t, state ?? stateWithPages(), home));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.png'));
  }

  testWidgets('home phone', (t) => shot(t, 'home_phone', const HomeScreen()));
  testWidgets('home matrix', (t) => shot(t, 'home_matrix', const HomeScreen(), theme: 'matrix'));
  testWidgets('home day', (t) => shot(t, 'home_day', const HomeScreen(), theme: 'day'));
  testWidgets('home desktop',
      (t) => shot(t, 'home_desktop', const HomeScreen(), size: const Size(1280, 800)));
  testWidgets('setup phone', (t) => shot(t, 'setup_phone', const PrintSetupScreen()));
  testWidgets('setup phone full',
      (t) => shot(t, 'setup_phone_full', const PrintSetupScreen(), size: const Size(390, 2300)));
  testWidgets('setup desktop',
      (t) => shot(t, 'setup_desktop', const PrintSetupScreen(), size: const Size(1280, 800)));
  testWidgets('setup 4 per sheet', (t) {
    final s = stateWithPages()..settings.perSheet = 4;
    return shot(t, 'setup_4up', const PrintSetupScreen(), state: s, theme: 'sunset');
  });
  testWidgets('documents', (t) => shot(t, 'documents_phone', const DocumentsScreen(), theme: 'violet'));
  testWidgets('official docs',
      (t) => shot(t, 'official_phone', const DocumentsScreen(initialTab: 1), theme: 'gold'));
  testWidgets('documents desktop',
      (t) => shot(t, 'documents_desktop', const DocumentsScreen(), size: const Size(1280, 800)));
  testWidgets('home gold full',
      (t) => shot(t, 'home_gold_full', const HomeScreen(), theme: 'gold', size: const Size(390, 1500)));
  for (final fr in [3, 5, 6]) {
    testWidgets('photo studio frame $fr', (tester) async {
      tester.view.physicalSize = const Size(390, 844) * 2;
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final st = StudioSettings()
        ..frame = fr
        ..frameColor = StudioSettings.frameColors[2]
        ..warmth = 0.4;
      await tester.pumpWidget(_app(ThemeController(), AppState(),
          PhotoStudioScreen(jpeg: _samplePng(300, 400, 4), aspect: 0.75, outW: 300, initial: st)));
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.tap(find.text('الإطار'));
      await tester.pump();
      expect(tester.takeException(), isNull);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/studio_frame_$fr.png'));
    });
  }

  testWidgets('photo studio with wall removed', (tester) async {
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final im = wand.portrait();
    final png = img.encodePng(img.Image.fromBytes(
        width: im.w, height: im.h, bytes: im.rgba.buffer, numChannels: 4));
    final st = StudioSettings()
      ..mask = autoErase(im.rgba, im.w, im.h, wand.full(im.w * im.h), 32)
      ..removeBg = true
      ..bgColor = StudioSettings.bgColors[1]
      ..frame = 2;
    await tester.pumpWidget(_app(ThemeController(), AppState(),
        PhotoStudioScreen(jpeg: png, aspect: 0.75, outW: 240, initial: st)));
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(tester.takeException(), isNull);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/studio_bg_removed.png'));
  });

  testWidgets('scanner edges and filters', (tester) async {
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final bytes = File('test/fixtures/scan_photo.jpg').readAsBytesSync();
    final t = ThemeController();
    await tester.pumpWidget(_app(t, AppState(),
        ScanScreen(bytes: bytes, target: const ScanTarget.document(), title: 'سكنر')));
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump(const Duration(milliseconds: 50));
      if (find.text('التالي: الفلتر').evaluate().isNotEmpty &&
          find.byType(CircularProgressIndicator).evaluate().isEmpty) {
        break;
      }
    }
    expect(tester.takeException(), isNull);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/scan_edges.png'));
    await tester.tap(find.text('التالي: الفلتر'));
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump(const Duration(milliseconds: 50));
      if (find.text('تم').evaluate().isNotEmpty &&
          find.byType(CircularProgressIndicator).evaluate().isEmpty) {
        break;
      }
    }
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 600)));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/scan_filters.png'));
  });
  testWidgets('passport', (t) => shot(t, 'passport_phone', const PassportScreen(), theme: 'gold'));
  testWidgets('settings', (t) => shot(t, 'settings_phone', const SettingsScreen()));
  testWidgets('small phone home',
      (t) => shot(t, 'home_small', const HomeScreen(), size: const Size(320, 640)));
  testWidgets('small phone setup',
      (t) => shot(t, 'setup_small', const PrintSetupScreen(), size: const Size(320, 640)));
}
