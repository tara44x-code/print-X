import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../models/studio.dart';
import 'package:flutter/foundation.dart';

import '../services/magic_wand.dart';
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
  List<File> _outfits = [];
  int _tab = 0;
  bool _busy = true;
  Uint8List? _rgba;
  final List<Uint8List?> _history = [];
  bool _wand = false;
  double _tolerance = 32;
  String? _busyText;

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
    if (_s.outfitPath != null && File(_s.outfitPath!).existsSync()) {
      _outfit = await decodeUiImage(await File(_s.outfitPath!).readAsBytes());
    } else {
      _s.outfitPath = null;
    }
    final bd = await _person!.toByteData(format: ui.ImageByteFormat.rawRgba);
    _rgba = bd!.buffer.asUint8List();
    final m = _s.mask;
    if (m != null && m.length == _person!.width * _person!.height) {
      _cutout = await applyAlphaMask(_person!, m);
    } else {
      _s.mask = null;
      _s.removeBg = false;
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  void dispose() {
    _person?.dispose();
    _cutout?.dispose();
    _outfit?.dispose();
    super.dispose();
  }

  Future<void> _setMask(Uint8List? mask, {bool record = true}) async {
    if (record) _history.add(_s.mask);
    final old = _cutout;
    _s.mask = mask;
    _s.removeBg = mask != null;
    _cutout = mask == null ? null : await applyAlphaMask(_person!, featherMask(mask, _person!.width, _person!.height));
    old?.dispose();
    if (mounted) setState(() {});
  }

  Future<void> _eraseAt(Offset local, Size box) async {
    final p = _person;
    final rgba = _rgba;
    if (p == null || rgba == null || _busy) return;
    final x = (local.dx / box.width * p.width).round();
    final y = (local.dy / box.height * p.height).round();
    setState(() => _busy = true);
    final keep = _s.mask ?? (Uint8List(p.width * p.height)..fillRange(0, p.width * p.height, 255));
    final res = await compute(_eraseJob,
        (rgba: rgba, w: p.width, h: p.height, keep: keep, x: x, y: y, tol: _tolerance, auto: false));
    await _setMask(res);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _autoErase() async {
    final p = _person;
    final rgba = _rgba;
    if (p == null || rgba == null) return;
    setState(() => _busy = true);
    final keep = _s.mask ?? (Uint8List(p.width * p.height)..fillRange(0, p.width * p.height, 255));
    final res = await compute(_eraseJob,
        (rgba: rgba, w: p.width, h: p.height, keep: keep, x: 0, y: 0, tol: _tolerance, auto: true));
    final removed = res.where((v) => v == 0).length;
    if (removed < p.width * p.height * 0.03) {
      if (mounted) {
        setState(() => _busy = false);
        showNeonSnack(context, 'ما لگيت خلفية سادة. فعّل العصا السحرية واضغط على الخلفية بنفسك', error: true);
      }
      return;
    }
    await _setMask(res);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _undo() async {
    if (_history.isEmpty) return;
    await _setMask(_history.removeLast(), record: false);
  }

  Future<void> _addOutfit() async {
    final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['png']);
    if (f == null) return;
    final bytes = await f.readAsBytes();
    final saved = await OutfitStore.add(bytes);
    _outfits = await OutfitStore.list();
    await _selectOutfit(saved);
  }

  Future<void> _selectOutfit(File? f) async {
    _outfit?.dispose();
    _outfit = null;
    _s.outfitPath = f?.path;
    if (f != null) {
      try {
        _outfit = await decodeUiImage(await f.readAsBytes());
      } catch (_) {
        _s.outfitPath = null;
        if (mounted) showNeonSnack(context, 'ملف البدلة غير صالح', error: true);
      }
    }
    if (mounted) setState(() {});
  }

  Future<void> _deleteOutfit(File f) async {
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
    if (_s.outfitPath == f.path) await _selectOutfit(null);
    try {
      f.deleteSync();
    } catch (_) {}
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
                return GestureDetector(
                  onTapUp: (d) {
                    if (_wand) _eraseAt(d.localPosition, Size(box.maxWidth, box.maxHeight));
                  },
                  onScaleStart: (d) {
                    _startCenter = _s.outfitCenter;
                    _startScale = _s.outfitScale;
                    _startFocal = d.localFocalPoint;
                  },
                  onScaleUpdate: (d) {
                    if (_outfit == null || _wand) return;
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
                          person: _person!, cutout: _cutout, outfit: _outfit, s: _s),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GestureDetector(
          onTap: () => setState(() => _wand = !_wand),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              color: _wand ? p.primary.withValues(alpha: 0.18) : Colors.transparent,
              border: Border.all(color: _wand ? p.primary : p.text.withValues(alpha: 0.2), width: _wand ? 2 : 1),
            ),
            child: Row(
              children: [
                Icon(Icons.auto_fix_high_rounded, color: _wand ? p.primary : p.muted),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _wand ? 'العصا السحرية شغالة: اضغط على الخلفية بالصورة' : 'العصا السحرية (اضغط هنا ثم على الخلفية)',
                    style: TextStyle(fontWeight: FontWeight.w800, color: _wand ? p.primary : p.text),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ActionChip(
              avatar: Icon(Icons.wallpaper_rounded, size: 18, color: p.primary),
              label: const Text('حذف تلقائي'),
              onPressed: _busy ? null : _autoErase,
            ),
            ActionChip(
              avatar: Icon(Icons.undo_rounded, size: 18, color: p.primary),
              label: const Text('تراجع'),
              onPressed: _history.isEmpty || _busy ? null : _undo,
            ),
            ActionChip(
              avatar: Icon(Icons.restart_alt_rounded, size: 18, color: p.primary),
              label: const Text('الصورة الأصلية'),
              onPressed: _s.mask == null || _busy ? null : () => _setMask(null),
            ),
          ],
        ),
        _slider('الحساسية', Icons.tune_rounded, _tolerance, 10, 80,
            (v) => setState(() => _tolerance = v)),
        Text('إذا حذف جزء من الشخص: تراجع وقلل الحساسية. إذا بقت خلفية: زيدها أو اضغط عليها مرة ثانية.',
            style: TextStyle(color: p.muted, fontSize: 12, height: 1.5)),
        const SizedBox(height: 10),
        Text('لون الخلفية الجديدة', style: TextStyle(color: p.muted, fontSize: 13)),
        const SizedBox(height: 8),
        Opacity(
          opacity: _s.mask != null ? 1 : 0.4,
          child: _swatches(StudioSettings.bgColors, _s.bgColor,
              (c) => setState(() => _s.bgColor = c), p),
        ),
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
                  selected: _s.outfitPath == f.path,
                  onTap: () => _selectOutfit(f),
                  onLong: () => _deleteOutfit(f),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Image.file(f, fit: BoxFit.contain, cacheWidth: 160),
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


Uint8List _eraseJob(
    ({Uint8List rgba, int w, int h, Uint8List keep, int x, int y, double tol, bool auto}) a) {
  if (a.auto) return autoErase(a.rgba, a.w, a.h, a.keep, a.tol);
  return floodErase(a.rgba, a.w, a.h, a.keep, [(a.x, a.y)], a.tol);
}
