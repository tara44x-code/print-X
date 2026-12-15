import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_state.dart';
import '../models/job_settings.dart';
import '../services/print_service.dart';
import '../services/sources.dart';
import '../theme/neon_theme.dart';
import '../widgets/illustrations.dart';
import '../widgets/neon.dart';
import 'documents_screen.dart';
import 'print_flow.dart';
import 'scan_screen.dart';
import 'passport_screen.dart';
import 'pickers.dart';
import 'print_setup_screen.dart';
import 'printers_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  Future<void> _addFiles(BuildContext context) async {
    final state = AppScope.of(context);
    try {
      final files = await pickDocuments();
      if (files.isEmpty) return;
      final err = await state.addFiles(files);
      if (!context.mounted) return;
      if (err != null) showNeonSnack(context, err, error: true);
      if (state.sources.isNotEmpty) _openSetup(context);
    } catch (e) {
      if (context.mounted) showNeonSnack(context, 'تعذر اختيار الملفات', error: true);
    }
  }

  Future<void> _camera(BuildContext context) async {
    final state = AppScope.of(context);
    try {
      final photo = await takePhoto();
      if (photo == null) return;
      await state.addFiles([photo]);
      if (context.mounted && state.sources.isNotEmpty) _openSetup(context);
    } catch (e) {
      if (context.mounted) showNeonSnack(context, 'تعذر فتح الكاميرا', error: true);
    }
  }

  /// نسخ سريع: سكنر ثم طباعة مباشرة على A4 مثل ماكينة الاستنساخ.
  Future<void> _quickCopy(BuildContext context) async {
    final state = AppScope.of(context);
    final r = await captureAndScan(context,
        target: const ScanTarget.document(key: 'quick'), title: 'نسخ سريع');
    if (r == null || !context.mounted) return;
    final page = SourceLoader.prepared('copy', r.jpeg, r.w * 25.4 / 200, r.h * 25.4 / 200);
    await runPrintJob(
      context,
      service: PrintService([page],
          JobSettings(paper: state.settings.paper, margin: MarginMode.narrow, highQuality: true)),
      target: state.target,
      jobName: 'Quick copy',
    );
  }

  void _openSetup(BuildContext context) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => const PrintSetupScreen()));
  }

  void _go(BuildContext context, Widget screen) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final t = NeonScope.of(context);
    final p = t.palette;
    final width = MediaQuery.sizeOf(context).width;
    final cols = width > 700 ? 3 : 2;

    final actions = <(Art, String, String, VoidCallback)>[
      (Art.files, 'ملفات وصور', 'PDF • JPG • PNG', () => _addFiles(context)),
      (Art.documents, 'المستمسكات', 'وطنية • عسكرية • تموينية',
          () => _go(context, const DocumentsScreen())),
      (Art.scan, 'الكتب الرسمية', 'سكنر • ختم ملون',
          () => _go(context, const DocumentsScreen(initialTab: 1))),
      (Art.copy, 'نسخ سريع', 'صوّر واطبع مثل الاستنساخ', () => _quickCopy(context)),
      (Art.photos, 'صور شخصية', '3×4 • 4×6 وغيرها', () => _go(context, const PassportScreen())),
      (Art.printer, 'الطابعات', 'واي فاي • USB • الراوتر',
          () => _go(context, const PrintersScreen())),
      if (hasCamera)
        (Art.photo, 'صوّر واطبع', 'صورة عادية بدون سكنر', () => _camera(context)),
      (Art.themes, 'الثيمات والإعدادات', 'ألوان وثيمات وتحديثات',
          () => _go(context, const SettingsScreen())),
    ];

    return Scaffold(
      body: NeonBackground(
        child: SafeArea(
          child: Stack(
            children: [
              CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 26, 20, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Image.asset('assets/icon/printer_anim.webp',
                                  width: 104, gaplessPlayback: true,
                                  errorBuilder: (_, __, ___) => Image.asset(
                                      'assets/icon/app_logo.png', width: 64, height: 64)),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const FittedBox(child: GlowText('Print-X', size: 30)),
                                    Text('اطبع أي شي، بأي حجم، بضغطة',
                                        style: TextStyle(color: p.muted)),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 18),
                          _TargetChip(state: state),
                        ],
                      ),
                    ),
                  ),
                  if (state.sources.isNotEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
                        child: NeonCard(
                          selected: true,
                          onTap: () => _openSetup(context),
                          child: Row(
                            children: [
                              Icon(Icons.collections_rounded, color: p.primary),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text('عندك ${state.sources.length} صفحة جاهزة للطباعة',
                                    style: const TextStyle(fontWeight: FontWeight.w700)),
                              ),
                              TextButton(
                                onPressed: state.clear,
                                child: const Text('مسح'),
                              ),
                              Icon(Icons.arrow_forward_ios_rounded, size: 16, color: p.primary),
                            ],
                          ),
                        ),
                      ),
                    ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                    sliver: SliverGrid.count(
                      crossAxisCount: cols,
                      mainAxisSpacing: 14,
                      crossAxisSpacing: 14,
                      childAspectRatio: width < 360 ? 0.8 : (width > 900 ? 1.25 : 0.92),
                      children: [
                        for (final a in actions) _FlatTile(art: a.$1, title: a.$2, subtitle: a.$3, onTap: a.$4),
                      ],
                    ),
                  ),
                  const SliverToBoxAdapter(child: SizedBox(height: 24)),
                ],
              ),
              if (state.loading)
                Positioned.fill(
                  child: ColoredBox(
                    color: p.background.withValues(alpha: 0.75),
                    child: Center(
                      child: NeonCard(
                        selected: true,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircularProgressIndicator(color: p.primary),
                            const SizedBox(height: 14),
                            Text(state.loadingText ?? 'جاري التحميل...'),
                          ],
                        ),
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
}

class _TargetChip extends StatelessWidget {
  const _TargetChip({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final p = NeonScope.of(context).palette;
    final target = state.target;
    final icon = switch (target) {
      SystemTarget() => Icons.settings_suggest_rounded,
      InstalledPrinterTarget() => Icons.usb_rounded,
      NetworkTarget() => Icons.wifi_rounded,
    };
    return NeonCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      onTap: () => Navigator.push(
          context, MaterialPageRoute(builder: (_) => const PrintersScreen())),
      child: Row(
        children: [
          Icon(icon, color: p.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('الطابعة الحالية', style: TextStyle(color: p.muted, fontSize: 12)),
                Text(target.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ],
            ),
          ),
          Text('تغيير', style: TextStyle(color: p.primary, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}


/// رابط المطوّر (يفتح عند الضغط على الشعار).
const kDeveloperUrl = 'https://github.com/tara44x-code/print-X';

/// شعار المطوّر المتحرك (يتكرر) — يفتح رابط المطوّر عند الضغط.
class DeveloperBadge extends StatelessWidget {
  const DeveloperBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final p = NeonScope.of(context).palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
      child: Column(
        children: [
          Text('تطوير', style: TextStyle(color: p.muted, fontSize: 12)),
          const SizedBox(height: 4),
          Tooltip(
            message: kDeveloperUrl,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => launchUrl(Uri.parse(kDeveloperUrl),
                  mode: LaunchMode.externalApplication),
              child: Image.asset(
                'assets/dev/developer.webp',
                width: 240,
                gaplessPlayback: true,
                errorBuilder: (_, __, ___) => const SizedBox(height: 40),
              ),
            ),
          ),
        ],
      ),
    );
  }
}


/// مربع مسطح بدون توهج (خفيف وقت التمرير) مثل التصميم المرفق.
class _FlatTile extends StatelessWidget {
  const _FlatTile({
    required this.art,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final Art art;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = NeonScope.of(context).palette;
    final radius = BorderRadius.circular(24);
    return Material(
      color: p.dark ? Color.lerp(p.surface, Colors.white, 0.03) : p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: p.text.withValues(alpha: p.dark ? 0.07 : 0.10)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        splashColor: p.primary.withValues(alpha: 0.12),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 14, 10, 14),
          child: Column(
            children: [
              Expanded(child: NeonArt(art)),
              const SizedBox(height: 8),
              Text(title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              const SizedBox(height: 2),
              Text(subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: p.muted, fontSize: 11.5)),
            ],
          ),
        ),
      ),
    );
  }
}
