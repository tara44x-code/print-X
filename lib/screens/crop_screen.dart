import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../services/sources.dart';
import '../theme/neon_theme.dart';
import '../widgets/neon.dart';

/// شاشة ضبط الإطار: حرّك وكبّر الصورة داخل الإطار، ودوّرها إذا لزم.
/// ترجع JPEG مقصوص بالأبعاد [outW]×[outH].
class CropScreen extends StatefulWidget {
  const CropScreen({
    super.key,
    required this.bytes,
    required this.aspect,
    required this.outW,
    required this.title,
    this.hint,
  });

  final Uint8List bytes;
  final double aspect;
  final int outW;
  final String title;
  final String? hint;

  int get outH => (outW / aspect).round();

  @override
  State<CropScreen> createState() => _CropScreenState();
}

class _CropScreenState extends State<CropScreen> {
  ui.Image? _image;
  final _ctrl = TransformationController();
  Size? _laidOutFor;
  int _imageVersion = 0;
  int _laidOutVersion = -1;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final decoded = await decodeUiImage(widget.bytes);
      // تصغير الصور الكبيرة جداً لتسريع العرض مع الحفاظ على جودة الطباعة.
      final scaled = await renderImage(decoded, maxSide: 3200);
      decoded.dispose();
      if (!mounted) return;
      setState(() {
        _image = scaled;
        _imageVersion++;
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذر فتح الصورة');
    }
  }

  Future<void> _rotate() async {
    final img = _image;
    if (img == null) return;
    setState(() => _busy = true);
    final rotated = await renderImage(img, maxSide: 3200, quarterTurns: 1);
    img.dispose();
    if (!mounted) return;
    setState(() {
      _image = rotated;
      _imageVersion++;
      _busy = false;
    });
  }

  @override
  void dispose() {
    _image?.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  ({double w, double h}) _childSize(Size frame, ui.Image img) {
    final scale0 = math.max(frame.width / img.width, frame.height / img.height);
    return (w: img.width * scale0, h: img.height * scale0);
  }

  void _resetIfNeeded(Size frame, ui.Image img) {
    if (_laidOutFor == frame && _laidOutVersion == _imageVersion) return;
    _laidOutFor = frame;
    _laidOutVersion = _imageVersion;
    final c = _childSize(frame, img);
    final m = Matrix4.translationValues(
        -(c.w - frame.width) / 2, -(c.h - frame.height) / 2, 0);
    // التعديل بعد انتهاء البناء حتى لا يستدعي setState أثناء build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _ctrl.value = m;
    });
  }

  Future<void> _done(Size frame) async {
    final img = _image;
    if (img == null) return;
    setState(() => _busy = true);
    final c = _childSize(frame, img);
    final inv = Matrix4.inverted(_ctrl.value);
    final tl = MatrixUtils.transformPoint(inv, Offset.zero);
    final br = MatrixUtils.transformPoint(inv, Offset(frame.width, frame.height));
    double cl(double v) => v.clamp(0.0, 1.0);
    final rect = Rect.fromLTRB(
      cl(tl.dx / c.w),
      cl(tl.dy / c.h),
      cl(br.dx / c.w),
      cl(br.dy / c.h),
    );
    final out = await renderImage(img,
        crop: rect, outW: widget.outW, outH: widget.outH);
    final jpeg = await uiImageToJpeg(out, quality: 93);
    out.dispose();
    if (mounted) Navigator.pop(context, jpeg);
  }

  @override
  Widget build(BuildContext context) {
    final p = NeonScope.of(context).palette;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: NeonBackground(
        child: SafeArea(
          child: _error != null
              ? Center(child: Text(_error!))
              : _image == null
                  ? Center(child: CircularProgressIndicator(color: p.primary))
                  : LayoutBuilder(builder: (context, box) {
                      final maxW = math.min(box.maxWidth - 32, 620.0);
                      final maxH = box.maxHeight * 0.62;
                      var fw = maxW;
                      var fh = fw / widget.aspect;
                      if (fh > maxH) {
                        fh = maxH;
                        fw = fh * widget.aspect;
                      }
                      final frame = Size(fw, fh);
                      final img = _image!;
                      _resetIfNeeded(frame, img);
                      final c = _childSize(frame, img);
                      return Column(
                        children: [
                          const SizedBox(height: 12),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 24),
                            child: Text(
                              widget.hint ?? 'حرّك الصورة وكبّرها بإصبعين حتى تملأ الإطار',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: p.muted),
                            ),
                          ),
                          const Spacer(),
                          Container(
                            width: fw,
                            height: fh,
                            decoration: BoxDecoration(
                              border: Border.all(color: p.primary, width: 2),
                              boxShadow: neonGlow(p.primary, 0.8, spread: 0.6),
                            ),
                            child: ClipRect(
                              child: InteractiveViewer(
                                key: ValueKey(_imageVersion),
                                transformationController: _ctrl,
                                constrained: false,
                                minScale: 1,
                                maxScale: 8,
                                boundaryMargin: EdgeInsets.zero,
                                child: SizedBox(
                                  width: c.w,
                                  height: c.h,
                                  child: RawImage(image: img, fit: BoxFit.fill),
                                ),
                              ),
                            ),
                          ),
                          const Spacer(),
                          Padding(
                            padding: const EdgeInsets.all(16),
                            child: Row(
                              children: [
                                Expanded(
                                  child: NeonButton(
                                    label: 'تدوير',
                                    icon: Icons.rotate_90_degrees_cw_rounded,
                                    outlined: true,
                                    onPressed: _busy ? null : _rotate,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  flex: 2,
                                  child: NeonButton(
                                    label: 'تم',
                                    icon: Icons.check_rounded,
                                    busy: _busy,
                                    onPressed: () => _done(frame),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      );
                    }),
        ),
      ),
    );
  }
}
