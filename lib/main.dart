import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:google_fonts/google_fonts.dart';

import 'app_state.dart';
import 'screens/home_screen.dart';
import 'screens/print_setup_screen.dart';
import 'screens/update_dialog.dart';
import 'theme/neon_theme.dart';
import 'platform.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = true;
  final theme = ThemeController();
  final state = AppState();
  await Future.wait([theme.load(), state.init()]);
  runApp(PrintXApp(theme: theme, state: state));
}

class PrintXApp extends StatefulWidget {
  const PrintXApp({super.key, required this.theme, required this.state});

  final ThemeController theme;
  final AppState state;

  @override
  State<PrintXApp> createState() => _PrintXAppState();
}

class _PrintXAppState extends State<PrintXApp> {
  final _navKey = GlobalKey<NavigatorState>();
  StreamSubscription<List<SharedMediaFile>>? _shareSub;

  ThemeController get theme => widget.theme;
  AppState get state => widget.state;

  @override
  void initState() {
    super.initState();
    // التحقق من التحديثات بعد فتح التطبيق.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Future<void>.delayed(const Duration(seconds: 2));
      final ctx = _navKey.currentContext;
      if (ctx != null && ctx.mounted) await checkForUpdates(ctx);
    });
    if (isAndroid) {
      // ملفات مشاركة من الواتساب وغيره.
      try {
        _shareSub = ReceiveSharingIntent.instance.getMediaStream().listen(_onShared);
        ReceiveSharingIntent.instance.getInitialMedia().then((files) {
          _onShared(files);
          ReceiveSharingIntent.instance.reset();
        });
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    _shareSub?.cancel();
    super.dispose();
  }

  Future<void> _onShared(List<SharedMediaFile> files) async {
    final list = <({String name, Uint8List bytes})>[];
    for (final f in files) {
      try {
        final file = File(f.path);
        if (await file.exists()) {
          list.add((name: f.path.split('/').last, bytes: await file.readAsBytes()));
        }
      } catch (_) {}
    }
    if (list.isEmpty) return;
    await state.addFiles(list);
    if (state.sources.isEmpty) return;
    _navKey.currentState?.push(
        MaterialPageRoute(builder: (_) => const PrintSetupScreen()));
  }

  @override
  Widget build(BuildContext context) {
    return NeonScope(
      controller: theme,
      child: AppScope(
        state: state,
        child: ListenableBuilder(
          listenable: theme,
          builder: (context, _) => MaterialApp(
            navigatorKey: _navKey,
            title: 'Print-X',
            debugShowCheckedModeBanner: false,
            theme: theme.theme,
            locale: const Locale('ar'),
            supportedLocales: const [Locale('ar'), Locale('en')],
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: const HomeScreen(),
          ),
        ),
      ),
    );
  }
}
