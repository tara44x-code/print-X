import 'package:flutter/material.dart';

import '../app_state.dart';
import '../models/job_settings.dart';
import '../services/layout_engine.dart';
import '../services/print_service.dart';
import '../theme/neon_theme.dart';
import '../widgets/neon.dart';
import '../widgets/sheet_preview.dart';
import 'pickers.dart';
import 'print_flow.dart';
import 'printers_screen.dart';

class PrintSetupScreen extends StatefulWidget {
  const PrintSetupScreen({super.key});

  @override
  State<PrintSetupScreen> createState() => _PrintSetupScreenState();
}

class _PrintSetupScreenState extends State<PrintSetupScreen> {
  final _rangeCtrl = TextEditingController();
  final _pageCtrl = PageController(viewportFraction: 0.82);
  final _widePageCtrl = PageController();
  int _currentSheet = 0;
  bool _printing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _rangeCtrl.text = AppScope.of(context).settings.pageRange;
    });
  }

  @override
  void dispose() {
    _rangeCtrl.dispose();
    _pageCtrl.dispose();
    _widePageCtrl.dispose();
    super.dispose();
  }

  Future<void> _addMore() async {
    final state = AppScope.of(context);
    final files = await pickDocuments();
    if (files.isEmpty) return;
    final err = await state.addFiles(files);
    if (err != null && mounted) showNeonSnack(context, err, error: true);
  }

  Future<void> _print() async {
    final state = AppScope.of(context);
    setState(() => _printing = true);
    final service = PrintService(List.of(state.sources), state.settings.copy());
    final name = state.sources.isEmpty ? 'Print-X' : state.sources.first.fileName;
    await runPrintJob(context, service: service, target: state.target, jobName: name);
    if (mounted) setState(() => _printing = false);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final t = NeonScope.of(context);
    final p = t.palette;
    final s = state.settings;

    List<Sheet> sheets = const [];
    String? rangeError;
    if (state.sources.isNotEmpty) {
      try {
        final selected = parsePageRange(s.pageRange, state.sources.length);
        sheets = layoutSheets([for (final x in state.sources) x.info], selected, s);
      } on FormatException catch (e) {
        rangeError = e.message;
      }
    }
    if (_currentSheet >= sheets.length) _currentSheet = 0;

    final wide = MediaQuery.sizeOf(context).width > 900;

    final preview = _Preview(
      sheets: sheets,
      controller: wide ? _widePageCtrl : _pageCtrl,
      current: _currentSheet,
      onPage: (i) => setState(() => _currentSheet = i),
      gray: s.grayscale,
    );

    final settingsList = <Widget>[
      _PagesStrip(onAdd: _addMore),
      const SizedBox(height: 14),
      NeonCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionLabel('حجم الورق', icon: Icons.description_outlined),
            NeonSegmented<PaperSize>(
              values: PaperSize.all,
              selected: s.paper,
              labelOf: (v) => v.label,
              onChanged: (v) => state.update((x) => x.paper = v),
            ),
            const SizedBox(height: 16),
            const SectionLabel('طريقة الاحتواء', icon: Icons.fit_screen_rounded),
            NeonSegmented<FitMode>(
              values: FitMode.values,
              selected: s.fit,
              labelOf: (v) => v.label,
              onChanged: (v) => state.update((x) => x.fit = v),
            ),
            const SizedBox(height: 16),
            const SectionLabel('الاتجاه', icon: Icons.screen_rotation_alt_rounded),
            NeonSegmented<OrientationMode>(
              values: OrientationMode.values,
              selected: s.orientation,
              labelOf: (v) => v.label,
              onChanged: (v) => state.update((x) => x.orientation = v),
            ),
            const SizedBox(height: 16),
            const SectionLabel('الهوامش', icon: Icons.border_outer_rounded),
            NeonSegmented<MarginMode>(
              values: MarginMode.values,
              selected: s.margin,
              labelOf: (v) => v.label,
              onChanged: (v) => state.update((x) => x.margin = v),
            ),
            const SizedBox(height: 16),
            const SectionLabel('عدد الصفحات بكل ورقة', icon: Icons.grid_view_rounded),
            NeonSegmented<int>(
              values: JobSettings.perSheetOptions,
              selected: s.perSheet,
              labelOf: (v) => '$v',
              onChanged: (v) => state.update((x) => x.perSheet = v),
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
            const SectionLabel('الوجه والظهر', icon: Icons.flip_rounded),
            NeonSegmented<DuplexMode>(
              values: DuplexMode.values,
              selected: s.duplex,
              labelOf: (v) => v.label,
              onChanged: (v) => state.update((x) => x.duplex = v),
            ),
            if (s.duplex == DuplexMode.printer)
              _SwitchRow(
                title: 'القلب من الحافة القصيرة',
                subtitle: 'للأوراق الأفقية أو التقويمات',
                value: s.shortEdge,
                onChanged: (v) => state.update((x) => x.shortEdge = v),
              ),
            if (s.duplex == DuplexMode.manual) ...[
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  'يطبع الأوراق الفردية أولاً، بعدها يطلب منك تقلب الورق ويطبع الظهر. مناسب لأي طابعة.',
                  style: TextStyle(color: p.muted, fontSize: 13, height: 1.5),
                ),
              ),
              _SwitchRow(
                title: 'عكس ترتيب الوجه الثاني',
                subtitle: 'مفعّل لأغلب الطابعات',
                value: s.reverseSecondPass,
                onChanged: (v) => state.update((x) => x.reverseSecondPass = v),
              ),
              _SwitchRow(
                title: 'تدوير الظهر 180°',
                subtitle: 'إذا طلع الظهر مقلوب',
                value: s.shortEdge,
                onChanged: (v) => state.update((x) => x.shortEdge = v),
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 14),
      NeonCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionLabel('الألوان', icon: Icons.invert_colors_rounded),
            NeonSegmented<bool>(
              values: const [false, true],
              selected: s.grayscale,
              labelOf: (v) => v ? 'أبيض وأسود (توفير حبر)' : 'ملون',
              onChanged: (v) => state.update((x) => x.grayscale = v),
            ),
            const SizedBox(height: 16),
            const SectionLabel('الصفحات', icon: Icons.format_list_numbered_rounded),
            TextField(
              controller: _rangeCtrl,
              keyboardType: TextInputType.text,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(
                hintText: 'كل الصفحات — أو مثلاً: 1-3, 5',
                errorText: rangeError,
                prefixIcon: const Icon(Icons.filter_list_rounded),
              ),
              onChanged: (v) => state.update((x) => x.pageRange = v),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                const Expanded(child: SectionLabel('عدد النسخ', icon: Icons.copy_all_rounded)),
                _RoundIcon(
                  icon: Icons.remove_rounded,
                  onTap: s.copies > 1 ? () => state.update((x) => x.copies--) : null,
                ),
                SizedBox(
                  width: 48,
                  child: Text('${s.copies}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                ),
                _RoundIcon(
                  icon: Icons.add_rounded,
                  onTap: s.copies < 99 ? () => state.update((x) => x.copies++) : null,
                ),
              ],
            ),
            _SwitchRow(
              title: 'جودة عالية',
              subtitle: 'أوضح للصور والنصوص الصغيرة، بس أبطأ',
              value: s.highQuality,
              onChanged: (v) => state.update((x) => x.highQuality = v),
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      NeonCard(
        onTap: () => Navigator.push(
            context, MaterialPageRoute(builder: (_) => const PrintersScreen())),
        child: Row(
          children: [
            Icon(Icons.print_rounded, color: p.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('الطابعة', style: TextStyle(color: p.muted, fontSize: 12)),
                  Text(state.target.label,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                ],
              ),
            ),
            Text('تغيير', style: TextStyle(color: p.primary, fontWeight: FontWeight.w700)),
          ],
        ),
      ),
      const SizedBox(height: 100),
    ];

    final printButton = Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: NeonButton(
        label: sheets.isEmpty
            ? 'اختار ملفات أولاً'
            : 'طباعة • ${sheets.length * s.copies} صفحة',
        icon: Icons.print_rounded,
        busy: _printing,
        onPressed: sheets.isEmpty || rangeError != null ? null : _print,
      ),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('إعداد الطباعة')),
      extendBodyBehindAppBar: false,
      body: NeonBackground(
        child: SafeArea(
          child: Stack(
            children: [
              if (wide)
                Row(
                  children: [
                    Expanded(
                        flex: 5,
                        child: Padding(
                            padding: const EdgeInsets.only(bottom: 90), child: preview)),
                    Expanded(
                      flex: 4,
                      child: ListView(
                          padding: const EdgeInsets.all(16), children: settingsList),
                    ),
                  ],
                )
              else
                ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    SizedBox(height: 340, child: preview),
                    const SizedBox(height: 12),
                    ...settingsList,
                  ],
                ),
              Positioned(left: 0, right: 0, bottom: 0, child: printButton),
            ],
          ),
        ),
      ),
    );
  }
}

class _Preview extends StatelessWidget {
  const _Preview({
    required this.sheets,
    required this.controller,
    required this.current,
    required this.onPage,
    required this.gray,
  });

  final List<Sheet> sheets;
  final PageController controller;
  final int current;
  final ValueChanged<int> onPage;
  final bool gray;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final p = NeonScope.of(context).palette;
    if (sheets.isEmpty) {
      return Center(
        child: Text('لا توجد صفحات للمعاينة', style: TextStyle(color: p.muted)),
      );
    }
    return Column(
      children: [
        Expanded(
          child: PageView.builder(
            controller: controller,
            itemCount: sheets.length,
            onPageChanged: onPage,
            itemBuilder: (_, i) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 16),
              child: Center(
                child: SheetPreview(
                  sheet: sheets[i],
                  sources: state.sources,
                  gray: gray,
                ),
              ),
            ),
          ),
        ),
        Text('ورقة ${current + 1} من ${sheets.length}',
            style: TextStyle(color: p.muted, fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
      ],
    );
  }
}

class _PagesStrip extends StatelessWidget {
  const _PagesStrip({required this.onAdd});
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final p = NeonScope.of(context).palette;
    return SizedBox(
      height: 118,
      child: Row(
        children: [
          GestureDetector(
            onTap: onAdd,
            child: Container(
              width: 74,
              margin: const EdgeInsetsDirectional.only(end: 8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: p.primary.withValues(alpha: 0.6), width: 1.4),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.add_rounded, color: p.primary, size: 30),
                  Text('إضافة', style: TextStyle(color: p.primary, fontSize: 12)),
                ],
              ),
            ),
          ),
          Expanded(
            child: ReorderableListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: state.sources.length,
              onReorderItem: state.move,
              buildDefaultDragHandles: true,
              itemBuilder: (_, i) {
                final src = state.sources[i];
                return Container(
                  key: ObjectKey(src),
                  width: 80,
                  margin: const EdgeInsetsDirectional.only(end: 8),
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: p.primary.withValues(alpha: 0.35)),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: src.thumb == null
                              ? const SizedBox()
                              : Image.memory(src.thumb!, fit: BoxFit.contain),
                        ),
                      ),
                      Positioned(
                        bottom: 0,
                        left: 0,
                        right: 0,
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          decoration: BoxDecoration(
                            color: p.background.withValues(alpha: 0.8),
                            borderRadius:
                                const BorderRadius.vertical(bottom: Radius.circular(12)),
                          ),
                          child: Text('${i + 1}',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  color: p.primary, fontWeight: FontWeight.w800, fontSize: 12)),
                        ),
                      ),
                      PositionedDirectional(
                        top: 2,
                        end: 2,
                        child: GestureDetector(
                          onTap: () => state.removeAt(i),
                          child: Container(
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                              color: p.secondary,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.close_rounded, size: 14, color: Colors.white),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = NeonScope.of(context).palette;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                if (subtitle != null)
                  Text(subtitle!, style: TextStyle(color: p.muted, fontSize: 12)),
              ],
            ),
          ),
          Switch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

class _RoundIcon extends StatelessWidget {
  const _RoundIcon({required this.icon, this.onTap});
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = NeonScope.of(context).palette;
    return InkWell(
      onTap: onTap,
      customBorder: const CircleBorder(),
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
              color: onTap == null ? p.muted.withValues(alpha: 0.3) : p.primary),
        ),
        child: Icon(icon, color: onTap == null ? p.muted : p.primary, size: 20),
      ),
    );
  }
}
