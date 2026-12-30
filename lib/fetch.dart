/// Saves videos to the device: direct links, HLS playlists and torrents.
/// Only ever opens what the person gave it.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'api.dart';
import 'data.dart';
import 'remote.dart';
import 'state.dart';
import 'torrent.dart';
import 'ui.dart' show isDesktopOs;

/// Something the person can act on. The text is shown as it is.
class Trouble implements Exception {
  const Trouble(this.text);
  final String text;
  @override
  String toString() => text;
}

/// Thrown inside a step that can be tried again. Never shown.
class _Again implements Exception {
  const _Again();
}

/// Ends a job from outside. Closing the connection wakes it up at once.
class Stop {
  /// A browser has no HttpClient, so it is only made when something asks for it.
  HttpClient? _client;
  HttpClient get client => _client ??= (HttpClient()
    ..connectionTimeout = const Duration(seconds: 15)
    ..idleTimeout = const Duration(seconds: 15));
  bool on = false;
  void call() {
    on = true;
    _client?.close(force: true);
  }

  void check() => on ? throw const Trouble('') : null;
}

const videoEnds = ['mp4', 'mkv', 'mov', 'm4v', 'webm', 'avi', 'ts', 'm2ts', 'wmv', 'flv', 'mpg', 'mpeg'];
String endOf(String path) => RegExp(r'\.([A-Za-z0-9]{2,7})$').firstMatch(path)?[1]!.toLowerCase() ?? '';

/// A magnet link, or a .torrent file on this device or the web.
bool isTorrent(String src) => src.startsWith('magnet:') || endOf(_isWeb(src) ? Uri.parse(src).path : src) == 'torrent';
bool _isWeb(String src) => src.startsWith('http://') || src.startsWith('https://');

/// Null when [text] can be played, otherwise what is wrong with it.
String? wrongWith(String text) {
  final u = Uri.tryParse(text);
  if (u != null && u.isScheme('magnet')) {
    if (!RegExp(r'urn:bt(ih|mh):\w+').hasMatch(text)) return 'This magnet link isn’t complete.';
  } else if (u == null || !(u.isScheme('https') || u.isScheme('http')) || u.host.isEmpty) {
    return 'Paste a full link, starting with https://';
  }
  if (kIsWeb && isTorrent(text)) {
    if (app.torrents == 'Off') return torrentsOff;
    // TorBox in a browser takes magnet links; torrent files are added from the app.
    if (!text.startsWith('magnet:')) return torrentFileWeb;
    return null;
  }
  // Browsers block these without a word.
  if (kIsWeb && u.isScheme('http') && Uri.base.isScheme('https')) return 'In a browser, links have to start with https://';
  return isTorrent(text) && app.torrents == 'Off' ? torrentsOff : null;
}

const torrentsDirectWeb = 'Direct torrents only work in the HYFLIX app. Choose TorBox to play torrents here.';

const torrentFileWeb = 'Torrent files only work in the HYFLIX app. Paste a magnet link instead.';

const torrentsOff = 'Torrents are off. Turn them on in Settings, Sources.';

/// Finds a subtitle on the internet and saves it in [dir]. Gives the file, if there is one,
/// and where to go on for another. [lang] is en or zh.
Future<(File?, int?)> saveSubs(String k, int ep, String lang, Directory dir, String name, {int from = 0}) async {
  final (text, ext, next) = await findSubs(k, ep, lang, from: from);
  if (text == null) return (null, null);
  final f = File('${dir.path}/$name.$ext');
  await f.writeAsString(text);
  return (f, next);
}

/// The same, without saving: its text and kind.
Future<(String?, String, int?)> findSubs(String k, int ep, String lang, {int from = 0}) async {
  final e = ep == 0 ? null : episodesOf(k).elementAtOrNull(ep - 1);
  if (ep > 0 && e == null) throw const Trouble('Something went wrong. Try again.');
  final d = await api.subs({
    'k': k,
    'lang': lang,
    if (e != null) ...{'season': '${e.season}', 'episode': '${e.inSeason}'},
    if (from > 0) 'from': '$from',
  });
  final text = d['text'], next = d['next'];
  if (text is! String || !subEnds.contains(d['ext'])) return (null, '', null);
  return (text, d['ext'] as String, next is int ? next : null);
}

const subEnds = ['srt', 'ass', 'vtt'];

/// The subtitle that came along with a download.
Future<File?> savedSubs(Directory dir, String lang) async {
  for (final x in subEnds) {
    final f = File('${dir.path}/hyflix-$lang.$x');
    if (await f.exists()) return f;
  }
  return null;
}

/// Saves [d] into [dir] and returns the file to play. Picks up where it left off.
/// Swapped out in tests.
Future<String> Function(Download d, Directory dir, void Function() moved, Stop stop) fetch = _fetch;

Future<String> _fetch(Download d, Directory dir, void Function() moved, Stop stop) async {
  if (!isDesktopOs && !isTv && app.wifiOnly && !await _onWifi()) throw const Trouble('Connect to Wi-Fi, then try again.');
  await dir.create(recursive: true);
  if (!isTorrent(d.src)) return fetchLink(Uri.parse(d.src), dir, d, moved, stop);
  if (app.torrents == 'Off') throw const Trouble(torrentsOff);
  if (app.torrents == 'Direct') {
    if (kIsWeb) throw const Trouble(torrentsDirectWeb);
    return direct.save(d, dir, moved, stop);
  }
  d.note = 'TorBox is getting this file ready';
  moved();
  final url = await TorBox(app.torboxKey, stop).link(d.src, d.k, d.ep, d.part, pack: app.dl.shared(d), patience: const Duration(hours: 6));
  d.note = '';
  return fetchLink(Uri.parse(url), dir, d, moved, stop);
}

/// shortcut: checked when a download starts, not when the phone leaves Wi-Fi halfway. Needs connectivity_plus.
Future<bool> _onWifi() async => (await NetworkInterface.list()).any((x) => RegExp('^(wlan|en|eth)').hasMatch(x.name));

Future<HttpClientResponse> _get(Uri u, Stop stop, {int from = 0}) async {
  final q = await stop.client.getUrl(u);
  // Compressed answers would make sizes and places wrong.
  q.headers.set('accept-encoding', 'identity');
  if (from > 0) q.headers.set('range', 'bytes=$from-');
  return q.close().timeout(const Duration(seconds: 40));
}

/// Tries again when the connection drops, but not when the person stopped it or it can't work.
Future<T> _stubborn<T>(Stop stop, Future<T> Function() f) async {
  for (var i = 0; ; i++) {
    stop.check();
    try {
      return await f();
    } on Trouble {
      rethrow;
    } on FileSystemException {
      throw const Trouble('Couldn’t save the file. Check that there is enough space.');
    } catch (_) {
      stop.check();
      if (i == 4) throw const Trouble('The connection dropped. Try again.');
      await Future.delayed(Duration(seconds: 1 << i));
    }
  }
}

Never _refused(int code) => throw Trouble(code == 401 || code == 403 || code == 404 || code == 410 ? 'This link no longer works.' : 'The server didn’t send the video. Try again later.');

Future<String> fetchLink(Uri u, Directory dir, Download d, void Function() moved, Stop stop) async {
  if (u.path.toLowerCase().endsWith('.m3u8')) return _playlist(u, dir, d, moved, stop);
  final end = endOf(u.path), out = File('${dir.path}/video.${videoEnds.contains(end) ? end : 'mp4'}'), part = File('${dir.path}/video.part');
  String? list;
  await _stubborn(stop, () async {
    var have = await part.exists() ? await part.length() : 0;
    final r = await _get(u, stop, from: have);
    final whole = int.tryParse(RegExp(r'/(\d+)$').firstMatch(r.headers.value('content-range') ?? '')?[1] ?? '');
    if (r.statusCode == 416 && whole == have && have > 0) return;
    if (r.statusCode == 416) {
      await part.delete();
      throw const _Again();
    }
    if (r.statusCode >= 500 || r.statusCode == 429) throw const _Again();
    if (r.statusCode != 200 && r.statusCode != 206) _refused(r.statusCode);
    final type = r.headers.contentType?.mimeType ?? '';
    if (type.contains('mpegurl')) {
      list = 'yes';
      return;
    }
    if (type == 'text/html') throw const Trouble('This link opens a web page, not a video.');
    // A server that ignores where we were sends it all again.
    if (r.statusCode == 200) have = 0;
    final total = whole ?? (r.contentLength < 0 ? 0 : r.contentLength);
    d.mb = total / 1e6;
    final to = part.openWrite(mode: have > 0 ? FileMode.append : FileMode.write);
    final since = Stopwatch()..start();
    try {
      await to.addStream(r.timeout(const Duration(seconds: 40)).map((x) {
        have += x.length;
        if (since.elapsedMilliseconds > 500) {
          since.reset();
          if (total > 0) d.p = have / total * 100;
          if (total == 0) d.mb = have / 1e6;
          moved();
        }
        return x;
      }));
    } finally {
      await to.close();
    }
    if (total > 0 && await part.length() != total) throw const _Again();
  });
  if (list != null) return _playlist(u, dir, d, moved, stop);
  d.mb = await part.length() / 1e6;
  return (await part.rename(out.path)).path;
}

/// One size of a video in an HLS playlist.
typedef Variant = ({Uri url, int height, int rate, String audio});

/// The sizes an HLS playlist offers. Empty when it lists the video itself.
List<Variant> variantsIn(String text, Uri base) {
  final l = const LineSplitter().convert(text), out = <Variant>[];
  for (final (i, x) in l.indexed) {
    if (!x.startsWith('#EXT-X-STREAM-INF')) continue;
    final next = l.skip(i + 1).map((x) => x.trim()).where((x) => x.isNotEmpty && !x.startsWith('#')).firstOrNull;
    if (next == null) continue;
    out.add((url: base.resolve(next), height: int.parse(RegExp(r'RESOLUTION=\d+x(\d+)').firstMatch(x)?[1] ?? '0'), rate: int.parse(RegExp(r'[:,]BANDWIDTH=(\d+)').firstMatch(x)?[1] ?? '0'), audio: RegExp('AUDIO="([^"]*)"').firstMatch(x)?[1] ?? ''));
  }
  return out;
}

/// The sharpest that isn't above [want], or the smallest there is.
Variant best(List<Variant> all, int want) {
  final l = [...all]..sort((a, b) => a.height != b.height ? b.height - a.height : b.rate - a.rate);
  return l.where((x) => x.height <= want + 80).firstOrNull ?? l.last;
}

/// Turns a media playlist into one that plays from this device, and says what to save under which name.
(String, Map<String, Uri>) localList(String text, Uri base, String name) {
  if (!text.contains('#EXT-X-ENDLIST')) throw const Trouble('This is a live stream, so it can’t be downloaded.');
  final files = <String, Uri>{}, names = <Uri, String>{};
  String keep(String link) {
    final u = base.resolve(link);
    return names[u] ??= () {
      // ffmpeg refuses local parts with endings it doesn't know, keys included.
      final n = '$name-${names.length}.${endOf(u.path) == 'm4s' || endOf(u.path) == 'mp4' ? 'mp4' : 'ts'}';
      files[n] = u;
      return n;
    }();
  }

  final out = [
    for (final raw in const LineSplitter().convert(text))
      if (raw.trim() case final x)
        if (x.startsWith('#EXT-X-KEY') && !RegExp('METHOD=(NONE|AES-128)').hasMatch(x) || x.contains('KEYFORMAT=') && !x.contains('KEYFORMAT="identity"'))
          throw const Trouble('This video is protected, so it can’t be downloaded.')
        else if (x.startsWith('#EXT-X-KEY') || x.startsWith('#EXT-X-MAP'))
          x.replaceFirstMapped(RegExp('URI="([^"]*)"'), (m) => 'URI="${keep(m[1]!)}"')
        else if (x.isEmpty || x.startsWith('#'))
          x
        else
          keep(x),
  ];
  return (out.join('\n'), files);
}

/// shortcut: subtitles listed apart from the video are left out, add them like the sound when a link needs it.
Future<String> _playlist(Uri u, Directory dir, Download d, void Function() moved, Stop stop) async {
  Future<(String, Uri)> read(Uri u) => _stubborn(stop, () async {
    final r = await _get(u, stop);
    if (r.statusCode >= 500 || r.statusCode == 429) throw const _Again();
    if (r.statusCode != 200) _refused(r.statusCode);
    final text = await utf8.decoder.bind(r).join().timeout(const Duration(seconds: 40));
    if (!text.trimLeft().startsWith('#EXTM3U')) throw const Trouble('This link opens a web page, not a video.');
    return (text, r.redirects.fold(u, (at, x) => at.resolveUri(x.location)));
  });

  var (text, base) = await read(u);
  final sizes = variantsIn(text, base), todo = <String, Uri>{};
  var name = 'video', main = 'video.m3u8';
  Future<void> put(String n, String text, Uri base) async {
    final (local, files) = localList(text, base, n);
    todo.addAll(files);
    await File('${dir.path}/$n.m3u8').writeAsString(local);
  }

  if (sizes.isNotEmpty) {
    final v = best(sizes, int.parse(app.dlQuality.replaceAll('p', '')));
    // Parts of different sizes must not mix when the setting changes halfway.
    name = 'video${v.height}';
    final sound = v.audio.isEmpty ? null : const LineSplitter().convert(text).where((x) => x.startsWith('#EXT-X-MEDIA') && x.contains('TYPE=AUDIO') && x.contains('GROUP-ID="${v.audio}"')).fold<String?>(null, (a, x) => a == null || !a.contains('DEFAULT=YES') && x.contains('DEFAULT=YES') ? x : a);
    final link = RegExp('URI="([^"]*)"').firstMatch(sound ?? '')?[1];
    if (link != null) {
      final (t, b) = await read(base.resolve(link));
      await put('sound', t, b);
      main = 'main.m3u8';
      await File('${dir.path}/$main').writeAsString('#EXTM3U\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="Audio",DEFAULT=YES,AUTOSELECT=YES,URI="sound.m3u8"\n#EXT-X-STREAM-INF:BANDWIDTH=${v.rate},AUDIO="a"\n$name.m3u8\n');
    } else {
      main = '$name.m3u8';
    }
    (text, base) = await read(v.url);
  }
  await put(name, text, base);

  // Several at a time, as each part is small.
  final left = todo.entries.toList(), all = left.length;
  var bytes = 0, got = 0;
  Future<void> work() async {
    while (left.isNotEmpty) {
      final x = left.removeAt(0), f = File('${dir.path}/${x.key}');
      if (!await f.exists()) {
        await _stubborn(stop, () async {
          final r = await _get(x.value, stop);
          if (r.statusCode >= 500 || r.statusCode == 429) throw const _Again();
          if (r.statusCode != 200) _refused(r.statusCode);
          final part = File('${f.path}.part');
          final to = part.openWrite();
          try {
            await to.addStream(r.timeout(const Duration(seconds: 40)));
          } finally {
            await to.close();
          }
          if (r.contentLength >= 0 && await part.length() != r.contentLength) throw const _Again();
          await part.rename(f.path);
        });
      }
      bytes += await f.length();
      got++;
      d.p = got / all * 100;
      d.mb = bytes / got * all / 1e6;
      moved();
    }
  }

  await Future.wait([for (var i = 0; i < 4; i++) work()], eagerError: false);
  return '${dir.path}/$main';
}

/// A file inside a torrent.
class Part {
  const Part(this.id, this.path, this.size);
  final int id, size;
  final String path;
  String get name => path.split(RegExp(r'[/\\]')).last;
}

List<Part> videosIn(List<Part> all) {
  final l = all.where((x) => videoEnds.contains(endOf(x.name))).toList(), real = l.where((x) => !RegExp(r'\bsample\b', caseSensitive: false).hasMatch(x.path)).toList();
  return real.isEmpty ? l : real;
}

/// The file whose name carries the episode's number. Null when that isn't clear.
Part? numbered(List<Part> videos, Episode e, int seasons) {
  bool hit(Part x) {
    final n = x.name.substring(0, x.name.lastIndexOf('.'));
    final both = RegExp(r'(?<![a-z0-9])s(\d{1,2})[ ._-]*e(\d{1,4})(?!\d)|(?<!\d)(\d{1,2})x(\d{2,3})(?!\d)', caseSensitive: false).firstMatch(n);
    if (both != null) return int.parse(both[1] ?? both[3]!) == e.season && int.parse(both[2] ?? both[4]!) == e.inSeason;
    // Without a season, a number could mean two different episodes.
    if (seasons > 1) return false;
    final one = RegExp(r'第\s*(\d{1,4})\s*[集话話]|(?<![a-z])ep?(?:isode)?[ ._]*(\d{1,4})(?!\d)| - (\d{1,4})(?=v\d|[ \[(]|$)|^(\d{1,3})$', caseSensitive: false).firstMatch(n);
    return one != null && int.parse(one[1] ?? one[2] ?? one[3] ?? one[4]!) == e.n;
  }

  final l = videos.where(hit).toList();
  return l.length == 1 ? l.first : null;
}

/// Thrown when only the person can tell which file is meant.
class Which implements Exception {
  const Which(this.files);
  final List<Part> files;
}

const _stopWords = {'the', 'a', 'an', 'and', 'of', 'in', 'to', 'as', 'on', 'at', 'for', 'de', 'la', 'le', 'el'};
const _cjk = r'[\u4e00-\u9fff\uac00-\ud7af]';

String _flatName(String s) => s.toLowerCase().replaceAll(RegExp('[$_cjk]+|[^a-z0-9$_cjk]'), '');

List<String> _wordsOf(String s) => [for (final m in RegExp('[$_cjk]+|[a-z0-9]+').allMatches(s.toLowerCase())) m[0]!];

String _withoutExt(String s) {
  final at = s.lastIndexOf('.');
  return at > 0 ? s.substring(0, at) : s;
}

/// Whether [file] names one of [titles], by its full name or by every meaningful word.
bool _namesTitle(String file, Iterable<String> titles) {
  if (file.isEmpty) return false;
  final have = _wordsOf(file).toSet();
  for (final raw in titles) {
    final t = raw.trim();
    if (t.isEmpty) continue;
    if (RegExp(_cjk).hasMatch(t)) {
      final a = _flatName(file), b = _flatName(t);
      if (b.length >= 3 && a.contains(b)) return true;
      continue;
    }
    final all = {..._wordsOf(t)}.toList();
    final need = [for (final w in all) if ((w.length > 1 || RegExp(r'\d').hasMatch(w)) && !_stopWords.contains(w)) w];
    final pick = need.isNotEmpty ? need : all;
    if (pick.isNotEmpty && pick.every(have.contains)) return true;
  }
  return false;
}

/// Whether [file] is the file the add-on named in [hint], extension aside.
bool _hinted(String file, String hint) {
  if (hint.isEmpty) return false;
  final h = _flatName(hint), n = _flatName(file);
  if (h.length >= 3 && n == h) return true;
  final hs = _flatName(_withoutExt(hint)), ns = _flatName(_withoutExt(file));
  return hs.length >= 3 && ns == hs;
}

/// The file in a torrent to use for a movie or episode. [chosen] is one the person picked before.
/// [hint] is the add-on's file name for this link, which tells one film from the rest of a pack.
/// [pack] is when several episodes were asked of the same torrent, so its only video can't stand for each of them.
Part partFor(List<Part> all, String k, int ep, String? chosen, {String? hint, bool pack = false}) {
  final v = videosIn(all);
  if (v.isEmpty) throw const Trouble('There is no video in this torrent.');
  // By name, as TorBox and direct connections number files differently.
  final own = v.where((x) => x.name == chosen).firstOrNull;
  if (own != null) return own;
  if (v.length == 1) {
    final e = pack ? episodesOf(k).elementAtOrNull(ep - 1) : null;
    if (pack && (e == null || numbered(v, e, titleOf(k).seasons) == null)) throw const Trouble('This torrent doesn’t have this episode.');
    return v.first;
  }
  final t = titleOf(k), h = (hint ?? '').trim();
  final titles = [t.name, t.orig, '${t.j['orig'] ?? ''}'];
  if (ep > 0) {
    // Prefer files of this show, then the episode's number; a named file is exact.
    final named = v.where((x) => _namesTitle(x.name, titles)).toList(), pool = named.isNotEmpty ? named : v;
    final byHint = pool.where((x) => _hinted(x.name, h)).toList();
    if (byHint.length == 1) return byHint.first;
    final e = episodesOf(k).elementAtOrNull(ep - 1), hit = e == null ? null : numbered(pool, e, t.seasons);
    return hit ?? (throw Which(pool));
  }
  // A movie: never fall back to the largest file, which in a collection is another film.
  // A real title match is worth more than the hint, so a wrong hint cannot override the chosen film.
  int fit(Part x) {
    final words = _wordsOf(x.name).toSet();
    var n = _namesTitle(x.name, titles) ? 4 : 0;
    if (t.year > 0 && words.contains('${t.year}')) n += 2;
    if (_hinted(x.name, h)) n++;
    return n;
  }
  final scored = [for (final x in v) (x, fit(x))], top = scored.fold<int>(0, (m, e) => e.$2 > m ? e.$2 : m);
  if (top == 0) throw Which(v);
  final winners = [for (final e in scored) if (e.$2 == top) e.$1];
  if (winners.length == 1) return winners.single;
  throw Which(winners);
}
