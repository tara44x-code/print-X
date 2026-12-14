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
import 'pickers.dart';
import 'print_flow.dart';

/// أنواع البطاقات وأحجامها الحقيقية بالملم.
class CardType {
  const CardType(this.label, this.wMm, this.hMm);
  final String label;
  final double wMm;
  final double hMm;

  static const all = [
    CardType('بطاقة وطنية / إجازة سوق / بطاقة بنك', 85.6, 54),
    CardType('صفحة معلومات الجواز', 125, 88),
  ];
}

class IdCardScreen extends StatefulWidget {
  const IdCardScreen({super.key});

  @override
  State<IdCardScreen> createState() => _IdCardScreenState();
}

class _IdCardScreenState extends State<IdCardScreen> {
  Uint8List? _front;
  Uint8List? _back;
  CardType _type = CardType.all.first;
  bool _twoSets = false;
  bool _gray = false;
  int _copies = 1;
  bool _busy = false;

  Future<void> _capture(bool front) async {
    final raw = await pickSingleImage(context);
    if (raw == null || !mounted) return;
    final aspect = _type.wMm / _type.hMm;
    final jpeg = await Navigator.push<Uint8List>(
      context,
      MaterialPageRoute(
        builder: (_) => CropScreen(
          bytes: raw,
          aspect: aspect,
          outW: (_type.wMm / 25.4 * 300).round(),
          title: front ? 'الوجه الأمامي' : 'الوجه الخلفي',
          hint: 'خلي حواف البطاقة على حواف الإطار بالضبط',
        ),
      ),
    );
    if (jpeg == null) return;
    setState(() => front ? _front = jpeg : _back = jpeg);
  }

  ({List<PageSource> sources, Sheet sheet})? _build() {
    final f = _front;
    final b = _back;
    if (f == null && b == null) return null;
    final sources = <PageSource>[
      if (f != null) SourceLoader.prepared('front', f, _type.wMm, _type.hMm),
      if (b != null) SourceLoader.prepared('back', b, _type.wMm, _type.hMm),
    ];
    final two = _twoSets && _type.wMm <= 95;
    const frontIdx = 0;
    final backIdx = sources.length - 1;
    Sheet sheet;
    if (f != null && b != null) {
      sheet = idCardSheet(
          front: frontIdx,
          back: backIdx,
          twoSets: two,
          cardWmm: _type.wMm,
          cardHmm: _type.hMm);
    } else {
      // وجه واحد فقط: نكرره حسب الاختيار.
      final full = idCardSheet(
          front: 0, back: 0, twoSets: two, cardWmm: _type.wMm, cardHmm: _type.hMm);
      sheet = Sheet(full.format,
          two ? [full.items[0], full.items[2]] : [full.items[0]]);
    }
    return (sources: sources, sheet: sheet);
  }

  Future<void> _print() async {
    final built = _build();
    if (built == null) return;
    final state = AppScope.of(context);
    setState(() => _busy = true);
    final settings = JobSettings(
      paper: PaperSize.a4,
      grayscale: _gray,
      copies: _copies,
      highQuality: true,
    );
    await runPrintJob(
      context,
      service: PrintService(built.sources, settings),
      target: state.target,
      customSheets: [built.sheet],
      jobName: 'ID card',
    );
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final p = NeonScope.of(context).palette;
    final built = _build();
    final wide = MediaQuery.sizeOf(context).width > 900;

    final controls = <Widget>[
      NeonCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionLabel('نوع البطاقة', icon: Icons.credit_card_rounded),
            NeonSegmented<CardType>(
              values: CardType.all,
              selected: _type,
              labelOf: (v) => v.label,
              onChanged: (v) => setState(() {
                if (v.wMm != _type.wMm || v.hMm != _type.hMm) {
                  _front = null;
                  _back = null;
                }
                _type = v;
              }),
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      Row(
        children: [
          Expanded(child: _Slot(label: 'الوجه', bytes: _front, aspect: _type.wMm / _type.hMm, onTap: () => _capture(true))),
          const SizedBox(width: 12),
          Expanded(child: _Slot(label: 'الظهر', bytes: _back, aspect: _type.wMm / _type.hMm, onTap: () => _capture(false))),
        ],
      ),
      const SizedBox(height: 14),
      NeonCard(
        child: Column(
          children: [
            if (_type.wMm <= 95)
              _toggle('نسختين بنفس الورقة', _twoSets, (v) => setState(() => _twoSets = v)),
            _toggle('أبيض وأسود', _gray, (v) => setState(() => _gray = v)),
            Row(
              children: [
                const Expanded(
                    child: Text('عدد الأوراق', style: TextStyle(fontWeight: FontWeight.w700))),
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
      const SizedBox(height: 10),
      Text('تنطبع بالحجم الحقيقي على ورقة A4 مع خط قص خفيف.',
          style: TextStyle(color: p.muted, fontSize: 12)),
    ];

    final preview = built == null
        ? Center(
            child: Text('صوّر الوجه والظهر حتى تشوف المعاينة',
                style: TextStyle(color: p.muted)))
        : Padding(
            padding: const EdgeInsets.all(12),
            child: Center(
              child: SheetPreview(sheet: built.sheet, sources: built.sources, gray: _gray),
            ),
          );

    return Scaffold(
      appBar: AppBar(title: const Text('البطاقة الوطنية')),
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
                          SizedBox(height: 380, child: preview),
                        ],
                      ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: NeonButton(
                  label: 'طباعة البطاقة',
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

  Widget _toggle(String title, bool v, ValueChanged<bool> onChanged) => Row(
        children: [
          Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w700))),
          Switch(value: v, onChanged: onChanged),
        ],
      );
}

class _Slot extends StatelessWidget {
  const _Slot({required this.label, required this.bytes, required this.onTap, this.aspect = 85.6 / 54});
  final double aspect;
  final String label;
  final Uint8List? bytes;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = NeonScope.of(context).palette;
    return NeonCard(
      selected: bytes != null,
      padding: const EdgeInsets.all(10),
      onTap: onTap,
      child: Column(
        children: [
          AspectRatio(
            aspectRatio: aspect,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: bytes == null
                  ? Container(
                      color: p.primary.withValues(alpha: 0.08),
                      child: Icon(Icons.add_a_photo_rounded, color: p.primary, size: 34),
                    )
                  : Image.memory(bytes!, fit: BoxFit.cover),
            ),
          ),
          const SizedBox(height: 8),
          Text(bytes == null ? label : '$label ✓',
              style: const TextStyle(fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }
}
