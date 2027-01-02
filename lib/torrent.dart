/// Opens torrents, either from the people sharing them or through TorBox.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:libtorrent_flutter/libtorrent_flutter.dart' if (dart.library.js_interop) 'web/libtorrent.dart' hide FileInfo;
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'api.dart';
import 'playback_resources.dart';
import 'engine.dart' show Track;
import 'fetch.dart';
import 'state.dart';

/// Where to play a torrent's video from. Call [close] when done with it.
class Found {
  const Found(this.url, this.files, this.close, {this.sounds = const [], this.swap});
  final String url;
  final List<Part> files;
  final void Function() close;

  /// In a browser one stream has one sound. These are the others, and [swap] gets a link that plays one.
  final List<Track> sounds;
  final Future<String> Function(Track)? swap;
}

/// Swapped out in tests.
Future<Found> Function(String src, String k, int ep, String? part, Stop stop, {String? hint}) findTorrent = _find;

Future<Found> _find(String src, String k, int ep, String? part, Stop stop, {String? hint}) async {
  if (app.torrents == 'Off') throw const Trouble(torrentsOff);
  // A browser has no direct connections, so it uses TorBox even when the account's setting is Direct.
  if (app.torrents == 'Direct' && !kIsWeb) return direct.play(src, k, ep, part, stop, hint: hint);
  final box = TorBox(app.torboxKey, stop);
  final url = await box.link(src, k, ep, part, hint: hint);
  return Found(url, box.files, () {}, sounds: box.sounds, swap: box.sounds.length > 1 ? box.swap : null);
}

/// The .torrent file behind [src], fetched first when it's on the web.
Future<File> _file(String src, Stop stop) async {
  if (!src.startsWith('http://') && !src.startsWith('https://')) return File(src);
  final r = await (await stop.client.getUrl(Uri.parse(src))).close().timeout(const Duration(seconds: 30));
  if (r.statusCode != 200) throw const Trouble('This link no longer works.');
  final bytes = <int>[];
  await for (final x in r.timeout(const Duration(seconds: 30))) {
    bytes.addAll(x);
    if (bytes.length > 20 << 20) throw const Trouble('This isn’t a torrent file.');
  }
  // Every torrent file is a bencoded dictionary.
  if (bytes.firstOrNull != 0x64) throw const Trouble('This isn’t a torrent file.');
  final to = File('${(await getTemporaryDirectory()).path}/hyflix-${src.hashCode}.torrent');
  return to.writeAsBytes(bytes);
}

final direct = Direct();

/// Connects straight to the people sharing a file.
/// shortcut: sharing stops when the download or player does, add seeding when people ask for it.
class Direct {
  Future<void>? _ready;
  LibtorrentFlutter get _lt => LibtorrentFlutter.instance;

  /// Torrents in use. libtorrent keeps one copy of each, so a second opening has to share it.
  final _open = <String, ({int id, bool saving})>{};
  final _playing = <String>{};

  Future<Directory> _temp() async => Directory('${(await getTemporaryDirectory()).path}/hyflix-stream');

  Future<void> _start() => _ready ??= () async {
    try {
      // What a crash or a closed window left behind.
      final t = await _temp();
      if (await t.exists()) await t.delete(recursive: true);
    } catch (_) {}
    await LibtorrentFlutter.init(fetchTrackers: false);
  }().onError((_, _) {
    _ready = null;
    throw const Trouble('Torrents can’t start on this device.');
  });

  String _key(String src) => RegExp(r'urn:bt[im]h:(\w+)').firstMatch(src)?[1]!.toLowerCase() ?? src;

  Future<int> _add(String src, String key, String dir, bool saving, Stop stop) async {
    final f = src.startsWith('magnet:') ? null : await _file(src, stop);
    stop.check();
    await Directory(dir).create(recursive: true);
    try {
      final id = f == null ? _lt.addMagnet(src, dir, !saving) : _lt.addTorrentFile(f.path, dir, !saving);
      _open[key] = (id: id, saving: saving);
      return id;
    } on Exception {
      throw const Trouble('This torrent can’t be opened.');
    }
  }

  void _drop(String key, {bool delete = false}) {
    final x = _open.remove(key);
    if (x != null) _lt.removeTorrent(x.id, deleteFiles: delete);
  }

  /// A magnet link only names the torrent. What's inside comes from someone sharing it.
  Future<List<Part>> _files(int id, Stop stop, Duration patience) async {
    final since = Stopwatch()..start();
    while (true) {
      stop.check();
      final l = _lt.getFiles(id);
      if (l.isNotEmpty) return [for (final f in l) Part(f.index, f.path, f.size)];
      if (since.elapsed > patience) throw const Trouble('Nobody is sharing this torrent right now.');
      await Future.delayed(const Duration(milliseconds: 300));
    }
  }

  Future<Found> play(String src, String k, int ep, String? part, Stop stop, {String? hint}) async {
    await _start();
    final key = _key(src), known = _open[key];
    if (_playing.contains(key)) throw const Trouble('This torrent is already playing.');
    _playing.add(key);
    try {
      final id = known?.id ?? await _add(src, key, '${(await _temp()).path}/${key.hashCode}', false, stop);
      final files = await _files(id, stop, const Duration(seconds: 60)), want = partFor(files, k, ep, part, hint: hint);
      final s = _lt.startStream(id, fileIndex: want.id, maxCacheBytes: budget.torrent << 20);
      return Found(s.url, files, () {
        _lt.stopStream(s.id);
        // The library drops a torrent that was only played. One being saved goes on, with just its own file.
        if (_open[key]?.saving ?? false) {
          _only(id, files, _saving[key]);
        } else {
          _open.remove(key);
        }
        _playing.remove(key);
      });
    } catch (e) {
      _playing.remove(key);
      if (known == null) _drop(key, delete: true);
      if (e is Trouble || e is Which) rethrow;
      throw const Trouble('This torrent can’t be opened.');
    }
  }

  final _saving = <String, int>{};
  void _only(int id, List<Part> files, int? want) => _lt.setFilePriorities(id, [for (final f in files) f.id == want ? 4 : 0]);

  Future<String> save(Download d, Directory dir, void Function() moved, Stop stop) async {
    await _start();
    final key = _key(d.src);
    d.note = 'Looking for people sharing this';
    moved();
    // Playing it now would delete the same files afterwards.
    while (_playing.contains(key)) {
      stop.check();
      await Future.delayed(const Duration(seconds: 1));
    }
    try {
      final id = await _add(d.src, key, dir.path, true, stop);
      final files = await _files(id, stop, const Duration(minutes: 5)), want = partFor(files, d.k, d.ep, d.part, pack: app.dl.shared(d));
      _saving[key] = want.id;
      _only(id, files, want.id);
      d
        ..part = want.name
        ..mb = want.size / 1e6;
      while (true) {
        stop.check();
        final x = _lt.torrents[id];
        if (x != null && (x.state == TorrentState.error || x.errorMsg.isNotEmpty)) throw const Trouble('Couldn’t save the file. Check that there is enough space.');
        if (x != null) {
          d
            ..p = (x.totalDone / want.size * 100).clamp(0, 100).toDouble()
            ..note = x.totalDone == 0 || x.numPeers == 0 ? 'Looking for people sharing this' : '';
          moved();
          if (x.isFinished && x.totalDone >= want.size && !_playing.contains(key)) break;
        }
        await Future.delayed(const Duration(seconds: 1));
      }
      return '${dir.path}/${want.path}';
    } finally {
      _saving.remove(key);
      _drop(key);
      d.note = '';
    }
  }
}

/// TorBox fetches the torrent on its own servers and hands back a normal link.
/// The key is only ever sent to TorBox.
class TorBox {
  TorBox(this.key, this.stop);
  final String key;
  final Stop stop;
  List<Part> files = const [];

  /// Swapped out in tests.
  static String base = 'https://api.torbox.app/v1/api';

  /// In a browser TorBox refuses other sites, so the torbox function asks with the key saved in the account.
  static Future<Map<String, dynamic>> _web(String op, Map<String, dynamic> body, [Stop? stop]) async {
    Future<http.Response> ask() async {
      final token = Supabase.instance.client.auth.currentSession?.accessToken ?? '';
      if (token.isEmpty) throw StateError('no_session');
      return http
          .post(
            Uri.parse('$server/functions/v1/torbox'),
            headers: {'apikey': serverKey, 'authorization': 'Bearer $token', 'content-type': 'application/json'},
            body: jsonEncode({'op': op, ...body}),
          )
          .timeout(const Duration(seconds: 55));
    }

    dynamic read(http.Response r) {
      try {
        return jsonDecode(utf8.decode(r.bodyBytes));
      } catch (_) {
        return null; // Not JSON, so it is not good news.
      }
    }

    http.Response r;
    dynamic j;
    try {
      r = await ask();
      j = read(r);
      // A session that just ran out can be renewed and asked again.
      if (r.statusCode == 401 && j is Map && j['error'] == 'sign_in') {
        await Supabase.instance.client.auth.refreshSession();
        r = await ask();
        j = read(r);
      }
    } catch (_) {
      stop?.check();
      throw const Trouble('Can’t reach TorBox. Try again.');
    }
    if (r.statusCode == 200 && j is Map) return Map<String, dynamic>.from(j);
    if (stop?.on ?? false) throw const Trouble('');
    switch (j is Map ? j['error'] : null) {
      case 'no_key':
        throw const Trouble('Add your TorBox key in Settings, Sources.');
      case 'bad_key':
        throw const Trouble('TorBox didn’t accept your key.');
      case 'busy':
        throw const Trouble('TorBox is busy. Wait a minute, then try again.');
      case 'plan':
        throw const Trouble('TorBox needs a paid plan for this.');
      case 'unreachable':
      case 'sign_in':
        throw const Trouble('Can’t reach TorBox. Try again.');
      default:
        throw const Trouble('TorBox couldn’t open this torrent.');
    }
  }

  /// The hashes among [hashes] that TorBox already has ready to play.
  static Future<Set<String>> cached(List<String> hashes) async {
    if (hashes.isEmpty) return {};
    try {
      if (kIsWeb) {
        final d = await _web('cached', {'hashes': hashes});
        return {for (final x in (d['cached'] as List? ?? const [])) '$x'.toLowerCase()};
      }
      if (app.torboxKey.isEmpty) return {};
      final data = await TorBox(app.torboxKey, Stop())._ask('torrents/checkcached', q: {'format': 'list'}, body: utf8.encode(jsonEncode({'hashes': hashes})), type: 'application/json');
      return {for (final x in (data is List ? data : const [])) if (x is Map && x['hash'] != null) '${x['hash']}'.toLowerCase()};
    } catch (_) {
      return {};
    }
  }

  Future<dynamic> _ask(String path, {Map<String, String> q = const {}, List<int>? body, String? type}) async {
    if (key.isEmpty) throw const Trouble('Add your TorBox key in Settings, Sources.');
    try {
      final u = Uri.parse('$base/$path').replace(queryParameters: q.isEmpty ? null : q);
      final r = await stop.client.openUrl(body == null ? 'GET' : 'POST', u);
      r.headers.set('authorization', 'Bearer $key');
      if (body != null) {
        r.headers.set('content-type', type!);
        r.add(body);
      }
      final a = await r.close().timeout(const Duration(seconds: 30)), text = await utf8.decoder.bind(a).join().timeout(const Duration(seconds: 30));
      if (a.statusCode == 401 || a.statusCode == 403) throw const Trouble('TorBox didn’t accept your key.');
      if (a.statusCode == 429) throw const Trouble('TorBox is busy. Wait a minute, then try again.');
      final j = jsonDecode(text);
      if (a.statusCode >= 400 || j['success'] != true) throw const Trouble('TorBox couldn’t open this torrent.');
      return j['data'];
    } on Trouble {
      rethrow;
    } catch (_) {
      stop.check();
      throw const Trouble('Can’t reach TorBox. Try again.');
    }
  }

  /// Throws when the key doesn't work.
  Future<void> check() async {
    if (key.isEmpty) throw const Trouble('Add your TorBox key in Settings, Sources.');
    if (kIsWeb) {
      await _web('check', {'key': key}, stop);
      return;
    }
    await _ask('user/me');
  }

  Future<int> _add(String src) async {
    if (kIsWeb) {
      if (!src.startsWith('magnet:')) throw const Trouble(torrentFileWeb);
      final d = await _web('add', {'src': src}, stop), id = d['id'];
      return id is num ? id.toInt() : throw const Trouble('TorBox couldn’t open this torrent.');
    }
    const line = 'hyflix-7d1f0c';
    final file = src.startsWith('magnet:') ? null : await (await _file(src, stop)).readAsBytes();
    final body = [
      ...utf8.encode('--$line\r\nContent-Disposition: form-data; name="${file == null ? 'magnet' : 'file'}"${file == null ? '\r\n\r\n$src' : '; filename="video.torrent"\r\nContent-Type: application/x-bittorrent\r\n\r\n'}'),
      ...?file,
      ...utf8.encode('\r\n--$line--\r\n'),
    ];
    final d = await _ask('torrents/createtorrent', body: body, type: 'multipart/form-data; boundary=$line');
    final id = d is Map ? d['torrent_id'] : null;
    return id is int ? id : throw const Trouble('TorBox couldn’t open this torrent.');
  }

  /// TorBox can say it doesn't have a torrent it was only just given, so that isn't final in the first seconds.
  Future<T> _listed<T>(Stopwatch since, Future<T> Function() look) async {
    while (true) {
      try {
        return await look();
      } on Trouble catch (e) {
        if (e.text != 'TorBox couldn’t open this torrent.' || since.elapsed > const Duration(seconds: 15)) rethrow;
      }
      await Future.delayed(const Duration(seconds: 1));
      stop.check();
    }
  }

  /// A link to the right file, once TorBox has all of it.
  Future<String> link(String src, String k, int ep, String? part, {String? hint, bool pack = false, Duration patience = const Duration(seconds: 25)}) async {
    if (kIsWeb) return _linkWeb(src, k, ep, part, patience, hint: hint);
    final id = await _add(src), since = Stopwatch()..start();
    while (true) {
      stop.check();
      var t = await _listed(since, () => _ask('torrents/mylist', q: {'id': '$id', 'bypass_cache': 'true'}));
      if (t is List) t = t.firstOrNull;
      files = [for (final f in t is Map ? t['files'] as List? ?? const [] : const []) Part(f['id'], f['name'] ?? '', f['size'] ?? 0)];
      if (files.isNotEmpty) {
        final want = partFor(files, k, ep, part, hint: hint, pack: pack);
        if (t['download_finished'] == true && t['download_present'] != false) {
          // Some networks block some of TorBox's servers. It chooses one for each link, so a new link can be on another.
          for (var i = 0; i < 5; i++) {
            if (i > 0) await Future.delayed(Duration(seconds: i));
            stop.check();
            // TorBox takes the key in the address here, and answers with a link that doesn't contain it.
            final url = await _ask('torrents/requestdl', q: {'token': key, 'torrent_id': '$id', 'file_id': '${want.id}'});
            if (url is! String || !url.startsWith('https://') && !base.startsWith('http://127')) throw const Trouble('TorBox couldn’t open this torrent.');
            if (await _reaches(url)) return url;
          }
          throw const Trouble('Your internet can’t reach this TorBox server. Change the server in TorBox’s settings, or try another network.');
        }
      }
      if (since.elapsed > patience) throw const Trouble('TorBox is still getting this torrent. Try again in a few minutes.');
      await Future.delayed(Duration(seconds: patience.inHours > 0 ? 10 : 3));
    }
  }

  /// Whether the server behind [url] answers at all. What it answers is for whoever opens the link.
  Future<bool> _reaches(String url) async {
    try {
      final q = await stop.client.getUrl(Uri.parse(url)).timeout(const Duration(seconds: 10));
      q.headers.set('range', 'bytes=0-0');
      final r = await q.close().timeout(const Duration(seconds: 10));
      await r.listen(null, onError: (_) {}).cancel();
      return true;
    } catch (_) {
      stop.check();
      return false;
    }
  }

  /// The sounds in the file being played, by their place in it. The first is what [link] gives.
  List<Track> sounds = const [];
  Map<String, dynamic> _playing = const {};
  Future<String> swap(Track x) async => _url(await _web('link', {..._playing, 'audio': int.parse(x.id)}, stop));

  static String _url(Map<String, dynamic> d) {
    final url = '${d['url'] ?? ''}';
    return url.startsWith('https://') || url.startsWith('http://') ? url : throw const Trouble('TorBox couldn’t open this torrent.');
  }

  /// The same in a browser: the torbox function holds the key, picks the file and turns it into a link.
  Future<String> _linkWeb(String src, String k, int ep, String? part, Duration patience, {String? hint}) async {
    final id = await _add(src), since = Stopwatch()..start();
    while (true) {
      stop.check();
      final t = await _listed(since, () => _web('list', {'id': id}, stop)), raw = t['files'];
      files = [for (final f in raw is List ? raw : const []) Part((f['id'] as num).toInt(), '${f['name'] ?? ''}', (f['size'] as num?)?.toInt() ?? 0)];
      if (files.isNotEmpty) {
        final want = partFor(files, k, ep, part, hint: hint);
        if (t['ready'] == true) {
          _playing = {'id': id, 'fileId': want.id};
          final d = await _web('link', _playing, stop);
          sounds = [for (final (i, x) in (d['audios'] as List? ?? const []).indexed) Track('$i', lang: '${x['lang']}', title: '${x['title']}', main: x['main'] == true)];
          return _url(d);
        }
      }
      if (since.elapsed > patience) throw const Trouble('TorBox is still getting this torrent. Try again in a few minutes.');
      await Future.delayed(const Duration(seconds: 3));
    }
  }
}
