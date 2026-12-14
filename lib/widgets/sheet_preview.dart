import 'package:flutter/material.dart';

import '../models/job_settings.dart';
import '../services/layout_engine.dart';
import '../services/sources.dart';
import '../theme/neon_theme.dart';
import 'neon.dart';

const _grayMatrix = <double>[
  0.2126, 0.7152, 0.0722, 0, 0, //
  0.2126, 0.7152, 0.0722, 0, 0,
  0.2126, 0.7152, 0.0722, 0, 0,
  0, 0, 0, 1, 0,
];

/// معاينة ورقة واحدة كما ستُطبع (تُرسم مباشرة بدون إنشاء PDF).
class SheetPreview extends StatelessWidget {
  const SheetPreview({
    super.key,
    required this.sheet,
    required this.sources,
    this.gray = false,
    this.label,
  });

  final Sheet? sheet;
  final List<PageSource> sources;
  final bool gray;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final t = NeonScope.of(context);
    final s = sheet;
    final aspect = s == null ? 210 / 297 : s.format.width / s.format.height;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: AspectRatio(
            aspectRatio: aspect,
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(4),
                boxShadow: neonGlow(t.palette.primary, t.glow * 0.6, spread: 0.6),
              ),
              child: s == null
                  ? const Center(
                      child: Text('ورقة فارغة',
                          style: TextStyle(color: Colors.black38, fontSize: 12)))
                  : LayoutBuilder(builder: (context, c) {
                      final k = c.maxWidth / s.format.width;
                      final children = <Widget>[];
                      for (final p in s.items) {
                        final src = sources[p.source];
                        final thumb = src.thumb;
                        Widget img = thumb == null
                            ? const ColoredBox(color: Color(0xFFDDDDDD))
                            : Image.memory(thumb,
                                fit: p.fit == FitMode.cover ? BoxFit.cover : BoxFit.fill,
                                gaplessPlayback: true,
                                filterQuality: FilterQuality.medium);
                        if (gray) {
                          img = ColorFiltered(
                              colorFilter: const ColorFilter.matrix(_grayMatrix),
                              child: img);
                        }
                        if (p.fit == FitMode.cover) {
                          children.add(Positioned(
                            left: p.x * k,
                            top: p.y * k,
                            width: p.w * k,
                            height: p.h * k,
                            child: ClipRect(child: img),
                          ));
                        } else {
                          final r = fitRect(src.info, p);
                          children.add(Positioned(
                            left: r.x * k,
                            top: r.y * k,
                            width: r.w * k,
                            height: r.h * k,
                            child: img,
                          ));
                        }
                        if (p.cutGuide) {
                          children.add(Positioned(
                            left: p.x * k,
                            top: p.y * k,
                            width: p.w * k,
                            height: p.h * k,
                            child: IgnorePointer(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                    border: Border.all(color: Colors.black26, width: 0.6)),
                              ),
                            ),
                          ));
                        }
                      }
                      return ClipRect(child: Stack(children: children));
                    }),
            ),
          ),
        ),
        if (label != null) ...[
          const SizedBox(height: 8),
          Text(label!, style: TextStyle(color: t.palette.muted, fontSize: 12)),
        ],
      ],
    );
  }
}
