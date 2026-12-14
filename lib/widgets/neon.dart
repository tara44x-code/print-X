import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/neon_theme.dart';

List<BoxShadow> neonGlow(Color c, double glow, {double spread = 1}) {
  if (glow <= 0.01) return const [];
  return [
    BoxShadow(color: c.withValues(alpha: 0.55 * glow), blurRadius: 18 * spread),
    BoxShadow(color: c.withValues(alpha: 0.25 * glow), blurRadius: 42 * spread, spreadRadius: 1),
  ];
}

/// خلفية بشبكة خفيفة وهالات ملونة.
class NeonBackground extends StatelessWidget {
  const NeonBackground({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = NeonScope.of(context);
    return CustomPaint(
      painter: _GridPainter(t.palette, t.glow),
      child: child,
    );
  }
}

class _GridPainter extends CustomPainter {
  _GridPainter(this.p, this.glow);
  final NeonPalette p;
  final double glow;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = p.background);
    final blobs = [
      (Offset(size.width * 0.9, size.height * 0.05), p.primary),
      (Offset(size.width * 0.05, size.height * 0.55), p.secondary),
      (Offset(size.width * 0.8, size.height * 1.0), p.primary),
    ];
    for (final b in blobs) {
      final r = math.max(size.width, 400.0) * 0.6;
      canvas.drawCircle(
        b.$1,
        r,
        Paint()
          ..shader = RadialGradient(colors: [
            b.$2.withValues(alpha: (p.dark ? 0.16 : 0.10) * (0.4 + glow)),
            b.$2.withValues(alpha: 0),
          ]).createShader(Rect.fromCircle(center: b.$1, radius: r)),
      );
    }
    final line = Paint()
      ..color = p.primary.withValues(alpha: p.dark ? 0.05 : 0.06)
      ..strokeWidth = 1;
    const step = 34.0;
    for (double x = 0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), line);
    }
    for (double y = 0; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
    }
  }

  @override
  bool shouldRepaint(_GridPainter old) => old.p != p || old.glow != glow;
}

/// بطاقة بحافة نيون متوهجة.
class NeonCard extends StatelessWidget {
  const NeonCard({
    super.key,
    required this.child,
    this.color,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.selected = false,
  });

  final Widget child;
  final Color? color;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final t = NeonScope.of(context);
    final c = color ?? t.palette.primary;
    final g = t.glow * (selected ? 1.0 : 0.45);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      decoration: BoxDecoration(
        color: t.palette.surface.withValues(alpha: t.palette.dark ? 0.82 : 0.95),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
            color: c.withValues(alpha: selected ? 0.95 : 0.4), width: selected ? 1.6 : 1),
        boxShadow: selected ? neonGlow(c, g, spread: 0.7) : null,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          splashColor: c.withValues(alpha: 0.15),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

/// زر نيون بتدرج لوني.
class NeonButton extends StatefulWidget {
  const NeonButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.outlined = false,
    this.expand = true,
    this.busy = false,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool outlined;
  final bool expand;
  final bool busy;

  @override
  State<NeonButton> createState() => _NeonButtonState();
}

class _NeonButtonState extends State<NeonButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final t = NeonScope.of(context);
    final p = t.palette;
    final enabled = widget.onPressed != null && !widget.busy;
    final fg = widget.outlined ? p.primary : (p.dark ? Colors.black : Colors.white);
    final content = Row(
      mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (widget.busy)
          SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2.4, color: fg),
          )
        else if (widget.icon != null)
          Icon(widget.icon, color: fg, size: 22),
        if (widget.icon != null || widget.busy) const SizedBox(width: 10),
        Flexible(
          child: Text(
            widget.label,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: fg, fontWeight: FontWeight.w800, fontSize: 16),
          ),
        ),
      ],
    );
    return AnimatedScale(
      scale: _down ? 0.96 : 1,
      duration: const Duration(milliseconds: 110),
      child: AnimatedOpacity(
        opacity: enabled ? 1 : 0.45,
        duration: const Duration(milliseconds: 150),
        child: GestureDetector(
          onTapDown: enabled ? (_) => setState(() => _down = true) : null,
          onTapCancel: () => setState(() => _down = false),
          onTapUp: enabled
              ? (_) {
                  setState(() => _down = false);
                  widget.onPressed!();
                }
              : null,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: widget.outlined
                  ? null
                  : LinearGradient(colors: [p.primary, p.secondary]),
              border: widget.outlined ? Border.all(color: p.primary, width: 1.5) : null,
              boxShadow: enabled ? neonGlow(p.primary, t.glow * 0.8, spread: 0.6) : null,
            ),
            child: content,
          ),
        ),
      ),
    );
  }
}

/// نص بتوهج نيون.
class GlowText extends StatelessWidget {
  const GlowText(this.text, {super.key, this.size = 28, this.color});
  final String text;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = NeonScope.of(context);
    final c = color ?? t.palette.primary;
    return Text(
      text,
      style: TextStyle(
        fontSize: size,
        fontWeight: FontWeight.w900,
        color: t.palette.dark ? Colors.white : c,
        shadows: t.palette.dark
            ? [
                Shadow(color: c, blurRadius: 8 * t.glow),
                Shadow(color: c, blurRadius: 22 * t.glow),
              ]
            : null,
      ),
    );
  }
}

/// أزرار اختيار متعددة بشكل نيون.
class NeonSegmented<T> extends StatelessWidget {
  const NeonSegmented({
    super.key,
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onChanged,
  });

  final List<T> values;
  final T selected;
  final String Function(T) labelOf;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = NeonScope.of(context);
    final p = t.palette;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final v in values)
          GestureDetector(
            onTap: () => onChanged(v),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                color: v == selected
                    ? p.primary.withValues(alpha: p.dark ? 0.18 : 0.12)
                    : Colors.transparent,
                border: Border.all(
                  color: v == selected ? p.primary : p.text.withValues(alpha: 0.18),
                  width: v == selected ? 1.5 : 1,
                ),
                boxShadow: v == selected ? neonGlow(p.primary, t.glow * 0.5, spread: 0.4) : null,
              ),
              child: Text(
                labelOf(v),
                style: TextStyle(
                  color: v == selected ? p.primary : p.text,
                  fontWeight: v == selected ? FontWeight.w800 : FontWeight.w500,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.icon});
  final String text;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final p = NeonScope.of(context).palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10, top: 4),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 18, color: p.secondary),
            const SizedBox(width: 8),
          ],
          Text(text,
              style: TextStyle(
                  color: p.text, fontWeight: FontWeight.w800, fontSize: 15)),
        ],
      ),
    );
  }
}

void showNeonSnack(BuildContext context, String message, {bool error = false}) {
  final p = NeonScope.of(context).palette;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Row(
        children: [
          Icon(error ? Icons.error_outline : Icons.check_circle_outline,
              color: error ? Colors.redAccent : p.primary),
          const SizedBox(width: 10),
          Expanded(child: Text(message)),
        ],
      ),
    ));
}
