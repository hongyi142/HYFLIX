/// Finds a newer HYFLIX on GitHub, downloads it and installs it.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'fetch.dart' show Trouble;
import 'save.dart';
import 'state.dart';
import 'web/device.dart' if (dart.library.js_interop) 'web/browser.dart';

/// Only a build made to try updates changes this.
const _feed = String.fromEnvironment('UPDATE_FEED', defaultValue: 'https://api.github.com/repos/hongyi142/HYFLIX/releases/latest');
const _files = String.fromEnvironment('UPDATE_FILES', defaultValue: 'https://github.com/hongyi142/HYFLIX/releases/download/');

/// A published version, and its file for this device.
class Release {
  Release(this.version, this.url, this.size, this.sha, this.en, this.cn);
  final String version, url, sha, en, cn;
  final int size;

  /// Null when it has nothing for this device. The notes may have a line for the window:
  /// "Update: Skipping keeps your place." and "更新：快进不丢进度。"
  static Release? read(Map<String, dynamic> j, String file) {
    for (final a in j['assets'] as List) {
      if (a['name'] != file) continue;
      final url = a['browser_download_url'] as String, sha = '${a['digest']}';
      if (!url.startsWith(_files) || !sha.startsWith('sha256:')) return null;
      String line(String start) => RegExp('^$start(.+)\$', multiLine: true).firstMatch('${j['body']}')?[1]!.trim() ?? '';
      return Release('${j['tag_name']}'.replaceFirst('v', ''), url, a['size'] as int, sha.substring(7), line('Update: '), line('更新：'));
    }
    return null;
  }
}

/// Whether version [a] is newer than [b].
bool newer(String a, String b) {
  List<int> n(String s) => [for (final p in s.split('+').first.split('.')) int.tryParse(p) ?? 0, 0, 0, 0];
  final x = n(a), y = n(b);
  for (var i = 0; i < 3; i++) {
    if (x[i] != y[i]) return x[i] > y[i];
  }
  return false;
}

enum Step { none, found, getting, paused, ready, closing }

final updater = Updater();

class Updater extends ChangeNotifier {
  Step step = Step.none;
  Release? to;
  int got = 0;

  /// What went wrong, in words for the person.
  String trouble = '';

  /// Opens the window. Set by the window itself.
  void Function() show = () {};

  HttpClient? _client;
  DateTime? _looked;

  static final String? _file = kIsWeb
      ? null
      : Platform.isWindows
      ? 'hyflix-windows.zip'
      : Platform.isMacOS
      ? 'hyflix-macos.dmg'
      : Platform.isAndroid
      ? 'hyflix-android.apk'
      : null;

  Future<Directory> get _dir async => Directory('${(await getTemporaryDirectory()).path}/hyflix-update');
  Future<File> get _saved async => File('${(await _dir).path}/${to!.version}-$_file');

  String get _today => DateTime.now().toIso8601String().substring(0, 10);

  void _go(Step s) {
    step = s;
    notifyListeners();
  }

  /// Looks at most twice a day while the app stays open. Says nothing when offline.
  Future<void> look() async {
    final file = _file, now = DateTime.now();
    if (file == null || step != Step.none || _looked != null && now.difference(_looked!).inHours < 12) return;
    if (!kReleaseMode && !const bool.hasEnvironment('UPDATE_FEED')) return;
    _looked = now;
    final web = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final q = await web.getUrl(Uri.parse(_feed));
      q.headers.set('user-agent', 'app');
      final r = await q.close().timeout(const Duration(seconds: 20));
      if (r.statusCode != 200) return;
      final found = Release.read(jsonDecode(await r.transform(utf8.decoder).join()), file);
      final mine = (await PackageInfo.fromPlatform()).version;
      if (found == null || !newer(found.version, mine)) {
        final d = await _dir;
        if (await d.exists()) await d.delete(recursive: true);
        return;
      }
      to = found;
      if (await (await Note.of('update.txt')).read() == '${found.version} $_today') {
        to = null;
        return;
      }
      final f = await _saved;
      _go(await f.exists() && await _whole(f) ? Step.ready : Step.found);
      show();
    } catch (_) {
      // Tried again the next time the app opens.
      _looked = null;
    } finally {
      web.close();
    }
  }

  /// "Not now": quiet until tomorrow. A download carries on.
  Future<void> later() async {
    if (step == Step.getting || step == Step.closing || to == null) return;
    (await Note.of('update.txt')).write('${to!.version} $_today');
    step = Step.none;
  }

  Future<bool> _whole(File f) async {
    final path = f.path, sha = to!.sha;
    return compute(_matches, (path, sha));
  }

  Future<void> download() async {
    if (step == Step.getting) return;
    trouble = '';
    _go(Step.getting);
    final web = _client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    bool stopped() => _client != web;
    try {
      if (Platform.isWindows) await _canChange();
      final done = await _saved, part = File('${done.path}.part');
      await done.parent.create(recursive: true);
      await for (final x in done.parent.list()) {
        if (x.path != part.path && !x.path.endsWith('${to!.version}-$_file.part')) await x.delete(recursive: true);
      }
      for (var tries = 0; ; tries++) {
        final before = got;
        try {
          await _fill(web, part, stopped);
          break;
        } on Exception catch (e) {
          if (stopped() || e is FileSystemException || e is Trouble) rethrow;
          if (got > before) tries = 0;
          if (tries == 3) rethrow;
          await Future<void>.delayed(Duration(seconds: 1 + tries * 2));
          if (stopped()) return;
        }
      }
      if (!await _whole(part)) {
        await part.delete();
        got = 0;
        throw const Trouble('The file didn’t arrive in one piece. Try again.');
      }
      if (stopped()) return;
      if (Platform.isWindows) await _unzip(part);
      if (stopped()) return;
      await part.rename(done.path);
      _go(Step.ready);
      show();
    } catch (e) {
      if (stopped()) return;
      trouble = e is Trouble ? e.text : e is FileSystemException ? 'Couldn’t save the file. Check that there is enough space.' : 'Check your connection, then carry on from here.';
      _go(Step.paused);
      show();
    } finally {
      web.close(force: true);
    }
  }

  /// Carries on from what is already saved.
  Future<void> _fill(HttpClient web, File part, bool Function() stopped) async {
    final size = to!.size;
    got = await part.exists() ? await part.length() : 0;
    if (got > size) got = 0;
    if (got == size) return;
    final q = await web.getUrl(Uri.parse(to!.url));
    q.headers
      ..set('accept-encoding', 'identity')
      ..set('user-agent', 'app');
    if (got > 0) q.headers.set('range', 'bytes=$got-');
    final r = await q.close().timeout(const Duration(seconds: 40));
    if (r.statusCode != 200 && r.statusCode != 206) throw HttpException('${r.statusCode}');
    if (r.statusCode == 200) got = 0;
    final out = await part.open(mode: got == 0 ? FileMode.write : FileMode.append);
    try {
      var shown = got;
      await for (final b in r.timeout(const Duration(seconds: 20))) {
        if (stopped()) return;
        await out.writeFrom(b);
        got += b.length;
        if (got - shown > size / 200) {
          shown = got;
          notifyListeners();
        }
      }
    } finally {
      await out.close();
    }
    if (got != size) throw const HttpException('cut short');
  }

  Future<void> cancel() async {
    final web = _client;
    _client = null;
    web?.close(force: true);
    got = 0;
    _go(Step.found);
    try {
      await File('${(await _saved).path}.part').delete();
    } on FileSystemException {
      // Still being written. The next download starts from there.
    }
  }

  Future<void> install() async {
    trouble = '';
    final f = await _saved;
    try {
      if (Platform.isAndroid) {
        // Android asks by itself, then closes the app.
        await const MethodChannel('hyflix/device').invokeMethod<void>('install', f.path);
        return;
      }
      _go(Step.closing);
      app.keepPlace?.call();
      await saver.now().timeout(const Duration(seconds: 2), onTimeout: () {});
      if (Platform.isMacOS) {
        if (!await launchUrl(Uri.file(f.path))) throw const Trouble('Couldn’t start the update. Try again.');
        await Future<void>.delayed(const Duration(seconds: 1));
      } else {
        await _swap();
      }
      exit(0);
    } catch (e) {
      trouble = e is Trouble ? e.text : 'Couldn’t start the update. Try again.';
      _go(Step.ready);
    }
  }

  // ---------- Windows: the new files replace the old ones once the app has closed.

  static final _home = File(Platform.resolvedExecutable).parent;

  Future<void> _canChange() async {
    try {
      final f = File('${_home.path}/update-check');
      await f.writeAsString('');
      await f.delete();
    } on FileSystemException {
      throw const Trouble('HYFLIX can’t change its own folder. Move the folder to Documents, then try again.');
    }
  }

  /// Windows 10 and later come with tar, which opens zip files too.
  Future<void> _unzip(File zip) async {
    final to = await Directory('${zip.parent.path}/new').create();
    final r = await Process.run('${Platform.environment['SystemRoot']}\\System32\\tar.exe', ['-xf', '../${zip.uri.pathSegments.last}'], workingDirectory: to.path);
    if (r.exitCode != 0 || !await File('${to.path}/hyflix.exe').exists()) throw const FileSystemException();
  }

  /// The app itself goes last: if the rest can't be copied, the old version number stays and the update is offered again.
  Future<void> _swap() async {
    const script = r'''
$ErrorActionPreference = 'Stop'
Wait-Process -Id $env:HF_PID -Timeout 30 -ErrorAction SilentlyContinue
for ($i = 0; $i -lt 10; $i++) {
  try {
    Get-ChildItem -LiteralPath $env:HF_NEW | Where-Object Name -ne 'hyflix.exe' | Copy-Item -Destination $env:HF_APP -Recurse -Force
    Copy-Item -LiteralPath (Join-Path $env:HF_NEW 'hyflix.exe') -Destination $env:HF_APP -Force
    break
  } catch { Start-Sleep 1 }
}
Start-Process -FilePath (Join-Path $env:HF_APP 'hyflix.exe') -WorkingDirectory $env:HF_APP
''';
    final fresh = Directory('${(await _dir).path}/new');
    if (!await File('${fresh.path}/hyflix.exe').exists()) await _unzip(await _saved);
    // Not detached: without a console PowerShell quits at once. It outlives the app all the same.
    await Process.start(
      '${Platform.environment['SystemRoot']}\\System32\\WindowsPowerShell\\v1.0\\powershell.exe',
      ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', script],
      environment: {'HF_PID': '$pid', 'HF_NEW': fresh.path.replaceAll('/', '\\'), 'HF_APP': _home.path},
    );
  }
}

Future<bool> _matches((String, String) x) async => '${await sha256.bind(File(x.$1).openRead()).first}' == x.$2;
