import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app_state.dart';
import '../models/doc_types.dart';
import '../models/job_settings.dart';
import '../services/layout_engine.dart';
import '../services/print_service.dart';
import '../services/sources.dart';
import '../theme/neon_theme.dart';
import '../widgets/neon.dart';
import '../widgets/sheet_preview.dart';
import 'print_flow.dart';
import 'pickers.dart';
import 'scan_screen.dart';

/// المستمسكات (عدة بطاقات بورقة وحدة) + الكتب الرسمية (سكنر صفحات).
class DocumentsScreen extends StatefulWidget {
  const DocumentsScreen({super.key, this.initialTab = 0});
  final int initialTab;

  @override
  State<DocumentsScreen> createState() => _DocumentsScreenState();
}

class _DocumentsScreenState extends State<DocumentsScreen> {
  late int _tab = widget.initialTab;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_tab == 0 ? 'المستمسكات' : 'الكتب الرسمية')),
      body: NeonBackground(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: _TabButton(
                        icon: Icons.badge_rounded,
                        label: 'المستمسكات',
                        selected: _tab == 0,
                        onTap: () => setState(() => _tab = 0),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _TabButton(
                        icon: Icons.description_rounded,
                        label: 'الكتب الرسمية',
                        selected: _tab == 1,
                        onTap: () => setState(() => _tab = 1),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: IndexedStack(
                  index: _tab,
                  children: const [_IdDocsTab(), _OfficialTab()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = NeonScope.of(context);
    final p = t.palette;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          gradient: selected ? LinearGradient(colors: [p.primary, p.secondary]) : null,
          border: selected ? null : Border.all(color: p.primary.withValues(alpha: 0.4)),
          boxShadow: selected ? neonGlow(p.primary, t.glow * 0.7, spread: 0.5) : null,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon,
                size: 20,
                color: selected ? (p.dark ? Colors.black : Colors.white) : p.primary),
            const SizedBox(width: 8),
            Flexible(
              child: Text(label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: selected ? (p.dark ? Colors.black : Colors.white) : p.text)),
            ),
          ],
        ),
      ),
    );
  }
}

// ───────────────────────── المستمسكات ─────────────────────────

class _IdDocsTab extends StatefulWidget {
  const _IdDocsTab();

  @override
  State<_IdDocsTab> createState() => _IdDocsTabState();
}

class _IdDocsTabState extends State<_IdDocsTab> {
  final List<DocItem> _items = [];
  List<DocTemplate> _templates = [];
  CardPrintMode _mode = CardPrintMode.duplex;
  DuplexMode _method = DuplexMode.manual;
  int _copies = 1;
  bool _busy = false;
  int _page = 0;
  final _pageCtrl = PageController();
  bool _centerV = false;
  bool _cutGuides = true;
  double _gapMm = 8;
  double _backDx = 0;
  double _backDy = 0;

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    final p = await SharedPreferences.getInstance();
    _mode = CardPrintMode.values[(p.getInt('card_mode') ?? 0).clamp(0, 1)];
    _method = p.getInt('card_method') == DuplexMode.printer.index
        ? DuplexMode.printer
        : DuplexMode.manual;
    _centerV = p.getBool('card_center') ?? false;
    _cutGuides = p.getBool('card_cut') ?? true;
    _gapMm = p.getDouble('card_gap') ?? 8;
    _backDx = p.getDouble('card_back_dx') ?? 0;
    _backDy = p.getDouble('card_back_dy') ?? 0;
    _templates = await DocTemplate.load();
    final first = await DocSizes.newItem(DocType.all.first);
    if (mounted) setState(() => _items.add(first));
  }

  Future<void> _savePrefs() async {
    final p = await SharedPreferences.getInstance();
    await p.setInt('card_mode', _mode.index);
    await p.setInt('card_method', _method.index);
    await p.setBool('card_center', _centerV);
    await p.setBool('card_cut', _cutGuides);
    await p.setDouble('card_gap', _gapMm);
    await p.setDouble('card_back_dx', _backDx);
    await p.setDouble('card_back_dy', _backDy);
  }

  ScanTarget _target(DocItem item) => ScanTarget.card(
        aspect: item.aspect,
        outW: (item.wMm / 25.4 * 300).round(),
      );

  /// تصوير جديد (أو اختيار صورة) ثم السكنر.
  Future<void> _capture(DocItem item, bool front) async {
    final raw = await pickSingleImage(context);
    if (raw == null || !mounted) return;
    await _scan(item, front, raw);
  }

  Future<void> _scan(DocItem item, bool front, Uint8List raw) async {
    final r = await Navigator.push<ScanResult>(
      context,
      MaterialPageRoute(
        builder: (_) => ScanScreen(
          bytes: raw,
          target: _target(item),
          title: '${item.type.label} • ${front ? 'الوجه' : 'الظهر'}',
        ),
      ),
    );
    if (r == null) return;
    setState(() {
      if (front) {
        item.front = r.jpeg;
        item.rawFront = raw;
      } else {
        item.back = r.jpeg;
        item.rawBack = raw;
      }
    });
  }

  /// قائمة الصورة: تصوير جديد، تعديل، تدوير، حذف.
  Future<void> _slotMenu(DocItem item, bool front) async {
    final has = front ? item.front != null : item.back != null;
    if (!has) return _capture(item, front);
    final raw = front ? item.rawFront : item.rawBack;
    final p = NeonScope.of(context).palette;
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: p.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.photo_camera_rounded, color: p.primary),
              title: const Text('تصوير من جديد'),
              onTap: () => Navigator.pop(ctx, 'new'),
            ),
            if (raw != null)
              ListTile(
                leading: Icon(Icons.crop_rotate_rounded, color: p.primary),
                title: const Text('تعديل القص والفلتر'),
                onTap: () => Navigator.pop(ctx, 'edit'),
              ),
            ListTile(
              leading: Icon(Icons.rotate_right_rounded, color: p.primary),
              title: const Text('تدوير 180° (إذا مقلوبة)'),
              onTap: () => Navigator.pop(ctx, 'rotate'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent),
              title: const Text('حذف الصورة'),
              onTap: () => Navigator.pop(ctx, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'new':
        await _capture(item, front);
      case 'edit':
        await _scan(item, front, raw!);
      case 'rotate':
        final cur = front ? item.front! : item.back!;
        final rotated = await compute(_rotate180, cur);
        setState(() => front ? item.front = rotated : item.back = rotated);
      case 'delete':
        setState(() {
          if (front) {
            item.front = null;
            item.rawFront = null;
          } else {
            item.back = null;
            item.rawBack = null;
          }
        });
    }
  }

  void _moveItem(int i, int delta) {
    final j = i + delta;
    if (j < 0 || j >= _items.length) return;
    setState(() {
      final x = _items.removeAt(i);
      _items.insert(j, x);
      _page = 0;
    });
  }

  Future<void> _addDoc() async {
    final p = NeonScope.of(context).palette;
    final type = await showModalBottomSheet<DocType>(
      context: context,
      backgroundColor: p.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final t in DocType.all)
                ActionChip(
                  avatar: Icon(Icons.credit_card_rounded, color: p.primary, size: 18),
                  label: Text(t.label),
                  onPressed: () => Navigator.pop(ctx, t),
                ),
            ],
          ),
        ),
      ),
    );
    if (type == null) return;
    final item = await DocSizes.newItem(type);
    setState(() => _items.add(item));
  }

  Future<void> _editSize(DocItem item) async {
    final w = TextEditingController(text: item.wMm.toStringAsFixed(1));
    final h = TextEditingController(text: item.hMm.toStringAsFixed(1));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('مقاس ${item.type.label}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('بالملم. الماستر كارد 85.6 × 54', style: TextStyle(fontSize: 12)),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: w,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'العرض'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: h,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'الارتفاع'),
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حفظ')),
        ],
      ),
    );
    if (ok != true) return;
    final nw = double.tryParse(w.text.replaceAll(',', '.'));
    final nh = double.tryParse(h.text.replaceAll(',', '.'));
    if (nw == null || nh == null || nw < 20 || nh < 20 || nw > 190 || nh > 270) {
      if (mounted) showNeonSnack(context, 'المقاس غير صحيح', error: true);
      return;
    }
    final changedAspect = (nw / nh - item.aspect).abs() > 0.02;
    setState(() {
      item.wMm = nw;
      item.hMm = nh;
      if (changedAspect) {
        item.front = null;
        item.back = null;
      }
    });
    await DocSizes.save(item.type, nw, nh);
    if (changedAspect && mounted) {
      showNeonSnack(context, 'تغيرت نسبة المقاس، صوّر المستمسك مرة ثانية');
    }
  }

  Future<void> _saveTemplate() async {
    if (_items.isEmpty) return;
    final ctrl = TextEditingController(
        text: _items.map((e) => e.type.label.replaceFirst('البطاقة ', '')).join(' + '));
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حفظ كقالب'),
        content: TextField(controller: ctrl, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('حفظ')),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    setState(() => _templates.add(DocTemplate(name, [for (final i in _items) i.type.id])));
    await DocTemplate.saveAll(_templates);
    if (mounted) showNeonSnack(context, 'انحفظ القالب "$name"');
  }

  Future<void> _applyTemplate(DocTemplate t) async {
    final items = [for (final id in t.typeIds) await DocSizes.newItem(DocType.byId(id))];
    setState(() {
      _items
        ..clear()
        ..addAll(items);
      _page = 0;
    });
  }

  Future<void> _deleteTemplate(DocTemplate t) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('حذف القالب "${t.name}"؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('لا')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حذف')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _templates.remove(t));
    await DocTemplate.saveAll(_templates);
  }

  Widget _offsetRow(String label, double value, void Function(double) set, NeonPalette p) {
    void change(double d) {
      setState(() => set(((value + d) * 2).round() / 2));
      _savePrefs();
    }

    return Row(
      children: [
        Expanded(child: Text(label, style: const TextStyle(fontSize: 13))),
        IconButton(
          onPressed: value > -10 ? () => change(-0.5) : null,
          icon: const Icon(Icons.remove_circle_outline),
        ),
        SizedBox(
          width: 64,
          child: Text('${value > 0 ? '+' : ''}${value.toStringAsFixed(1)} ملم',
              textAlign: TextAlign.center,
              textDirection: TextDirection.ltr,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
        ),
        IconButton(
          onPressed: value < 10 ? () => change(0.5) : null,
          icon: Icon(Icons.add_circle_outline, color: p.primary),
        ),
      ],
    );
  }

  ({List<PageSource> sources, List<Sheet> sheets, bool hasBack}) _build() {
    final sources = <PageSource>[];
    final units = <DocUnit>[];
    var hasBack = false;
    for (final it in _items) {
      int? f, b;
      if (it.front != null) {
        f = sources.length;
        sources.add(SourceLoader.prepared('front', it.front!, it.wMm, it.hMm));
      }
      if (it.back != null) {
        b = sources.length;
        sources.add(SourceLoader.prepared('back', it.back!, it.wMm, it.hMm));
        hasBack = hasBack || f != null;
      }
      for (var c = 0; c < it.count; c++) {
        units.add(DocUnit(
            front: it.swapped ? b : f,
            back: it.swapped ? f : b,
            wMm: it.wMm,
            hMm: it.hMm));
      }
    }
    return (
      sources: sources,
      sheets: docsSheets(units, _mode,
          gapMm: _gapMm,
          cutGuides: _cutGuides,
          centerV: _centerV,
          backDxMm: _backDx,
          backDyMm: _backDy),
      hasBack: hasBack,
    );
  }

  Future<void> _print() async {
    final b = _build();
    if (b.sheets.isEmpty) return;
    setState(() => _busy = true);
    final duplex = _mode == CardPrintMode.duplex && b.hasBack ? _method : DuplexMode.off;
    final settings = JobSettings(
      paper: PaperSize.a4,
      copies: _copies,
      duplex: duplex,
      highQuality: true,
      reverseSecondPass: AppScope.of(context).settings.reverseSecondPass,
    );
    await runPrintJob(
      context,
      service: PrintService(b.sources, settings),
      target: AppScope.of(context).target,
      customSheets: b.sheets,
      jobName: 'Documents',
    );
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final p = NeonScope.of(context).palette;
    final built = _build();
    if (_page >= built.sheets.length) _page = 0;
    final wide = MediaQuery.sizeOf(context).width > 900;

    final controls = <Widget>[
      if (_templates.isNotEmpty || _items.isNotEmpty)
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (final t in _templates)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: GestureDetector(
                    onLongPress: () => _deleteTemplate(t),
                    child: ActionChip(
                      avatar: Icon(Icons.bookmark_rounded, size: 18, color: p.secondary),
                      label: Text(t.name),
                      onPressed: () => _applyTemplate(t),
                    ),
                  ),
                ),
              ActionChip(
                avatar: Icon(Icons.bookmark_add_outlined, size: 18, color: p.primary),
                label: const Text('حفظ كقالب'),
                onPressed: _saveTemplate,
              ),
            ],
          ),
        ),
      const SizedBox(height: 10),
      for (var i = 0; i < _items.length; i++) ...[
        _DocCard(
          item: _items[i],
          onFront: () => _slotMenu(_items[i], true),
          onBack: () => _slotMenu(_items[i], false),
          onEdit: () => _editSize(_items[i]),
          onDelete: () => setState(() => _items.removeAt(i)),
          onUp: i > 0 ? () => _moveItem(i, -1) : null,
          onDown: i < _items.length - 1 ? () => _moveItem(i, 1) : null,
          onSwap: () => setState(() => _items[i].swapped = !_items[i].swapped),
          onCount: (n) => setState(() => _items[i].count = n),
        ),
        const SizedBox(height: 12),
      ],
      NeonButton(
        label: 'إضافة مستمسك',
        icon: Icons.add_card_rounded,
        outlined: true,
        onPressed: _addDoc,
      ),
      const SizedBox(height: 14),
      NeonCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionLabel('طريقة الطباعة', icon: Icons.flip_rounded),
            NeonSegmented<CardPrintMode>(
              values: CardPrintMode.values,
              selected: _mode,
              labelOf: (v) =>
                  v == CardPrintMode.duplex ? 'الظهر خلف الوجه' : 'الوجه والظهر بنفس الصفحة',
              onChanged: (v) {
                setState(() {
                  _mode = v;
                  _page = 0;
                });
                _savePrefs();
              },
            ),
            if (_mode == CardPrintMode.duplex) ...[
              const SizedBox(height: 12),
              Text('كل ظهر ينطبع خلف وجهه بالضبط، وبعد القص تطلع مثل البطاقة الأصلية.',
                  style: TextStyle(color: p.muted, fontSize: 12, height: 1.5)),
              const SizedBox(height: 10),
              NeonSegmented<DuplexMode>(
                values: const [DuplexMode.manual, DuplexMode.printer],
                selected: _method,
                labelOf: (v) => v == DuplexMode.manual
                    ? 'يدوي (أقلب الورقة بنفسي)'
                    : 'تلقائي (الطابعة تقلب)',
                onChanged: (v) {
                  setState(() => _method = v);
                  _savePrefs();
                },
              ),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                const Expanded(
                    child: Text('عدد النسخ', style: TextStyle(fontWeight: FontWeight.w700))),
                IconButton(
                    onPressed: _copies > 1 ? () => setState(() => _copies--) : null,
                    icon: const Icon(Icons.remove_circle_outline)),
                Text('$_copies',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                IconButton(
                    onPressed: () => setState(() => _copies++),
                    icon: Icon(Icons.add_circle_outline, color: p.primary)),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      NeonCard(
        color: p.secondary,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionLabel('ترتيب الورقة', icon: Icons.dashboard_customize_rounded),
            NeonSegmented<bool>(
              values: const [false, true],
              selected: _centerV,
              labelOf: (v) => v ? 'وسط الصفحة' : 'أعلى الصفحة',
              onChanged: (v) {
                setState(() => _centerV = v);
                _savePrefs();
              },
            ),
            Row(children: [
              const Expanded(
                  child: Text('خط القص', style: TextStyle(fontWeight: FontWeight.w700))),
              Switch(
                  value: _cutGuides,
                  onChanged: (v) {
                    setState(() => _cutGuides = v);
                    _savePrefs();
                  }),
            ]),
            Row(children: [
              SizedBox(
                  width: 120,
                  child: Text('المسافة ${_gapMm.toStringAsFixed(0)} ملم',
                      style: const TextStyle(fontSize: 13))),
              Expanded(
                child: Slider(
                  value: _gapMm,
                  min: 3,
                  max: 15,
                  divisions: 12,
                  onChanged: (v) => setState(() => _gapMm = v),
                  onChangeEnd: (_) => _savePrefs(),
                ),
              ),
            ]),
            if (_mode == CardPrintMode.duplex) ...[
              const SizedBox(height: 6),
              const SectionLabel('معايرة الظهر', icon: Icons.tune_rounded),
              Text(
                  'إذا طلع الظهر مزحوم عن الوجه: اطبع، وگابل الورقة على الضوء، وقيس الفرق بالملم وعدله هنا. ينحفظ لطابعتك.',
                  style: TextStyle(color: p.muted, fontSize: 12, height: 1.5)),
              _offsetRow('يمين / يسار', _backDx, (v) => _backDx = v, p),
              _offsetRow('فوگ / جوة', _backDy, (v) => _backDy = v, p),
            ],
          ],
        ),
      ),
    ];

    final preview = built.sheets.isEmpty
        ? Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text('صوّر المستمسكات حتى تشوف المعاينة',
                  textAlign: TextAlign.center, style: TextStyle(color: p.muted)),
            ),
          )
        : Column(
            children: [
              Expanded(
                child: PageView.builder(
                  controller: _pageCtrl,
                  itemCount: built.sheets.length,
                  onPageChanged: (i) => setState(() => _page = i),
                  itemBuilder: (_, i) => Padding(
                    padding: const EdgeInsets.all(12),
                    child: Center(
                      child: SheetPreview(sheet: built.sheets[i], sources: built.sources),
                    ),
                  ),
                ),
              ),
              Text(
                _mode == CardPrintMode.duplex && built.hasBack
                    ? 'ورقة ${_page ~/ 2 + 1} • ${_page.isEven ? 'الوجه' : 'الظهر'}'
                    : 'ورقة ${_page + 1} من ${built.sheets.length}',
                style: TextStyle(color: p.muted, fontWeight: FontWeight.w700),
              ),
            ],
          );

    return Column(
      children: [
        Expanded(
          child: wide
              ? Row(children: [
                  Expanded(child: preview),
                  Expanded(
                      child: ListView(padding: const EdgeInsets.all(16), children: controls)),
                ])
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  children: [
                    ...controls,
                    const SizedBox(height: 16),
                    SizedBox(height: 420, child: preview),
                  ],
                ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: NeonButton(
            label: built.sheets.isEmpty ? 'صوّر مستمسك أولاً' : 'طباعة المستمسكات',
            icon: Icons.print_rounded,
            busy: _busy,
            onPressed: built.sheets.isEmpty ? null : _print,
          ),
        ),
      ],
    );
  }
}

class _DocCard extends StatelessWidget {
  const _DocCard({
    required this.item,
    required this.onFront,
    required this.onBack,
    required this.onEdit,
    required this.onDelete,
    required this.onUp,
    required this.onDown,
    required this.onSwap,
    required this.onCount,
  });

  final DocItem item;
  final VoidCallback onFront;
  final VoidCallback onBack;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback? onUp;
  final VoidCallback? onDown;
  final VoidCallback onSwap;
  final ValueChanged<int> onCount;

  @override
  Widget build(BuildContext context) {
    final p = NeonScope.of(context).palette;
    return NeonCard(
      selected: !item.isEmpty,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      child: Column(
        children: [
          Row(
            children: [
              Icon(Icons.credit_card_rounded, color: p.secondary, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.type.label, style: const TextStyle(fontWeight: FontWeight.w800)),
                    Text(
                        '${item.wMm.toStringAsFixed(1)} × ${item.hMm.toStringAsFixed(1)} ملم',
                        style: TextStyle(color: p.muted, fontSize: 11)),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'تعديل المقاس',
                onPressed: onEdit,
                icon: Icon(Icons.straighten_rounded, color: p.primary, size: 20),
              ),
              IconButton(
                tooltip: 'حذف',
                onPressed: onDelete,
                icon: Icon(Icons.delete_outline_rounded, color: p.muted, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Builder(builder: (context) {
            final frontSlot = Expanded(
                child: _Slot(label: 'الوجه', bytes: item.front, aspect: item.aspect, onTap: onFront));
            final backSlot = Expanded(
                child: _Slot(label: 'الظهر', bytes: item.back, aspect: item.aspect, onTap: onBack));
            // نعرضها بنفس ترتيب الورقة (من اليسار لليمين).
            return Directionality(
              textDirection: TextDirection.ltr,
              child: Row(
                children: item.swapped
                    ? [backSlot, const SizedBox(width: 10), frontSlot]
                    : [frontSlot, const SizedBox(width: 10), backSlot],
              ),
            );
          }),
          const SizedBox(height: 6),
          Row(
            children: [
              _MiniBtn(icon: Icons.arrow_upward_rounded, tip: 'لفوگ', onTap: onUp),
              _MiniBtn(icon: Icons.arrow_downward_rounded, tip: 'لجوة', onTap: onDown),
              _MiniBtn(
                  icon: Icons.swap_horiz_rounded,
                  tip: 'تبديل مكان الوجه والظهر',
                  onTap: onSwap,
                  active: item.swapped),
              const Spacer(),
              Text('نسخ', style: TextStyle(color: p.muted, fontSize: 12)),
              _MiniBtn(
                  icon: Icons.remove_rounded,
                  tip: 'أقل',
                  onTap: item.count > 1 ? () => onCount(item.count - 1) : null),
              Text('${item.count}', style: const TextStyle(fontWeight: FontWeight.w900)),
              _MiniBtn(
                  icon: Icons.add_rounded,
                  tip: 'أكثر',
                  onTap: item.count < 12 ? () => onCount(item.count + 1) : null),
            ],
          ),
        ],
      ),
    );
  }
}

class _Slot extends StatelessWidget {
  const _Slot({
    required this.label,
    required this.bytes,
    required this.aspect,
    required this.onTap,
  });

  final String label;
  final Uint8List? bytes;
  final double aspect;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = NeonScope.of(context).palette;
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          AspectRatio(
            aspectRatio: aspect,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                color: p.primary.withValues(alpha: 0.08),
                border: Border.all(
                    color: bytes == null ? p.primary.withValues(alpha: 0.3) : p.primary),
              ),
              clipBehavior: Clip.antiAlias,
              child: bytes == null
                  ? Icon(Icons.document_scanner_rounded, color: p.primary, size: 28)
                  : Image.memory(bytes!, fit: BoxFit.cover),
            ),
          ),
          const SizedBox(height: 4),
          Text(bytes == null ? label : '$label ✓',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: p.text)),
        ],
      ),
    );
  }
}

// ───────────────────────── الكتب الرسمية ─────────────────────────

class _OfficialTab extends StatefulWidget {
  const _OfficialTab();

  @override
  State<_OfficialTab> createState() => _OfficialTabState();
}

class _OfficialTabState extends State<_OfficialTab> {
  final List<PageSource> _pages = [];
  MarginMode _margin = MarginMode.narrow;
  DuplexMode _duplex = DuplexMode.off;
  int _copies = 1;
  bool _busy = false;
  int _page = 0;

  Future<void> _addPage() async {
    final r = await captureAndScan(context,
        target: const ScanTarget.document(), title: 'صفحة ${_pages.length + 1}');
    if (r == null) return;
    setState(() {
      _pages.add(SourceLoader.prepared(
          'page', r.jpeg, r.w * 25.4 / 200, r.h * 25.4 / 200));
      _page = _pages.length - 1;
    });
  }

  JobSettings get _settings => JobSettings(
        paper: PaperSize.a4,
        fit: FitMode.contain,
        margin: _margin,
        orientation: OrientationMode.auto,
        duplex: _duplex,
        copies: _copies,
        highQuality: true,
        reverseSecondPass: AppScope.of(context).settings.reverseSecondPass,
      );

  List<Sheet> _sheets() => _pages.isEmpty
      ? const []
      : layoutSheets([for (final s in _pages) s.info],
          List.generate(_pages.length, (i) => i), _settings);

  Future<void> _print() async {
    setState(() => _busy = true);
    await runPrintJob(
      context,
      service: PrintService(List.of(_pages), _settings),
      target: AppScope.of(context).target,
      jobName: 'Official documents',
    );
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _sharePdf() async {
    setState(() => _busy = true);
    try {
      final s = _settings..copies = 1;
      final service = PrintService(List.of(_pages), s);
      final pdf = await service.buildPdf(service.sheets());
      final stamp = DateTime.now();
      await Printing.sharePdf(
        bytes: pdf,
        filename:
            'كتاب_${stamp.year}-${stamp.month}-${stamp.day}_${stamp.hour}${stamp.minute}.pdf',
      );
    } catch (e) {
      if (mounted) showNeonSnack(context, 'تعذر إنشاء PDF', error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final p = NeonScope.of(context).palette;
    final sheets = _sheets();
    if (_page >= sheets.length) _page = sheets.isEmpty ? 0 : sheets.length - 1;
    final wide = MediaQuery.sizeOf(context).width > 900;

    final controls = <Widget>[
      NeonButton(
        label: _pages.isEmpty ? 'سكنر الصفحة الأولى' : 'إضافة صفحة',
        icon: Icons.document_scanner_rounded,
        onPressed: _busy ? null : _addPage,
      ),
      const SizedBox(height: 12),
      if (_pages.isNotEmpty)
        SizedBox(
          height: 120,
          child: ReorderableListView.builder(
            scrollDirection: Axis.horizontal,
            itemCount: _pages.length,
            onReorderItem: (a, b) => setState(() {
              final x = _pages.removeAt(a);
              _pages.insert(b.clamp(0, _pages.length), x);
            }),
            itemBuilder: (_, i) => Container(
              key: ObjectKey(_pages[i]),
              width: 84,
              margin: const EdgeInsetsDirectional.only(end: 8),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                            color: i == _page ? p.primary : p.primary.withValues(alpha: 0.3),
                            width: i == _page ? 2 : 1),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Image.memory(_pages[i].thumb!, fit: BoxFit.contain),
                    ),
                  ),
                  PositionedDirectional(
                    top: 2,
                    end: 2,
                    child: GestureDetector(
                      onTap: () => setState(() => _pages.removeAt(i)),
                      child: Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(color: p.secondary, shape: BoxShape.circle),
                        child: const Icon(Icons.close_rounded, size: 14, color: Colors.white),
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: 4,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                        decoration: BoxDecoration(
                            color: p.background.withValues(alpha: 0.8),
                            borderRadius: BorderRadius.circular(8)),
                        child: Text('${i + 1}',
                            style: TextStyle(color: p.primary, fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      if (_pages.isEmpty)
        NeonCard(
          child: Text(
            'صوّر الكتاب الرسمي صفحة صفحة. التطبيق يحدد الحواف ويعدل الميلان ويشيل الظل.\n'
            'فلتر "أسود + ختم ملون" يخلي الكتابة سوداء واضحة، والختم والتوقيع بلونهم.',
            style: TextStyle(color: p.muted, height: 1.7, fontSize: 13),
          ),
        ),
      const SizedBox(height: 14),
      NeonCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionLabel('الهوامش', icon: Icons.border_outer_rounded),
            NeonSegmented<MarginMode>(
              values: MarginMode.values,
              selected: _margin,
              labelOf: (v) => v.label,
              onChanged: (v) => setState(() => _margin = v),
            ),
            const SizedBox(height: 14),
            const SectionLabel('الوجه والظهر', icon: Icons.flip_rounded),
            NeonSegmented<DuplexMode>(
              values: DuplexMode.values,
              selected: _duplex,
              labelOf: (v) => v.label,
              onChanged: (v) => setState(() => _duplex = v),
            ),
            Row(
              children: [
                const Expanded(
                    child: Text('عدد النسخ', style: TextStyle(fontWeight: FontWeight.w700))),
                IconButton(
                    onPressed: _copies > 1 ? () => setState(() => _copies--) : null,
                    icon: const Icon(Icons.remove_circle_outline)),
                Text('$_copies',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                IconButton(
                    onPressed: () => setState(() => _copies++),
                    icon: Icon(Icons.add_circle_outline, color: p.primary)),
              ],
            ),
          ],
        ),
      ),
    ];

    final preview = sheets.isEmpty
        ? Center(child: Text('لا توجد صفحات بعد', style: TextStyle(color: p.muted)))
        : Padding(
            padding: const EdgeInsets.all(12),
            child: Center(
              child: SheetPreview(
                sheet: sheets[_page],
                sources: _pages,
                label: 'صفحة ${_page + 1} من ${sheets.length}',
              ),
            ),
          );

    return Column(
      children: [
        Expanded(
          child: wide
              ? Row(children: [
                  Expanded(child: preview),
                  Expanded(
                      child: ListView(padding: const EdgeInsets.all(16), children: controls)),
                ])
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  children: [
                    ...controls,
                    const SizedBox(height: 16),
                    SizedBox(height: 420, child: preview),
                  ],
                ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Row(
            children: [
              Expanded(
                child: NeonButton(
                  label: 'PDF',
                  icon: Icons.share_rounded,
                  outlined: true,
                  onPressed: _pages.isEmpty || _busy ? null : _sharePdf,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: NeonButton(
                  label: _pages.isEmpty ? 'سكنر صفحة أولاً' : 'طباعة ${_pages.length} صفحة',
                  icon: Icons.print_rounded,
                  busy: _busy,
                  onPressed: _pages.isEmpty ? null : _print,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}


class _MiniBtn extends StatelessWidget {
  const _MiniBtn({required this.icon, required this.tip, this.onTap, this.active = false});
  final IconData icon;
  final String tip;
  final VoidCallback? onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final p = NeonScope.of(context).palette;
    return IconButton(
      tooltip: tip,
      visualDensity: VisualDensity.compact,
      onPressed: onTap,
      style: IconButton.styleFrom(
        backgroundColor: active ? p.primary.withValues(alpha: 0.18) : null,
      ),
      icon: Icon(icon, size: 20, color: onTap == null ? p.muted.withValues(alpha: 0.4) : p.primary),
    );
  }
}

Uint8List _rotate180(Uint8List jpeg) {
  final im = img.decodeJpg(jpeg);
  if (im == null) return jpeg;
  return img.encodeJpg(img.copyRotate(im, angle: 180), quality: 92);
}
