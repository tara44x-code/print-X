import 'package:flutter/foundation.dart';

/// فحص المنصة بشكل آمن على الويب كمان (dart:io Platform يرمي خطأ بالمتصفح).
bool get isWeb => kIsWeb;
bool get isAndroid => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
bool get isIOS => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
bool get isWindows => !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
bool get isDesktop =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.linux);

/// رابط نسخة الويب (GitHub Pages).
const kWebAppUrl = 'https://tara44x-code.github.io/print-X/';
