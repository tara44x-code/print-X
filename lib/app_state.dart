import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models/job_settings.dart';
import 'services/discovery.dart';
import 'services/print_service.dart';
import 'services/sources.dart';

/// حالة التطبيق العامة: الملفات المختارة، الإعدادات، والطابعة المختارة.
class AppState extends ChangeNotifier {
  final List<PageSource> sources = [];
  JobSettings settings = JobSettings();
  PrintTarget target = const SystemTarget();
  List<NetPrinter> savedPrinters = [];
  bool loading = false;
  String? loadingText;

  Future<void> init() async {
    final p = await SharedPreferences.getInstance();
    settings = JobSettings(
      paper: PaperSize.byId(p.getString('paper')),
      fit: FitMode.values[(p.getInt('fit') ?? 0).clamp(0, FitMode.values.length - 1)],
      margin: MarginMode.values[(p.getInt('margin') ?? 1).clamp(0, MarginMode.values.length - 1)],
      highQuality: p.getBool('hq') ?? false,
      reverseSecondPass: p.getBool('reverse2') ?? true,
    );
    final raw = p.getStringList('printers') ?? [];
    savedPrinters = [
      for (final s in raw)
        if (NetPrinter.fromJson(jsonDecode(s) as Map<String, dynamic>) case final np?) np
    ];
    final t = p.getString('target');
    if (t != null && t.startsWith('net:')) {
      final key = t.substring(4);
      final match = savedPrinters.where((e) => e.key == key);
      if (match.isNotEmpty) target = NetworkTarget(match.first);
    } else if (t != null && t.startsWith('win:')) {
      try {
        final name = t.substring(4);
        final list = await Printing.listPrinters();
        final m = list.where((e) => e.name == name);
        if (m.isNotEmpty) target = InstalledPrinterTarget(m.first);
      } catch (_) {}
    }
    notifyListeners();
  }

  /// حفظ الإعدادات الافتراضية (الورق، الاحتواء، الهوامش...).
  Future<void> saveDefaults() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('paper', settings.paper.id);
    await p.setInt('fit', settings.fit.index);
    await p.setInt('margin', settings.margin.index);
    await p.setBool('hq', settings.highQuality);
    await p.setBool('reverse2', settings.reverseSecondPass);
  }

  void update(void Function(JobSettings s) change) {
    change(settings);
    notifyListeners();
    saveDefaults();
  }

  Future<void> setTarget(PrintTarget t) async {
    target = t;
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    switch (t) {
      case SystemTarget():
        await p.remove('target');
      case InstalledPrinterTarget(:final printer):
        await p.setString('target', 'win:${printer.name}');
      case NetworkTarget(:final printer):
        if (!savedPrinters.any((e) => e.key == printer.key)) {
          savedPrinters.add(printer);
          await _savePrinters();
        }
        await p.setString('target', 'net:${printer.key}');
    }
  }

  Future<void> forgetPrinter(NetPrinter printer) async {
    savedPrinters.removeWhere((e) => e.key == printer.key);
    if (target case NetworkTarget(printer: final tp) when tp.key == printer.key) {
      target = const SystemTarget();
      (await SharedPreferences.getInstance()).remove('target');
    }
    await _savePrinters();
    notifyListeners();
  }

  Future<void> _savePrinters() async {
    final p = await SharedPreferences.getInstance();
    await p.setStringList(
        'printers', [for (final e in savedPrinters) jsonEncode(e.toJson())]);
  }

  Future<String?> addFiles(List<({String name, Uint8List bytes})> files) async {
    loading = true;
    final errors = <String>[];
    for (final f in files) {
      loadingText = 'جاري تجهيز ${f.name}';
      notifyListeners();
      try {
        final pages = await SourceLoader.load(f.name, f.bytes, onPage: (n) {
          loadingText = 'جاري قراءة ${f.name} • صفحة $n';
          notifyListeners();
        });
        sources.addAll(pages);
      } catch (e) {
        errors.add('${f.name}: لا يمكن فتح الملف');
        debugPrint('load error ${f.name}: $e');
      }
    }
    loading = false;
    loadingText = null;
    notifyListeners();
    return errors.isEmpty ? null : errors.join('\n');
  }

  void addPrepared(List<PageSource> pages) {
    sources.addAll(pages);
    notifyListeners();
  }

  void removeAt(int i) {
    sources.removeAt(i);
    notifyListeners();
  }

  /// [to] هو الموضع النهائي بعد إزالة العنصر من مكانه القديم.
  void move(int from, int to) {
    final item = sources.removeAt(from);
    sources.insert(to.clamp(0, sources.length), item);
    notifyListeners();
  }

  void clear() {
    sources.clear();
    settings.pageRange = '';
    notifyListeners();
  }
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child})
      : super(notifier: state);

  static AppState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
