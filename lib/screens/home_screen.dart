import 'package:flutter/material.dart';

import '../app_state.dart';
import '../services/print_service.dart';
import '../theme/neon_theme.dart';
import '../widgets/neon.dart';
import 'id_card_screen.dart';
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
    final cols = width > 900 ? 3 : 2;

    final actions = <(IconData, String, String, Color, VoidCallback)>[
      (Icons.upload_file_rounded, 'ملفات وصور', 'PDF • JPG • PNG', p.primary,
          () => _addFiles(context)),
      if (hasCamera)
        (Icons.photo_camera_rounded, 'صوّر واطبع', 'من الكاميرا مباشرة', p.secondary,
            () => _camera(context)),
      (Icons.badge_rounded, 'البطاقة الوطنية', 'وجه وظهر بورقة وحدة', p.secondary,
          () => _go(context, const IdCardScreen())),
      (Icons.portrait_rounded, 'صور شخصية', '3×4 • 4×6 وغيرها', p.primary,
          () => _go(context, const PassportScreen())),
      (Icons.print_rounded, 'الطابعات', 'واي فاي • USB • الراوتر', p.primary,
          () => _go(context, const PrintersScreen())),
      (Icons.palette_rounded, 'الثيمات والإعدادات', 'ألوان نيون وتوهج', p.secondary,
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
                              Container(
                                width: 52,
                                height: 52,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(16),
                                  gradient: LinearGradient(colors: [p.primary, p.secondary]),
                                  boxShadow: neonGlow(p.primary, t.glow, spread: 0.7),
                                ),
                                child: Icon(Icons.print_rounded,
                                    color: p.dark ? Colors.black : Colors.white, size: 30),
                              ),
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
                      childAspectRatio: width < 380 ? 0.82 : 1.05,
                      children: [
                        for (final a in actions)
                          NeonCard(
                            color: a.$4,
                            onTap: a.$5,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: a.$4.withValues(alpha: 0.14),
                                    boxShadow: neonGlow(a.$4, t.glow * 0.5, spread: 0.5),
                                  ),
                                  child: Icon(a.$1, color: a.$4, size: 28),
                                ),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(a.$2,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w800, fontSize: 16)),
                                    const SizedBox(height: 2),
                                    Text(a.$3,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(color: p.muted, fontSize: 12)),
                                  ],
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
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
