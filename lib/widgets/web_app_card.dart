import 'package:barcode/barcode.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../platform.dart';
import '../theme/neon_theme.dart';
import 'neon.dart';

/// بطاقة نسخة الويب: رابط + QR حتى تفتحه من الآيباد أو أي متصفح.
class WebAppCard extends StatelessWidget {
  const WebAppCard({super.key});

  @override
  Widget build(BuildContext context) {
    final p = NeonScope.of(context).palette;
    return NeonCard(
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            color: Colors.white,
            child: const SizedBox(width: 96, height: 96, child: CustomPaint(painter: _QrPainter(kWebAppUrl))),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('نسخة الويب', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                const SizedBox(height: 4),
                Text(
                  isWeb
                      ? 'إنت هسه بنسخة الويب. تشتغل على الآيباد والآيفون وأي متصفح.'
                      : 'للآيباد والآيفون وأي حاسبة: صوّر الرمز أو افتح الرابط بسفاري.',
                  style: TextStyle(color: p.muted, fontSize: 12, height: 1.5),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 4,
                  children: [
                    TextButton.icon(
                      onPressed: () => launchUrl(Uri.parse(kWebAppUrl),
                          mode: LaunchMode.externalApplication),
                      icon: const Icon(Icons.open_in_browser_rounded, size: 18),
                      label: const Text('فتح'),
                    ),
                    TextButton.icon(
                      onPressed: () async {
                        await Clipboard.setData(const ClipboardData(text: kWebAppUrl));
                        if (context.mounted) showNeonSnack(context, 'انتسخ الرابط');
                      },
                      icon: const Icon(Icons.copy_rounded, size: 18),
                      label: const Text('نسخ الرابط'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _QrPainter extends CustomPainter {
  const _QrPainter(this.data);
  final String data;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = Colors.black;
    for (final e in Barcode.qrCode().make(data, width: size.width, height: size.height)) {
      if (e is BarcodeBar && e.black) {
        canvas.drawRect(Rect.fromLTWH(e.left, e.top, e.width, e.height), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter old) => old.data != data;
}
