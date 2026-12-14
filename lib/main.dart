import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:google_fonts/google_fonts.dart';

import 'app_state.dart';
import 'screens/home_screen.dart';
import 'theme/neon_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = true;
  final theme = ThemeController();
  final state = AppState();
  await Future.wait([theme.load(), state.init()]);
  runApp(PrintXApp(theme: theme, state: state));
}

class PrintXApp extends StatelessWidget {
  const PrintXApp({super.key, required this.theme, required this.state});

  final ThemeController theme;
  final AppState state;

  @override
  Widget build(BuildContext context) {
    return NeonScope(
      controller: theme,
      child: AppScope(
        state: state,
        child: ListenableBuilder(
          listenable: theme,
          builder: (context, _) => MaterialApp(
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
