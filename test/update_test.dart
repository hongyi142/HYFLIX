import 'package:flutter_test/flutter_test.dart';
import 'package:hyflix/update.dart';

void main() {
  test('knows which version is newer', () {
    expect([newer('2.3.0', '2.2.1'), newer('2.10.0', '2.9.9'), newer('2.2.1', '2.2.1+24'), newer('2.2.0', '2.2.1'), newer('3', '2.9')], [true, true, false, false, true]);
  });

  test('reads a release, and only takes files from HYFLIX', () {
    Map<String, dynamic> j(String url) => {
      'tag_name': 'v2.3.0',
      'body': 'Update: Skipping keeps your place.\r\n更新：快进不丢进度。\r\n\r\n- More',
      'assets': [{'name': 'hyflix-windows.zip', 'browser_download_url': url, 'size': 5, 'digest': 'sha256:ab'}],
    };
    final r = Release.read(j('https://github.com/hongyi142/HYFLIX/releases/download/v2.3.0/hyflix-windows.zip'), 'hyflix-windows.zip')!;
    expect([r.version, r.sha, r.en, r.cn], ['2.3.0', 'ab', 'Skipping keeps your place.', '快进不丢进度。']);
    expect(Release.read(j('https://example.com/hyflix-windows.zip'), 'hyflix-windows.zip'), null);
    expect(Release.read(j(''), 'hyflix-android.apk'), null);
  });
}
