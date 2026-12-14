import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

class NeonPalette {
  const NeonPalette({
    required this.id,
    required this.name,
    required this.primary,
    required this.secondary,
    required this.background,
    required this.surface,
    required this.text,
    this.dark = true,
  });

  final String id;
  final String name;
  final Color primary;
  final Color secondary;
  final Color background;
  final Color surface;
  final Color text;
  final bool dark;

  Color get muted => text.withValues(alpha: 0.62);

  static const all = <NeonPalette>[
    NeonPalette(
      id: 'cyber',
      name: 'سايبر',
      primary: Color(0xFF00F0FF),
      secondary: Color(0xFFFF2BD6),
      background: Color(0xFF060914),
      surface: Color(0xFF0D1326),
      text: Color(0xFFE8F7FF),
    ),
    NeonPalette(
      id: 'matrix',
      name: 'ماتريكس',
      primary: Color(0xFF39FF14),
      secondary: Color(0xFF00FFC6),
      background: Color(0xFF020904),
      surface: Color(0xFF07160B),
      text: Color(0xFFE4FFE9),
    ),
    NeonPalette(
      id: 'sunset',
      name: 'غروب',
      primary: Color(0xFFFF7A00),
      secondary: Color(0xFFFF2E63),
      background: Color(0xFF120509),
      surface: Color(0xFF210B12),
      text: Color(0xFFFFEEF0),
    ),
    NeonPalette(
      id: 'violet',
      name: 'بنفسجي',
      primary: Color(0xFFB026FF),
      secondary: Color(0xFF4D8BFF),
      background: Color(0xFF090517),
      surface: Color(0xFF140C2A),
      text: Color(0xFFF1EAFF),
    ),
    NeonPalette(
      id: 'gold',
      name: 'ذهبي',
      primary: Color(0xFFFFD60A),
      secondary: Color(0xFFFF8C00),
      background: Color(0xFF0D0B03),
      surface: Color(0xFF1C1807),
      text: Color(0xFFFFF9E0),
    ),
    NeonPalette(
      id: 'day',
      name: 'نهاري',
      primary: Color(0xFF6C2BFF),
      secondary: Color(0xFF00A7C4),
      background: Color(0xFFF2F4FB),
      surface: Color(0xFFFFFFFF),
      text: Color(0xFF151A2D),
      dark: false,
    ),
  ];

  static NeonPalette byId(String? id) =>
      all.firstWhere((p) => p.id == id, orElse: () => all.first);
}

/// يحفظ الثيم وشدة التوهج.
class ThemeController extends ChangeNotifier {
  NeonPalette palette = NeonPalette.all.first;
  double glow = 0.8;

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    palette = NeonPalette.byId(p.getString('theme'));
    glow = p.getDouble('glow') ?? 0.8;
    notifyListeners();
  }

  Future<void> setPalette(NeonPalette value) async {
    palette = value;
    notifyListeners();
    (await SharedPreferences.getInstance()).setString('theme', value.id);
  }

  Future<void> setGlow(double value) async {
    glow = value;
    notifyListeners();
    (await SharedPreferences.getInstance()).setDouble('glow', value);
  }

  ThemeData get theme => buildTheme(palette);
}

/// للاختبارات فقط: خط محلي بدل تحميل Cairo من الإنترنت.
String? debugFontFamilyOverride;

ThemeData buildTheme(NeonPalette p) {
  final override = debugFontFamilyOverride;
  final base = override != null
      ? ThemeData(
          brightness: p.dark ? Brightness.dark : Brightness.light,
          useMaterial3: true,
          fontFamily: override)
      : (p.dark ? ThemeData.dark(useMaterial3: true) : ThemeData.light(useMaterial3: true));
  final scheme = ColorScheme.fromSeed(
    seedColor: p.primary,
    brightness: p.dark ? Brightness.dark : Brightness.light,
  ).copyWith(
    primary: p.primary,
    secondary: p.secondary,
    surface: p.surface,
    onSurface: p.text,
    onPrimary: p.dark ? Colors.black : Colors.white,
  );
  TextTheme text;
  if (override != null) {
    text = base.textTheme;
  } else {
    try {
      text = GoogleFonts.cairoTextTheme(base.textTheme);
    } catch (_) {
      text = base.textTheme;
    }
  }
  text = text.apply(bodyColor: p.text, displayColor: p.text);
  return base.copyWith(
    colorScheme: scheme,
    scaffoldBackgroundColor: p.background,
    textTheme: text,
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      elevation: 0,
      foregroundColor: p.text,
      centerTitle: true,
      titleTextStyle: text.titleLarge?.copyWith(fontWeight: FontWeight.w800, color: p.text),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: p.primary.withValues(alpha: 0.5)),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: p.surface,
      contentTextStyle: text.bodyMedium?.copyWith(color: p.text),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: p.primary.withValues(alpha: 0.6)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.background.withValues(alpha: 0.6),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: p.primary.withValues(alpha: 0.35)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: p.primary, width: 1.6),
      ),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: p.primary,
      thumbColor: p.primary,
      overlayColor: p.primary.withValues(alpha: 0.2),
      inactiveTrackColor: p.primary.withValues(alpha: 0.2),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.primary : p.muted),
      trackColor: WidgetStateProperty.resolveWith((s) =>
          s.contains(WidgetState.selected)
              ? p.primary.withValues(alpha: 0.35)
              : p.text.withValues(alpha: 0.1)),
    ),
  );
}

/// وصول سريع للثيم الحالي من أي ويدجت.
class NeonScope extends InheritedNotifier<ThemeController> {
  const NeonScope({super.key, required ThemeController controller, required super.child})
      : super(notifier: controller);

  static ThemeController of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<NeonScope>()!.notifier!;
}
