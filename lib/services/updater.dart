import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import '../platform.dart';

/// التحديث أونلاين من إصدارات GitHub.
class UpdateInfo {
  UpdateInfo({
    required this.build,
    required this.tag,
    required this.notes,
    required this.pageUrl,
    this.apkUrl,
    this.windowsUrl,
  });

  final int build;
  final String tag;
  final String notes;
  final String pageUrl;
  final String? apkUrl;
  final String? windowsUrl;

  String? get assetUrl => isAndroid ? apkUrl : (isWindows ? windowsUrl : null);
}

class Updater {
  static const repo = 'tara44x-code/print-X';

  /// رقم البناء الحالي (يحطه GitHub Actions وقت البناء).
  static const currentBuild = int.fromEnvironment('APP_BUILD');

  static String get currentVersion =>
      currentBuild == 0 ? 'تطوير' : 'v1.0.$currentBuild';

  /// يرجع رقم البناء من اسم الإصدار، مثل v1.0.14 ← 14.
  static int? buildFromTag(String tag) {
    final m = RegExp(r'(\d+)\s*$').firstMatch(tag);
    return m == null ? null : int.tryParse(m.group(1)!);
  }

  static UpdateInfo? parseRelease(Map<String, dynamic> j) {
    final tag = j['tag_name'] as String? ?? '';
    final build = buildFromTag(tag);
    if (build == null) return null;
    String? apk, win;
    for (final a in (j['assets'] as List? ?? const [])) {
      final name = (a['name'] as String? ?? '').toLowerCase();
      final url = a['browser_download_url'] as String?;
      if (name.endsWith('.apk')) apk = url;
      if (name.endsWith('.zip') && name.contains('windows')) win = url;
    }
    return UpdateInfo(
      build: build,
      tag: tag,
      notes: (j['body'] as String? ?? '').trim(),
      pageUrl: j['html_url'] as String? ?? 'https://github.com/$repo/releases',
      apkUrl: apk,
      windowsUrl: win,
    );
  }

  /// يتحقق من وجود إصدار أحدث. يرجع null إذا التطبيق محدّث أو ماكو إنترنت.
  static Future<UpdateInfo?> check({bool force = false}) async {
    if (isWeb) return null; // نسخة الويب دائماً آخر نسخة
    if (currentBuild == 0 && !force) return null;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client
          .getUrl(Uri.parse('https://api.github.com/repos/$repo/releases/latest'));
      req.headers.set('Accept', 'application/vnd.github+json');
      req.headers.set('User-Agent', 'Print-X');
      final res = await req.close().timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) return null;
      final body = await res.transform(utf8.decoder).join();
      final info = parseRelease(jsonDecode(body) as Map<String, dynamic>);
      if (info == null || info.assetUrl == null) return null;
      return info.build > currentBuild ? info : null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// تنزيل ملف التحديث مع نسبة التقدم.
  static Future<File> download(String url, void Function(double p) onProgress) async {
    final dir = await getTemporaryDirectory();
    final name = isAndroid ? 'Print-X-update.apk' : 'Print-X-update.zip';
    final file = File('${dir.path}${Platform.pathSeparator}$name');
    final client = HttpClient();
    try {
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set('User-Agent', 'Print-X');
      final res = await req.close();
      if (res.statusCode != 200) {
        throw HttpException('فشل التنزيل (${res.statusCode})');
      }
      final total = res.contentLength;
      var got = 0;
      final sink = file.openWrite();
      await for (final chunk in res) {
        sink.add(chunk);
        got += chunk.length;
        if (total > 0) onProgress(got / total);
      }
      await sink.close();
      return file;
    } finally {
      client.close(force: true);
    }
  }

  /// أندرويد: يفتح شاشة تثبيت التحديث.
  static Future<String?> installAndroid(File apk) async {
    final r = await OpenFilex.open(apk.path, type: 'application/vnd.android.package-archive');
    return r.type == ResultType.done ? null : r.message;
  }

  /// ويندوز: يفك الضغط، ويستبدل الملفات بعد إغلاق التطبيق، ويعيد تشغيله.
  static Future<void> installWindows(File zip) async {
    final tmp = await getTemporaryDirectory();
    final out = Directory('${tmp.path}\\printx_update');
    if (out.existsSync()) out.deleteSync(recursive: true);
    out.createSync(recursive: true);
    await extractFileToDisk(zip.path, out.path);

    final exe = Platform.resolvedExecutable;
    final installDir = File(exe).parent.path;
    final exeName = exe.split('\\').last;
    final bat = File('${tmp.path}\\printx_update.bat');
    await bat.writeAsString([
      '@echo off',
      'timeout /t 2 /nobreak >nul',
      ':wait',
      'tasklist /fi "imagename eq $exeName" | find /i "$exeName" >nul && (timeout /t 1 >nul & goto wait)',
      'robocopy "${out.path}" "$installDir" /E /NFL /NDL /NJH /NJS /NP >nul',
      'start "" "$installDir\\$exeName"',
    ].join('\r\n'));
    await Process.start('cmd', ['/c', bat.path],
        mode: ProcessStartMode.detached, runInShell: true);
    exit(0);
  }
}
