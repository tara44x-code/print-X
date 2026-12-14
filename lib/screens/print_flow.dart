import 'package:flutter/material.dart';

import '../models/job_settings.dart';
import '../services/layout_engine.dart';
import '../services/print_service.dart';
import '../theme/neon_theme.dart';
import '../widgets/neon.dart';

/// يدير عملية الطباعة كاملة مع نافذة تقدم، والوجهين اليدوي، والأخطاء.
/// [customSheets]: أوراق جاهزة (مثل البطاقة الوطنية) بدل الترتيب التلقائي.
Future<bool> runPrintJob(
  BuildContext context, {
  required PrintService service,
  required PrintTarget target,
  List<Sheet?>? customSheets,
  String jobName = 'Print-X',
}) async {
  final s = service.settings;
  final progress = ValueNotifier<double>(0);
  final status = ValueNotifier<String>('جاري تجهيز الصفحات...');

  if (s.duplex == DuplexMode.printer && target is! NetworkTarget) {
    final go = await _confirm(
      context,
      title: 'الطباعة على الوجهين',
      message: target is SystemTarget
          ? 'بنافذة الطباعة اللي راح تنفتح، فعّل خيار "الطباعة على الوجهين" (Two-sided).\n\nإذا ما موجود، طابعتك ما تدعمه؛ اختار "وجهين (يدوي)".'
          : 'الطباعة المباشرة على طابعة الكمبيوتر تستخدم إعدادات الطابعة الافتراضية.\n\nللتحكم بالوجهين اختار "نافذة طباعة النظام" أو "وجهين (يدوي)".',
      ok: 'متابعة',
    );
    if (!go) return false;
  }

  _showProgress(context, progress, status);
  var closed = false;
  void closeProgress() {
    if (!closed) {
      closed = true;
      Navigator.of(context, rootNavigator: true).pop();
    }
  }

  try {
    PreparedJob job;
    if (customSheets != null) {
      final all = expandCopies(customSheets.whereType<Sheet>().toList(), s.copies);
      final pdf = await service.buildPdf(all, onProgress: (p) => progress.value = p);
      job = PreparedJob(sheetCount: all.length, single: pdf);
    } else {
      job = await service.prepare(target, onProgress: (p) => progress.value = p);
    }

    if (!job.isManualDuplex) {
      status.value = 'جاري الإرسال للطابعة...';
      progress.value = 1;
      closeProgress();
      final ok = await PrintService.send(job.single!, target, s,
          jobName: jobName, copiesAttr: job.copiesAttr);
      if (context.mounted && ok) {
        showNeonSnack(context, 'تم إرسال ${job.sheetCount} صفحة للطباعة ✨');
      }
      return ok;
    }

    // الطباعة اليدوية على الوجهين: دفعتين.
    closeProgress();
    final ok1 = await PrintService.send(job.firstPass!, target, s,
        jobName: '$jobName (الوجه الأول)', singleSided: true);
    if (!ok1 || !context.mounted) return false;

    final go = await _confirm(
      context,
      title: 'اقلب الورق 🔄',
      message: '1. انتظر لين تخلص الطباعة الأولى.\n'
          '2. اخذ الأوراق المطبوعة بدون ما تغير ترتيبها.\n'
          '3. ارجعها لدرج الورق بحيث ينطبع على وجهها الفارغ.\n\n'
          'إذا طلع الظهر مقلوب أو بترتيب غلط، غيّر خيار "عكس ترتيب الوجه الثاني" أو "تدوير الظهر" وجرب مرة ثانية.',
      ok: 'اطبع الوجه الثاني',
    );
    if (!go || !context.mounted) return false;
    final ok2 = await PrintService.send(job.secondPass!, target, s,
        jobName: '$jobName (الوجه الثاني)', singleSided: true);
    if (context.mounted && ok2) {
      showNeonSnack(context, 'تمت الطباعة على الوجهين ✨');
    }
    return ok2;
  } catch (e) {
    closeProgress();
    if (context.mounted) {
      final msg = e is FormatException ? e.message : e.toString().replaceFirst('Exception: ', '');
      showNeonSnack(context, msg, error: true);
    }
    return false;
  } finally {
    closeProgress();
  }
}

void _showProgress(BuildContext context, ValueNotifier<double> progress,
    ValueNotifier<String> status) {
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) {
      final p = NeonScope.of(ctx).palette;
      return PopScope(
        canPop: false,
        child: AlertDialog(
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ValueListenableBuilder<double>(
                valueListenable: progress,
                builder: (_, v, __) => Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox(
                      width: 84,
                      height: 84,
                      child: CircularProgressIndicator(
                        value: v <= 0 ? null : v,
                        strokeWidth: 6,
                        color: p.primary,
                        backgroundColor: p.primary.withValues(alpha: 0.15),
                      ),
                    ),
                    Text('${(v * 100).round()}%',
                        style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              ValueListenableBuilder<String>(
                valueListenable: status,
                builder: (_, v, __) => Text(v, textAlign: TextAlign.center),
              ),
            ],
          ),
        ),
      );
    },
  );
}

Future<bool> _confirm(BuildContext context,
    {required String title, required String message, required String ok}) async {
  final r = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
      content: Text(message, style: const TextStyle(height: 1.6)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
        SizedBox(
          width: 190,
          child: NeonButton(label: ok, onPressed: () => Navigator.pop(ctx, true)),
        ),
      ],
    ),
  );
  return r ?? false;
}
