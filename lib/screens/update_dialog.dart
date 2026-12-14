import 'dart:io';

import 'package:flutter/material.dart';

import '../services/updater.dart';
import '../theme/neon_theme.dart';
import '../widgets/neon.dart';

/// يتحقق من التحديثات. [manual]: يبين نتيجة حتى لو ماكو تحديث.
Future<void> checkForUpdates(BuildContext context, {bool manual = false}) async {
  final info = await Updater.check(force: manual);
  if (!context.mounted) return;
  if (info == null) {
    if (manual) showNeonSnack(context, 'عندك آخر نسخة (${Updater.currentVersion}) ✨');
    return;
  }
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _UpdateDialog(info: info),
  );
}

class _UpdateDialog extends StatefulWidget {
  const _UpdateDialog({required this.info});
  final UpdateInfo info;

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  double? _progress;
  String? _error;

  Future<void> _update() async {
    final url = widget.info.assetUrl;
    if (url == null) return;
    setState(() {
      _progress = 0;
      _error = null;
    });
    try {
      final file = await Updater.download(url, (p) {
        if (mounted) setState(() => _progress = p);
      });
      if (Platform.isAndroid) {
        final err = await Updater.installAndroid(file);
        if (!mounted) return;
        if (err != null) {
          setState(() {
            _progress = null;
            _error = 'ما گدرت أفتح التثبيت: $err\nاسمح لـ Print-X بتثبيت التطبيقات من الإعدادات.';
          });
        } else {
          Navigator.pop(context);
        }
      } else {
        await Updater.installWindows(file);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _progress = null;
          _error = 'فشل التحديث، تأكد من الإنترنت وجرب مرة ثانية.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = NeonScope.of(context).palette;
    final busy = _progress != null;
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        title: Row(
          children: [
            Icon(Icons.system_update_rounded, color: p.primary),
            const SizedBox(width: 10),
            const Expanded(
                child: Text('تحديث جديد 🎉', style: TextStyle(fontWeight: FontWeight.w900))),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 340, maxWidth: 420),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${Updater.currentVersion} ← ${widget.info.tag}',
                    textDirection: TextDirection.ltr,
                    style: TextStyle(color: p.primary, fontWeight: FontWeight.w800)),
                if (widget.info.notes.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    widget.info.notes.replaceAll(RegExp(r'[#*`]'), '').trim(),
                    style: TextStyle(color: p.muted, height: 1.6, fontSize: 13),
                  ),
                ],
                if (busy) ...[
                  const SizedBox(height: 16),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: _progress == 0 ? null : _progress,
                      minHeight: 10,
                      color: p.primary,
                      backgroundColor: p.primary.withValues(alpha: 0.15),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text('جاري التنزيل ${((_progress ?? 0) * 100).round()}%'),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: const TextStyle(color: Colors.redAccent)),
                ],
              ],
            ),
          ),
        ),
        actions: [
          if (!busy)
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('لاحقاً')),
          SizedBox(
            width: 170,
            child: NeonButton(
              label: 'تحديث الآن',
              icon: Icons.download_rounded,
              busy: busy,
              onPressed: _update,
            ),
          ),
        ],
      ),
    );
  }
}
