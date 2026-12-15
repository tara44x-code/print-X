import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../models/studio.dart';
import '../services/bg_ai.dart';
import '../services/sources.dart';
import '../theme/neon_theme.dart';
import '../widgets/neon.dart';

class StudioResult {
  StudioResult(this.jpeg, this.settings);
  final Uint8List jpeg;
  final StudioSettings settings;
}

/// استوديو الصورة الشخصية: حذف الخلفية، فلاتر، بدلات PNG، إطارات.
class PhotoStudioScreen extends StatefulWidget {
  const PhotoStudioScreen({
    super.key,
    required this.jpeg,
    required this.aspect,
    required this.outW,
    this.initial,
  });

  final Uint8List jpeg;
  final double aspect;
  final int outW;
  final StudioSettings? initial;

  @override
  State<PhotoStudioScreen> createState() => _PhotoStudioScreenState();
}

class _PhotoStudioScreenState extends State<PhotoStudioScreen> {
  late final StudioSettings _s = widget.initial ?? StudioSettings();
  ui.Image? _person;
  ui.Image? _cutout;
  ui.Image? _outfit;
  List<OutfitItem> _outfits = [];
  int _tab = 0;
  bool _busy = true;

  String? _busyText;

  // الفرشاة: 0 بدون، 1 مسح، 2 إرجاع
  int _brush = 0;
  double _brushSize = 18;
  final List<BrushStroke> _strokes = [];
  final List<Uint8List?> _maskHistory = [];

  // لحركة البدلة
  Offset _startCenter = Offset.zero;
  double _startScale = 1;
  Offset _startFocal = Offset.zero;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    _person = await decodeUiImage(widget.jpeg);
    try {
      _outfits = await OutfitStore.list();
    } catch (_) {
      _outfits = [];
    }
    final sel = _outfits.where((o) => o.id == _s.outfitPath);
    if (sel.isNotEmpty) {
      _outfit = await decodeUiImage(sel.first.bytes);
    } else {
      _s.outfitPath = null;
    }
    final m = _s.mask;
    if (m != null && m.length == _person!.width * _person!.height) {
      _cutout = await applyAlphaMask(_person!, m);
    } else {
      _s.mask = null;
      _s.removeBg = false;
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _removeBg() async {
    final p = _person;
    if (p == null) return;
    setState(() {
      _busy = true;
      _busyText = 'جاري حذف الخلفية بالذكاء الاصطناعي...';
    });
    try {
      final mask = await BgAi.mask(p);
      final cut = await applyAlphaMask(p, mask);
      _maskHistory.add(_s.mask);
      _cutout?.dispose();
      _cutout = cut;
      _s.mask = mask;
      _s.removeBg = true;
    } catch (e) {
      debugPrint('bg ai failed: $e');
      if (mounted) showNeonSnack(context, 'ما گدرت أحذف الخلفية: $e', error: true);
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _busyText = null;
      });
    }
  }

  /// يحفظ خطوط الفرشاة بالقناع.
  Future<void> _bakeStrokes() async {
    final p = _person;
    if (p == null || _strokes.isEmpty) return;
    final batch = List<BrushStroke>.of(_strokes);
    final n = p.width * p.height;
    final base = _s.mask ?? (Uint8List(n)..fillRange(0, n, 255));
    final res = await compute(bakeStrokes, (
      mask: base,
      w: p.width,
      h: p.height,
      strokes: [
        for (final st in batch)
          (st.restore, st.radius, [for (final o in st.points) ...[o.dx, o.dy]])
      ],
    ));
    final cut = await applyAlphaMask(p, res);
    if (!mounted) return;
    setState(() {
      _maskHistory.add(_s.mask);
      _cutout?.dispose();
      _cutout = cut;
      _s.mask = res;
      _s.removeBg = true;
      _strokes.removeWhere(batch.contains);
    });
  }

  Future<void> _undoMask() async {
    if (_maskHistory.isEmpty) return;
    final prev = _maskHistory.removeLast();
    final p = _person!;
    final cut = prev == null ? null : await applyAlphaMask(p, prev);
    if (!mounted) return;
    setState(() {
      _cutout?.dispose();
      _cutout = cut;
      _s.mask = prev;
      _s.removeBg = prev != null;
    });
  }

  void _restoreBg() {
    _maskHistory.add(_s.mask);
    setState(() {
      _s.removeBg = false;
      _s.mask = null;
      _cutout?.dispose();
      _cutout = null;
    });
  }

  @override
  void dispose() {
    _person?.dispose();
    _cutout?.dispose();
    _outfit?.dispose();
    super.dispose();
  }

  Future<void> _addOutfit() async {
    final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['png']);
    if (f == null) return;
    final bytes = await f.readAsBytes();
    final saved = await OutfitStore.add(bytes);
    _outfits = await OutfitStore.list();
    await _selectOutfit(saved);
  }

  Future<void> _selectOutfit(OutfitItem? f) async {
    _outfit?.dispose();
    _outfit = null;
    _s.outfitPath = f?.id;
    if (f != null) {
      try {
        _outfit = await decodeUiImage(f.bytes);
      } catch (_) {
        _s.outfitPath = null;
        if (mounted) showNeonSnack(context, 'ملف البدلة غير صالح', error: true);
      }
    }
    if (mounted) setState(() {});
  }

  Future<void> _deleteOutfit(OutfitItem f) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف هاي البدلة؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('لا')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حذف')),
        ],
      ),
    );
    if (ok != true) return;
    if (_s.outfitPath == f.id) await _selectOutfit(null);
    await OutfitStore.remove(f);
    _outfits = await OutfitStore.list();
    if (mounted) setState(() {});
  }

  Future<void> _done() async {
    final p = _person;
    if (p == null) return;
    setState(() {
      _busy = true;
      _busyText = 'جاري التجهيز...';
    });
    final w = widget.outW;
    final h = (w / widget.aspect).round();
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec);
    canvas.drawRect(Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), Paint()..color = Colors.white);
    StudioPainter(person: p, cutout: _cutout, outfit: _outfit, s: _s)
        .paint(canvas, Size(w.toDouble(), h.toDouble()));
    final pic = rec.endRecording();
    final img = await pic.toImage(w, h);
    pic.dispose();
    final jpeg = await uiImageToJpeg(img, quality: 94);
    img.dispose();
    if (mounted) Navigator.pop(context, StudioResult(jpeg, _s));
  }

  @override
  Widget build(BuildContext context) {
    final p = NeonScope.of(context).palette;
    final wide = MediaQuery.sizeOf(context).width > 900;

    final preview = _person == null
        ? Center(child: CircularProgressIndicator(color: p.primary))
        : Center(
            child: AspectRatio(
              aspectRatio: widget.aspect,
              child: LayoutBuilder(builder: (context, box) {
                Offset toImg(Offset local) => Offset(
                    local.dx / box.maxWidth * _person!.width,
                    local.dy / box.maxHeight * _person!.height);
                return GestureDetector(
                  onScaleStart: (d) {
                    if (_brush != 0) {
                      setState(() => _strokes.add(BrushStroke(
                          restore: _brush == 2,
                          radius: _brushSize / box.maxWidth * _person!.width)
                        ..points.add(toImg(d.localFocalPoint))));
                      return;
                    }
                    _startCenter = _s.outfitCenter;
                    _startScale = _s.outfitScale;
                    _startFocal = d.localFocalPoint;
                  },
                  onScaleEnd: (_) {
                    if (_brush != 0) _bakeStrokes();
                  },
                  onScaleUpdate: (d) {
                    if (_brush != 0) {
                      if (_strokes.isNotEmpty) {
                        setState(() => _strokes.last.points.add(toImg(d.localFocalPoint)));
                      }
                      return;
                    }
                    if (_outfit == null) return;
                    final delta = d.localFocalPoint - _startFocal;
                    setState(() {
                      _s.outfitCenter = Offset(
                        (_startCenter.dx + delta.dx / box.maxWidth).clamp(-0.5, 1.5),
                        (_startCenter.dy + delta.dy / box.maxHeight).clamp(-0.5, 2.0),
                      );
                      _s.outfitScale = (_startScale * d.scale).clamp(0.3, 3.0);
                    });
                  },
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      boxShadow: neonGlow(p.primary, 0.4, spread: 0.5),
                    ),
                    child: CustomPaint(
                      painter: StudioPainter(
                          person: _person!,
                          cutout: _cutout,
                          outfit: _outfit,
                          s: _s,
                          strokes: _strokes),
                      child: const SizedBox.expand(),
                    ),
                  ),
                );
              }),
            ),
          );

    final tabs = ['الخلفية', 'الفلاتر', 'البدلات', 'الإطار'];
    final controls = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NeonSegmented<int>(
          values: const [0, 1, 2, 3],
          selected: _tab,
          labelOf: (i) => tabs[i],
          onChanged: (i) => setState(() => _tab = i),
        ),
        const SizedBox(height: 12),
        NeonCard(
          child: switch (_tab) {
            0 => _bgPanel(p),
            1 => _filterPanel(p),
            2 => _outfitPanel(p),
            _ => _framePanel(p),
          },
        ),
      ],
    );

    return Scaffold(
      appBar: AppBar(title: const Text('تعديل الصورة')),
      body: NeonBackground(
        child: SafeArea(
          child: Stack(
            children: [
              Column(
                children: [
                  Expanded(
                    child: wide
                        ? Row(children: [
                            Expanded(child: Padding(padding: const EdgeInsets.all(24), child: preview)),
                            Expanded(
                                child: SingleChildScrollView(
                                    padding: const EdgeInsets.all(16), child: controls)),
                          ])
                        : Column(
                            children: [
                              Expanded(
                                  flex: 5,
                                  child: Padding(
                                      padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
                                      child: preview)),
                              Expanded(
                                flex: 6,
                                child: SingleChildScrollView(
                                    padding: const EdgeInsets.symmetric(horizontal: 16),
                                    child: controls),
                              ),
                            ],
                          ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: NeonButton(
                      label: 'تم',
                      icon: Icons.check_rounded,
                      busy: _busy,
                      onPressed: _person == null ? null : _done,
                    ),
                  ),
                ],
              ),
              if (_busy && _busyText != null)
                Positioned.fill(
                  child: ColoredBox(
                    color: p.background.withValues(alpha: 0.6),
                    child: Center(
                      child: NeonCard(
                        selected: true,
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          CircularProgressIndicator(color: p.primary),
                          const SizedBox(height: 12),
                          Text(_busyText!),
                        ]),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _swatches(List<Color> colors, Color selected, ValueChanged<Color> onTap, NeonPalette p) {
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final c in colors)
          GestureDetector(
            onTap: () => onTap(c),
            child: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: c,
                shape: BoxShape.circle,
                border: Border.all(
                    color: c.toARGB32() == selected.toARGB32() ? p.primary : p.text.withValues(alpha: 0.25),
                    width: c.toARGB32() == selected.toARGB32() ? 3 : 1),
              ),
            ),
          ),
      ],
    );
  }

  Widget _bgPanel(NeonPalette p) {
    final done = _s.removeBg && _cutout != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!BgAi.supported)
          Text('الحذف التلقائي متوفر بنسخة الموبايل والحاسبة. هنا تگدر تستخدم فرشاة المسح.',
              style: TextStyle(color: p.muted, fontSize: 12, height: 1.5))
        else
        NeonButton(
          label: 'حذف الخلفية تلقائياً',
          icon: Icons.auto_awesome_rounded,
          busy: _busy && _busyText != null,
          onPressed: _busy ? null : _removeBg,
        ),
        if (done)
          TextButton.icon(
            onPressed: _restoreBg,
            icon: const Icon(Icons.restart_alt_rounded),
            label: const Text('رجّع الخلفية الأصلية'),
          ),
        const SizedBox(height: 12),
        Text('الفرشاة: امسح بقايا الخلفية، أو ارجّع جزء انحذف بالغلط',
            style: TextStyle(color: p.muted, fontSize: 13)),
        const SizedBox(height: 8),
        NeonSegmented<int>(
          values: const [0, 1, 2],
          selected: _brush,
          labelOf: (v) => const ['إيقاف', '🧽 مسح', '🖌️ إرجاع'][v],
          onChanged: (v) => setState(() => _brush = v),
        ),
        if (_brush != 0) ...[
          _slider('الحجم', Icons.brush_rounded, _brushSize, 4, 60,
              (v) => setState(() => _brushSize = v)),
          Text(
              _brush == 1
                  ? 'اسحب إصبعك على الأماكن اللي تريد تحذفها'
                  : 'اسحب إصبعك على الجزء اللي انحذف حتى يرجع',
              style: TextStyle(color: p.primary, fontSize: 12)),
        ],
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: _maskHistory.isEmpty ? null : _undoMask,
            icon: const Icon(Icons.undo_rounded),
            label: const Text('تراجع'),
          ),
        ),
        const SizedBox(height: 6),
        Text('لون الخلفية الجديدة', style: TextStyle(color: p.muted, fontSize: 13)),
        const SizedBox(height: 8),
        Opacity(
          opacity: done || _s.mask != null ? 1 : 0.4,
          child: _swatches(StudioSettings.bgColors, _s.bgColor,
              (c) => setState(() => _s.bgColor = c), p),
        ),
        const SizedBox(height: 10),
        if (BgAi.supported)
          Text('يشتغل على الجهاز نفسه بدون إنترنت. أول مرة ياخذ ثواني.',
            style: TextStyle(color: p.muted, fontSize: 12)),
      ],
    );
  }

  Widget _slider(String label, IconData icon, double v, double min, double max,
      ValueChanged<double> onChanged) {
    final p = NeonScope.of(context).palette;
    return Row(
      children: [
        Icon(icon, size: 20, color: p.muted),
        const SizedBox(width: 6),
        SizedBox(width: 56, child: Text(label, style: const TextStyle(fontSize: 13))),
        Expanded(
            child: Slider(value: v.clamp(min, max), min: min, max: max, onChanged: onChanged)),
      ],
    );
  }

  Widget _filterPanel(NeonPalette p) {
    return Column(
      children: [
        _slider('إضاءة', Icons.light_mode_rounded, _s.brightness, -0.3, 0.3,
            (v) => setState(() => _s.brightness = v)),
        _slider('تباين', Icons.contrast_rounded, _s.contrast, 0.7, 1.4,
            (v) => setState(() => _s.contrast = v)),
        _slider('دفء', Icons.wb_sunny_outlined, _s.warmth, -1, 1,
            (v) => setState(() => _s.warmth = v)),
        Row(children: [
          const Expanded(
              child: Text('أبيض وأسود', style: TextStyle(fontWeight: FontWeight.w700))),
          Switch(value: _s.gray, onChanged: (v) => setState(() => _s.gray = v)),
        ]),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: TextButton.icon(
            onPressed: () => setState(() {
              _s.brightness = 0;
              _s.contrast = 1;
              _s.warmth = 0;
              _s.gray = false;
            }),
            icon: const Icon(Icons.restart_alt_rounded),
            label: const Text('إرجاع'),
          ),
        ),
      ],
    );
  }

  Widget _outfitPanel(NeonPalette p) {
    Widget tile({required Widget child, required bool selected, VoidCallback? onTap, VoidCallback? onLong}) {
      return GestureDetector(
        onTap: onTap,
        onLongPress: onLong,
        child: Container(
          width: 72,
          height: 72,
          margin: const EdgeInsetsDirectional.only(end: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            color: p.text.withValues(alpha: 0.06),
            border: Border.all(
                color: selected ? p.primary : p.text.withValues(alpha: 0.15),
                width: selected ? 2.4 : 1),
          ),
          clipBehavior: Clip.antiAlias,
          child: child,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 76,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              tile(
                selected: false,
                onTap: _addOutfit,
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(Icons.add_photo_alternate_rounded, color: p.primary),
                  Text('PNG', style: TextStyle(color: p.primary, fontSize: 11)),
                ]),
              ),
              tile(
                selected: _s.outfitPath == null,
                onTap: () => _selectOutfit(null),
                child: Center(
                    child: Text('بدون', style: TextStyle(color: p.text, fontSize: 12))),
              ),
              for (final f in _outfits)
                tile(
                  selected: _s.outfitPath == f.id,
                  onTap: () => _selectOutfit(f),
                  onLong: () => _deleteOutfit(f),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Image.memory(f.bytes, fit: BoxFit.contain, cacheWidth: 160),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        if (_outfit == null)
          Text(
              'أضف صورة بدلة PNG بدون خلفية (قاط، بدلة عسكرية...). تنحفظ عندك للمرات الجاية. للحذف: اضغط عليها مطولاً.',
              style: TextStyle(color: p.muted, fontSize: 12, height: 1.6))
        else ...[
          Text('اسحب البدلة بإصبعك على الصورة، وكبّرها أو صغّرها بإصبعين.',
              style: TextStyle(color: p.muted, fontSize: 12)),
          _slider('الحجم', Icons.open_in_full_rounded, _s.outfitScale, 0.3, 3,
              (v) => setState(() => _s.outfitScale = v)),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (final m in const [
                (Icons.keyboard_arrow_up_rounded, Offset(0, -0.01)),
                (Icons.keyboard_arrow_down_rounded, Offset(0, 0.01)),
                (Icons.keyboard_arrow_left_rounded, Offset(-0.01, 0)),
                (Icons.keyboard_arrow_right_rounded, Offset(0.01, 0)),
              ])
                IconButton(
                  onPressed: () => setState(() => _s.outfitCenter += m.$2),
                  icon: Icon(m.$1, color: p.primary),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _framePanel(NeonPalette p) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        NeonSegmented<int>(
          values: List.generate(StudioSettings.frameNames.length, (i) => i),
          selected: _s.frame,
          labelOf: (i) => StudioSettings.frameNames[i],
          onChanged: (i) => setState(() => _s.frame = i),
        ),
        const SizedBox(height: 14),
        Text('لون الإطار', style: TextStyle(color: p.muted, fontSize: 13)),
        const SizedBox(height: 8),
        _swatches(StudioSettings.frameColors, _s.frameColor,
            (c) => setState(() => _s.frameColor = c), p),
      ],
    );
  }
}

