import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../app_state.dart';
import '../models/job_settings.dart';
import '../services/discovery.dart';
import '../services/ipp.dart';
import '../services/print_service.dart';
import '../theme/neon_theme.dart';
import '../widgets/neon.dart';
import '../platform.dart';

class PrintersScreen extends StatefulWidget {
  const PrintersScreen({super.key});

  @override
  State<PrintersScreen> createState() => _PrintersScreenState();
}

class _PrintersScreenState extends State<PrintersScreen> {
  List<Printer> _installed = [];
  List<NetPrinter> _found = [];
  bool _scanning = false;
  bool _loadingInstalled = false;
  bool _scannedOnce = false;

  @override
  void initState() {
    super.initState();
    if (PrintService.canListPrinters) _loadInstalled();
    if (!isWeb) _scan();
  }

  Future<void> _loadInstalled() async {
    setState(() => _loadingInstalled = true);
    try {
      final list = await Printing.listPrinters();
      if (mounted) setState(() => _installed = list);
    } catch (_) {}
    if (mounted) setState(() => _loadingInstalled = false);
  }

  Future<void> _scan() async {
    setState(() => _scanning = true);
    try {
      final list = await PrinterDiscovery().scan();
      if (mounted) setState(() => _found = list);
    } catch (_) {}
    if (mounted) {
      setState(() {
        _scanning = false;
        _scannedOnce = true;
      });
    }
  }

  Future<void> _addManual() async {
    final ctrl = TextEditingController();
    final ip = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إضافة طابعة بعنوان IP'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('تلگه بإعدادات الطابعة أو بصفحة الراوتر، مثل 192.168.1.50',
                style: TextStyle(fontSize: 13)),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              autofocus: true,
              textDirection: TextDirection.ltr,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(hintText: '192.168.1.50'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
              child: const Text('فحص وإضافة')),
        ],
      ),
    );
    if (ip == null || ip.isEmpty || !mounted) return;
    final host = ip.split(':').first;
    final port = ip.contains(':') ? int.tryParse(ip.split(':').last) ?? 631 : 631;
    if (InternetAddress.tryParse(host) == null) {
      showNeonSnack(context, 'العنوان غير صحيح', error: true);
      return;
    }
    // نجرب أشهر المسارات لـ IPP.
    for (final path in ['ipp/print', 'ipp', 'ipp/printer', 'printers/printer']) {
      final np = NetPrinter.manual(host, port: port, path: path);
      try {
        final caps = await IppClient(np.uri, timeout: const Duration(seconds: 6))
            .getCapabilities();
        final named = NetPrinter(
            name: caps.name, host: host, port: port, resourcePath: path);
        if (!mounted) return;
        await AppScope.of(context).setTarget(NetworkTarget(named));
        showNeonSnack(context, 'تمت إضافة ${caps.name} ✨');
        setState(() {});
        return;
      } catch (_) {}
    }
    if (mounted) {
      showNeonSnack(context, 'ما گدرت أوصل للطابعة على $host. تأكد إنها شغالة وبنفس الشبكة.',
          error: true);
    }
  }

  Future<void> _details(NetPrinter printer) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: NeonScope.of(context).palette.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => _PrinterDetails(printer: printer),
    );
    if (mounted) setState(() {});
  }

  Future<void> _testPage() async {
    final state = AppScope.of(context);
    try {
      final pdf = await buildTestPage(state.settings.paper);
      final ok = await PrintService.send(pdf, state.target, state.settings,
          jobName: 'Print-X test', singleSided: true);
      if (ok && mounted) showNeonSnack(context, 'تم إرسال صفحة الاختبار');
    } catch (e) {
      if (mounted) showNeonSnack(context, e.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final p = NeonScope.of(context).palette;
    final target = state.target;

    final saved = state.savedPrinters
        .where((s) => !_found.any((f) => f.host == s.host))
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('الطابعات'),
        actions: [
          IconButton(
            tooltip: 'صفحة اختبار',
            onPressed: _testPage,
            icon: const Icon(Icons.fact_check_outlined),
          ),
        ],
      ),
      body: NeonBackground(
        child: SafeArea(
          child: RefreshIndicator(
            color: p.primary,
            onRefresh: () async {
              await Future.wait([
                if (!isWeb) _scan(),
                if (PrintService.canListPrinters) _loadInstalled(),
              ]);
            },
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _TargetTile(
                  icon: Icons.settings_suggest_rounded,
                  title: 'نافذة طباعة النظام',
                  subtitle: isWeb
                      ? 'نافذة طباعة المتصفح (AirPrint بالآيباد)'
                      : isAndroid
                      ? 'تكتشف طابعات الواي فاي تلقائياً، وبيها خيار الوجهين والحجم والنسخ'
                      : 'نافذة ويندوز الكاملة: كل الطابعات وكل الخيارات',
                  selected: target is SystemTarget,
                  onTap: () => state.setTarget(const SystemTarget()),
                ),
                if (PrintService.canListPrinters) ...[
                  const SizedBox(height: 22),
                  _Header(
                    title: 'الطابعات المعرّفة على الكمبيوتر',
                    subtitle: 'USB والشبكة • طباعة مباشرة بدون نافذة',
                    busy: _loadingInstalled,
                    onRefresh: _loadInstalled,
                  ),
                  if (_installed.isEmpty && !_loadingInstalled)
                    const _Empty('ما لگيت طابعات معرّفة. عرّف الطابعة من إعدادات ويندوز أولاً.'),
                  for (final pr in _installed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _TargetTile(
                        icon: pr.name.toLowerCase().contains('usb')
                            ? Icons.usb_rounded
                            : Icons.print_rounded,
                        title: pr.name,
                        subtitle: [
                          if (pr.isDefault) 'الافتراضية',
                          if (!pr.isAvailable) 'غير متصلة',
                          if (pr.model != null && pr.model!.isNotEmpty) pr.model!,
                        ].join(' • '),
                        selected: target is InstalledPrinterTarget &&
                            target.printer.name == pr.name,
                        onTap: () => state.setTarget(InstalledPrinterTarget(pr)),
                      ),
                    ),
                ],
                if (!isWeb) ...[
                const SizedBox(height: 22),
                _Header(
                  title: 'طابعات الشبكة (عن طريق الراوتر)',
                  subtitle: 'طباعة مباشرة عبر IPP، بدون تعريفات',
                  busy: _scanning,
                  onRefresh: _scan,
                ),
                if (_found.isEmpty && saved.isEmpty && _scannedOnce && !_scanning)
                  const _Empty(
                      'ما انكشفت طابعات. تأكد إن الطابعة والجهاز على نفس الواي فاي، أو أضفها بالـ IP.'),
                for (final np in [..._found, ...saved])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _TargetTile(
                      icon: np.canPrintDirect ? Icons.wifi_rounded : Icons.wifi_off_rounded,
                      title: np.name,
                      subtitle: [
                        np.host,
                        if (np.model.isNotEmpty) np.model,
                        if (np.advertisesDuplex == true) 'تدعم الوجهين',
                        if (!np.canPrintDirect) 'استخدم نافذة النظام لهاي الطابعة',
                        if (!_found.contains(np)) 'محفوظة',
                      ].join(' • '),
                      selected:
                          target is NetworkTarget && target.printer.key == np.key,
                      onTap: np.canPrintDirect ? () => _details(np) : null,
                    ),
                  ),
                const SizedBox(height: 8),
                NeonButton(
                  label: 'إضافة طابعة بعنوان IP',
                  icon: Icons.add_link_rounded,
                  outlined: true,
                  onPressed: _addManual,
                ),
                ],
                const SizedBox(height: 20),
                Text(
                  isWeb
                      ? 'نسخة الويب تطبع عن طريق نافذة طباعة المتصفح. بالآيباد والآيفون اختار الطابعة من AirPrint.'
                      : isAndroid
                      ? 'ملاحظة: للطباعة بـ USB على الموبايل، اربط الطابعة بكيبل OTG واختار "نافذة طباعة النظام". لازم يكون مثبت عندك خدمة طباعة تدعم طابعتك (مثل Mopria أو تطبيق الشركة).'
                      : 'ملاحظة: طابعات USB تظهر بالقائمة الأولى بعد تعريفها بويندوز.',
                  style: TextStyle(color: p.muted, fontSize: 12, height: 1.6),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PrinterDetails extends StatefulWidget {
  const _PrinterDetails({required this.printer});
  final NetPrinter printer;

  @override
  State<_PrinterDetails> createState() => _PrinterDetailsState();
}

class _PrinterDetailsState extends State<_PrinterDetails> {
  PrinterCapabilities? _caps;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final c = await IppClient(widget.printer.uri).getCapabilities();
      if (mounted) setState(() => _caps = c);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = NeonScope.of(context).palette;
    final c = _caps;
    String yn(bool v) => v ? 'نعم ✓' : 'لا';
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.printer.name,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
            Text(widget.printer.uri.toString(),
                textDirection: TextDirection.ltr,
                style: TextStyle(color: p.muted, fontSize: 12)),
            const SizedBox(height: 16),
            if (c == null && _error == null)
              Center(child: CircularProgressIndicator(color: p.primary)),
            if (_error != null)
              Text('ما گدرت أقرا معلومات الطابعة: $_error\nممكن تبقى تطبع، جرّب.',
                  style: const TextStyle(color: Colors.redAccent)),
            if (c != null) ...[
              _row('الموديل', c.name),
              _row('الحالة', c.stateText),
              _row('طباعة PDF مباشرة', yn(c.supportsPdf || c.supportsJpeg)),
              _row('الطباعة على الوجهين', yn(c.supportsDuplex)),
              _row('ملونة', yn(c.supportsColor)),
              for (var i = 0; i < c.markerNames.length && i < c.markerLevels.length; i++)
                _ink(c.markerNames[i], c.markerLevels[i], p),
            ],
            const SizedBox(height: 18),
            NeonButton(
              label: 'استخدم هاي الطابعة',
              icon: Icons.check_rounded,
              onPressed: () async {
                await AppScope.of(context).setTarget(NetworkTarget(widget.printer));
                if (context.mounted) Navigator.pop(context);
              },
            ),
            if (AppScope.of(context)
                .savedPrinters
                .any((e) => e.key == widget.printer.key))
              Center(
                child: TextButton(
                  onPressed: () async {
                    await AppScope.of(context).forgetPrinter(widget.printer);
                    if (context.mounted) Navigator.pop(context);
                  },
                  child: const Text('حذف من المحفوظة'),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _row(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(child: Text(k)),
            Text(v, style: const TextStyle(fontWeight: FontWeight.w800)),
          ],
        ),
      );

  Widget _ink(String name, int level, NeonPalette p) {
    final v = level < 0 ? null : (level / 100).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          SizedBox(width: 110, child: Text(name, overflow: TextOverflow.ellipsis)),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: v,
                minHeight: 10,
                color: p.primary,
                backgroundColor: p.primary.withValues(alpha: 0.15),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(v == null ? '?' : '$level%'),
        ],
      ),
    );
  }
}

class _TargetTile extends StatelessWidget {
  const _TargetTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = NeonScope.of(context).palette;
    return NeonCard(
      selected: selected,
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Icon(icon, color: selected ? p.primary : p.muted, size: 28),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w800)),
                if (subtitle.isNotEmpty)
                  Text(subtitle, style: TextStyle(color: p.muted, fontSize: 12)),
              ],
            ),
          ),
          if (selected) Icon(Icons.check_circle_rounded, color: p.primary),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.title,
    required this.subtitle,
    required this.busy,
    required this.onRefresh,
  });

  final String title;
  final String subtitle;
  final bool busy;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final p = NeonScope.of(context).palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                Text(subtitle, style: TextStyle(color: p.muted, fontSize: 12)),
              ],
            ),
          ),
          busy
              ? SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.5, color: p.primary))
              : IconButton(
                  onPressed: onRefresh,
                  icon: Icon(Icons.radar_rounded, color: p.primary),
                  tooltip: 'بحث',
                ),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final p = NeonScope.of(context).palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(text, style: TextStyle(color: p.muted, fontSize: 13)),
    );
  }
}

/// صفحة اختبار: ألوان، تدرج رمادي، وأسهم الاتجاه.
Future<Uint8List> buildTestPage(PaperSize paper) async {
  final doc = pw.Document();
  doc.addPage(pw.Page(
    pageFormat: paper.format.copyWith(
        marginLeft: 36, marginRight: 36, marginTop: 36, marginBottom: 36),
    build: (_) => pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.center,
      children: [
        pw.Text('Print-X', style: const pw.TextStyle(fontSize: 40, fontWeight: pw.FontWeight.bold)),
        pw.Text('Test page  -  ${paper.label}', style: const pw.TextStyle(fontSize: 16)),
        pw.SizedBox(height: 24),
        pw.Row(
          children: [
            for (final c in [
              PdfColors.cyan,
              PdfColors.pink,
              PdfColors.yellow,
              PdfColors.black,
              PdfColors.red,
              PdfColors.green,
              PdfColors.blue,
            ])
              pw.Expanded(child: pw.Container(height: 50, color: c)),
          ],
        ),
        pw.SizedBox(height: 12),
        pw.Row(
          children: [
            for (var i = 0; i <= 10; i++)
              pw.Expanded(
                  child: pw.Container(height: 30, color: PdfColor(i / 10, i / 10, i / 10))),
          ],
        ),
        pw.Spacer(),
        pw.Text('TOP', style: const pw.TextStyle(fontSize: 60, fontWeight: pw.FontWeight.bold)),
        pw.Text('If you can read this, printing works.',
            style: const pw.TextStyle(fontSize: 14)),
        pw.Spacer(),
      ],
    ),
  ));
  return doc.save();
}
