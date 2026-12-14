import 'package:flutter_test/flutter_test.dart';
import 'package:print_x/services/updater.dart';

void main() {
  test('build number from tag', () {
    expect(Updater.buildFromTag('v1.0.14'), 14);
    expect(Updater.buildFromTag('v2.3.120'), 120);
    expect(Updater.buildFromTag('latest'), isNull);
  });

  test('parses a GitHub release', () {
    final info = Updater.parseRelease({
      'tag_name': 'v1.0.15',
      'body': '## Print-X\n- جديد',
      'html_url': 'https://github.com/tara44x-code/print-X/releases/tag/v1.0.15',
      'assets': [
        {'name': 'Print-X.apk', 'browser_download_url': 'https://example.com/a.apk'},
        {'name': 'Print-X-windows.zip', 'browser_download_url': 'https://example.com/w.zip'},
      ],
    })!;
    expect(info.build, 15);
    expect(info.apkUrl, 'https://example.com/a.apk');
    expect(info.windowsUrl, 'https://example.com/w.zip');
    expect(info.notes, contains('جديد'));
  });

  test('development build never auto-updates', () async {
    expect(Updater.currentBuild, 0);
    expect(await Updater.check(), isNull);
  });
}
