import 'package:flutter/material.dart';

import '../app_state.dart';
import '../models/job_settings.dart';
import '../theme/neon_theme.dart';
import '../widgets/neon.dart';
import '../widgets/web_app_card.dart';
import '../platform.dart';
import 'home_screen.dart';
import 'update_dialog.dart';
import '../services/updater.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = NeonScope.of(context);
    final state = AppScope.of(context);
    final p = t.palette;
    final s = state.settings;
    final width = MediaQuery.sizeOf(context).width;

    return Scaffold(
      appBar: AppBar(title: const Text('الثيمات والإعدادات')),
      body: NeonBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const SectionLabel('الثيم', icon: Icons.palette_rounded),
              GridView.count(
                crossAxisCount: width > 700 ? 3 : 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 1.5,
                children: [
                  for (final pal in NeonPalette.all)
                    _ThemeCard(
                      palette: pal,
                      selected: pal.id == p.id,
                      glow: t.glow,
                      onTap: () => t.setPalette(pal),
                    ),
                ],
              ),
              const SizedBox(height: 20),
              NeonCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SectionLabel('شدة التوهج: ${(t.glow * 100).round()}%',
                        icon: Icons.flare_rounded),
                    Slider(value: t.glow, onChanged: t.setGlow),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              NeonCard(
                color: p.secondary,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SectionLabel('الإعدادات الافتراضية للطباعة',
                        icon: Icons.tune_rounded),
                    Text('الورق الافتراضي', style: TextStyle(color: p.muted)),
                    const SizedBox(height: 8),
                    NeonSegmented<PaperSize>(
                      values: PaperSize.all,
                      selected: s.paper,
                      labelOf: (v) => v.label,
                      onChanged: (v) => state.update((x) => x.paper = v),
                    ),
                    const SizedBox(height: 14),
                    Text('الاحتواء الافتراضي', style: TextStyle(color: p.muted)),
                    const SizedBox(height: 8),
                    NeonSegmented<FitMode>(
                      values: FitMode.values,
                      selected: s.fit,
                      labelOf: (v) => v.label,
                      onChanged: (v) => state.update((x) => x.fit = v),
                    ),
                    const SizedBox(height: 14),
                    Text('الهوامش', style: TextStyle(color: p.muted)),
                    const SizedBox(height: 8),
                    NeonSegmented<MarginMode>(
                      values: MarginMode.values,
                      selected: s.margin,
                      labelOf: (v) => v.label,
                      onChanged: (v) => state.update((x) => x.margin = v),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              const WebAppCard(),
              const SizedBox(height: 16),
              if (!isWeb) ...[
                NeonButton(
                  label: 'التحقق من التحديثات',
                  icon: Icons.system_update_rounded,
                  outlined: true,
                  onPressed: () => checkForUpdates(context, manual: true),
                ),
                const SizedBox(height: 16),
              ],
              const DeveloperBadge(),
              Center(
                child: Text('Print-X ${Updater.currentVersion}',
                    textDirection: TextDirection.ltr,
                    style: TextStyle(color: p.muted, fontSize: 12)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ThemeCard extends StatelessWidget {
  const _ThemeCard({
    required this.palette,
    required this.selected,
    required this.glow,
    required this.onTap,
  });

  final NeonPalette palette;
  final bool selected;
  final double glow;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pal = palette;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: pal.background,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
              color: selected ? pal.primary : pal.primary.withValues(alpha: 0.3),
              width: selected ? 2 : 1),
          boxShadow: selected ? neonGlow(pal.primary, glow, spread: 0.6) : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                for (final c in [pal.primary, pal.secondary])
                  Container(
                    width: 22,
                    height: 22,
                    margin: const EdgeInsetsDirectional.only(end: 6),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: c,
                      boxShadow: neonGlow(c, glow * 0.6, spread: 0.3),
                    ),
                  ),
                const Spacer(),
                if (selected) Icon(Icons.check_circle_rounded, color: pal.primary),
              ],
            ),
            Text(pal.name,
                style: TextStyle(
                    color: pal.text, fontWeight: FontWeight.w900, fontSize: 17)),
          ],
        ),
      ),
    );
  }
}
