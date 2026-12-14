import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../models/job_settings.dart';
import '../services/layout_engine.dart';
import '../services/print_service.dart';
import '../services/sources.dart';
import '../theme/neon_theme.dart';
import '../widgets/neon.dart';
import '../widgets/sheet_preview.dart';
import 'crop_screen.dart';
import 'photo_studio_screen.dart';
import '../models/studio.dart';
import 'pickers.dart';
import 'print_flow.dart';

class PhotoSize {
  const PhotoSize(this.label, this.wMm, this.hMm);
  final String label;
  final double wMm;
  final double hMm;

  static const all = [
    PhotoSize('3×4 سم', 30, 40),
    PhotoSize('3.5×4.5 سم', 35, 45),
    PhotoSize('4×6 سم', 40, 60),
    PhotoSize('5×5 سم', 50, 50),
    PhotoSize('2×2 إنش', 50.8, 50.8),
  ];
}

class PassportScreen extends StatefulWidget {
  const PassportScreen({super.key});

  @override
  State<PassportScreen> createState() => _PassportScreenState();
}

class _PassportScreenState extends State<PassportScreen> {
  static final _papers = [
    PaperSize.a4,
    PaperSize.byId('photo10x15'),
    PaperSize.byId('photo4x6'),
    PaperSize.byId('a5'),
  ];

  Uint8List? _photo; // الصورة النهائية بعد الاستوديو
  Uint8List? _crop; // الصورة المقصوصة الأصلية (للتعديل مرة ثانية)
  StudioSettings? _studio;
  PhotoSize _size = PhotoSize.all.first;
  PaperSize _paper = PaperSize.a4;
  int? _count;
  bool _busy = false;

  Future<void> _pick() async {
    final raw = await pickSingleImage(context);
    if (raw == null || !mounted) return;
    final jpeg = await Navigator.push<Uint8List>(
      context,
      MaterialPageRoute(
        builder: (_) => CropScreen(
          bytes: raw,
          aspect: _size.wMm / _size.hMm,
          outW: _outW,
          title: 'ضبط الصورة',
          hint: 'خلي الوجه بالنص، والرأس قريب من أعلى الإطار',
        ),
      ),
    );
    if (jpeg == null || !mounted) return;
    setState(() {
      _crop = jpeg;
      _photo = jpeg;
      _studio = null;
    });
    await _openStudio();
  }

  int get _outW => (_size.wMm / 25.4 * 400).round();

  /// استوديو: حذف الخلفية، فلاتر، بدلة، إطار.
  Future<void> _openStudio() async {
    final crop = _crop;
    if (crop == null) return;
    final r = await Navigator.push<StudioResult>(
      context,
      MaterialPageRoute(
        builder: (_) => PhotoStudioScreen(
          jpeg: crop,
          aspect: _size.wMm / _size.hMm,
          outW: _outW,
          initial: _studio,
        ),
      ),
    );
    if (r != null && mounted) {
      setState(() {
        _photo = r.jpeg;
        _studio = r.settings;
      });
    }
  }

  int get _capacity => passportCapacity(_size.wMm, _size.hMm, _paper);

  ({List<PageSource> sources, Sheet sheet})? _build() {
    final ph = _photo;
    if (ph == null) return null;
    final sheet = passportSheet(
      source: 0,
      photoWmm: _size.wMm,
      photoHmm: _size.hMm,
      paper: _paper,
      maxCount: _count,
    );
    if (sheet == null) return null;
    return (
      sources: [SourceLoader.prepared('photo', ph, _size.wMm, _size.hMm)],
      sheet: sheet,
    );
  }

  Future<void> _print() async {
    final built = _build();
    if (built == null) return;
    setState(() => _busy = true);
    await runPrintJob(
      context,
      service: PrintService(
          built.sources, JobSettings(paper: _paper, highQuality: true)),
      target: AppScope.of(context).target,
      customSheets: [built.sheet],
      jobName: 'Photos',
    );
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final p = NeonScope.of(context).palette;
    final cap = _capacity;
    final count = (_count ?? cap).clamp(1, cap < 1 ? 1 : cap);
    final built = _build();
    final wide = MediaQuery.sizeOf(context).width > 900;

    final controls = <Widget>[
      NeonCard(
        selected: _photo != null,
        onTap: _pick,
        child: Row(
          children: [
            Container(
              width: 70,
              height: 90,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                color: p.primary.withValues(alpha: 0.08),
              ),
              clipBehavior: Clip.antiAlias,
              child: _photo == null
                  ? Icon(Icons.add_a_photo_rounded, color: p.primary, size: 30)
                  : Image.memory(_photo!, fit: BoxFit.cover),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(_photo == null ? 'اختار أو صوّر الصورة' : 'تغيير الصورة',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            ),
            if (_crop != null)
              TextButton.icon(
                onPressed: _openStudio,
                icon: const Icon(Icons.auto_fix_high_rounded),
                label: const Text('تعديل'),
              ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      NeonCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionLabel('حجم الصورة', icon: Icons.crop_portrait_rounded),
            NeonSegmented<PhotoSize>(
              values: PhotoSize.all,
              selected: _size,
              labelOf: (v) => v.label,
              onChanged: (v) => setState(() {
                if (v != _size) {
                  _photo = null;
                  _crop = null;
                  _studio = null;
                }
                _size = v;
                _count = null;
              }),
            ),
            const SizedBox(height: 16),
            const SectionLabel('الورق', icon: Icons.description_outlined),
            NeonSegmented<PaperSize>(
              values: _papers,
              selected: _paper,
              labelOf: (v) => v.label,
              onChanged: (v) => setState(() {
                _paper = v;
                _count = null;
              }),
            ),
            const SizedBox(height: 16),
            SectionLabel('عدد الصور: $count من $cap', icon: Icons.grid_on_rounded),
            if (cap > 1)
              Slider(
                min: 1,
                max: cap.toDouble(),
                divisions: cap - 1,
                value: count.toDouble(),
                label: '$count',
                onChanged: (v) => setState(() => _count = v.round()),
              ),
          ],
        ),
      ),
    ];

    final preview = built == null
        ? Center(child: Text('اختار صورة حتى تشوف المعاينة', style: TextStyle(color: p.muted)))
        : Padding(
            padding: const EdgeInsets.all(12),
            child: Center(child: SheetPreview(sheet: built.sheet, sources: built.sources)),
          );

    return Scaffold(
      appBar: AppBar(title: const Text('صور شخصية')),
      body: NeonBackground(
        child: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: wide
                    ? Row(children: [
                        Expanded(child: preview),
                        Expanded(
                            child: ListView(
                                padding: const EdgeInsets.all(16), children: controls)),
                      ])
                    : ListView(
                        padding: const EdgeInsets.all(16),
                        children: [
                          ...controls,
                          const SizedBox(height: 16),
                          SizedBox(height: 400, child: preview),
                        ],
                      ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: NeonButton(
                  label: 'طباعة $count صورة',
                  icon: Icons.print_rounded,
                  busy: _busy,
                  onPressed: built == null ? null : _print,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
