/// Finds a video for a title in the built-in Chinese sites or torrent add-ons.
library;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'api.dart';
import 'data.dart';
import 'state.dart';
import 'torrent.dart';

/// A playable link: a direct video URL or a magnet link.
class SourceHit {
  const SourceHit(this.src, {this.more = const [], this.thenVod = false, this.files = const {}});
  final String src;

  /// Other torrent links to try, in order, if [src] fails to play.
  final List<String> more;

  /// Whether to ask the built-in video sites after every torrent has failed.
  final bool thenVod;

  /// The add-on's file name for each link, when it named one. Tells the right film from the rest of a pack.
  final Map<String, String> files;
}

/// How many add-on links are tried before falling back to the video sites.
const maxSourceTries = 2;

/// Swapped out in tests.
Future<SourceHit?> Function(Title t, int ep, {bool fresh}) findSource = resolveSource;

/// Swapped out in tests. Only the built-in video sites, asked when torrents fail.
Future<SourceHit?> Function(Title t, int ep, {bool fresh}) findVodSource = resolveVodSource;

/// Swapped out in tests. Which torrents TorBox already has ready.
Future<Set<String>> Function(List<String> hashes) torrentsCached = TorBox.cached;

/// Swapped out in tests. Whether this is the browser build.
bool inBrowser = kIsWeb;

/// The built-in video sites, in default order. Ids match the sources function.
const vodSites = <(String, String)>[
  ('hhzy', 'Luxury'),
  ('jszy', 'Jisu'),
  ('lziapi', 'Liangzi'),
  ('lzcaiji', 'Liangzi 2'),
  ('ffzyapi', 'Feifan'),
  ('guangsuapi', 'Guangsu'),
  ('hongniuzy2', 'Hongniu'),
  ('zuidapi', 'Zuida'),
  ('jinyingzy', 'Jinying'),
  ('bfzyapi', 'BaoFeng'),
  ('bdzy', 'BDZY'),
  ('maoyanapi', 'Maoyan'),
  ('wujinapi', 'Wujin'),
];

/// Whether the title comes from China, where the built-in video sites are strongest.
bool isChineseTitle(Title t) =>
    t.kind == Kind.donghua ||
    t.places.any((p) => const {'Mainland China', 'Hong Kong', 'Taiwan', '中国大陆', '香港', '台湾'}.contains(p)) ||
    t.langs.any((l) => RegExp('汉语|中文|普通话|Chinese|Mandarin|Cantonese', caseSensitive: false).hasMatch(l));

const _trackers = [
  'udp://tracker.opentrackr.org:1337/announce',
  'udp://open.stealth.si:80/announce',
  'udp://tracker.openbittorrent.com:6969/announce',
  'udp://tracker.torrent.eu.org:451/announce',
  'udp://exodus.desync.com:6969/announce',
  'udp://tracker.tiny-vps.com:6969/announce',
];

/// A magnet link for one torrent from the add-ons.
String magnetOf(Json s) {
  final hash = '${s['infoHash'] ?? ''}'.trim().toLowerCase();
  final name = '${s['filename'] ?? s['title'] ?? ''}'.trim();
  return 'magnet:?xt=urn:btih:$hash'
      '${name.isEmpty ? '' : '&dn=${Uri.encodeComponent(name)}'}'
      '${_trackers.map((t) => '&tr=${Uri.encodeQueryComponent(t)}').join()}';
}

/// Finds playable links from the built-in sources, or null when none has it.
Future<SourceHit?> resolveSource(Title t, int ep, {bool fresh = false}) async {
  final r = _Resolver(t, ep, fresh);
  if (!r.torrentsOn) return r.tryOne(r.vod);
  final vodFirst = switch (app.sourceOrder) {
    'Torrents' => false,
    'Video sites' => true,
    _ => isChineseTitle(t),
  };
  // The chosen default decides what is tried first; the other one is the fallback.
  if (vodFirst) {
    final v = await r.tryOne(r.vod);
    return v ?? await r.tryOne(() => r.torrents(thenVod: false));
  }
  final tor = await r.tryOne(() => r.torrents(thenVod: true));
  return tor ?? await r.tryOne(r.vod);
}

/// Only the built-in video sites: the last try once the torrents have failed.
Future<SourceHit?> resolveVodSource(Title t, int ep, {bool fresh = false}) async {
  final r = _Resolver(t, ep, fresh);
  return r.tryOne(r.vod);
}

class _Resolver {
  _Resolver(this.t, this.ep, this.fresh) : e = ep == 0 ? null : episodesOf(t.k).elementAtOrNull(ep - 1);
  final Title t;
  final int ep;
  final bool fresh;
  final Episode? e;

  // In a browser a torrent is always played through TorBox, even when the account asked for Direct.
  bool get torrentsOn => app.torrents != 'Off';

  bool get usesTorBox => inBrowser || app.torrents == 'TorBox';

  // Browsers on https block plain http video.
  bool fetchable(String url) => url.startsWith('https://') || (url.startsWith('http://') && !(inBrowser && Uri.base.isScheme('https')));

  Future<SourceHit?> vod() async {
    final e = this.e;
    final on = [for (final (id, _) in vodSites) if (app.vodEnabled(id)) id];
    if (on.isEmpty) return null;
    final pref = on.contains(app.vodFirst) ? app.vodFirst : '';
    final d = await api.source({
      'page': 'vod',
      'k': t.k,
      'ep': '$ep',
      'name': t.name,
      'orig': '${t.j['orig'] ?? ''}',
      'year': '${t.year}',
      'kind': t.kind.name,
      if (t.isAnime || t.tags.contains('Animation')) 'anime': '1',
      'seasons': '${t.seasons}',
      if (e != null) ...{'season': '${e.season}', 'n': '${e.inSeason}'},
      'providers': on.join(','),
      if (pref.isNotEmpty) 'preferred': pref,
      if (fresh) 'fresh': '1',
    });
    final url = d['url'];
    return url is String && url.isNotEmpty && fetchable(url) ? SourceHit(url) : null;
  }

  Future<SourceHit?> torrents({required bool thenVod}) async {
    if (!torrentsOn) return null;
    final e = this.e;
    final d = await api.source({
      'page': 'torrents',
      'k': t.k,
      'type': t.isMovie ? 'movie' : 'tv',
      if (e != null) ...{'season': '${e.season}', 'episode': '${e.inSeason}'},
      if (fresh) 'fresh': '1',
    });
    final list = d['streams'];
    if (list is! List) return null;
    final streams = [for (final s in list.whereType<Json>()) s];
    // A direct link from an add-on needs no TorBox.
    final direct = <String>[], hashed = <Json>[];
    for (final s in streams) {
      final url = '${s['url'] ?? ''}';
      if (fetchable(url)) {
        if (!direct.contains(url)) direct.add(url);
      } else if ('${s['infoHash'] ?? ''}'.isNotEmpty) {
        hashed.add(s);
      }
    }
    // With TorBox, copies it already has ready go first; otherwise keep the add-ons' order.
    if (usesTorBox && hashed.length > 1) {
      final ready = await torrentsCached([for (final s in hashed) '${s['infoHash']}'.toLowerCase()]);
      bool has(Json s) => ready.contains('${s['infoHash']}'.toLowerCase());
      final first = hashed.where(has).toList(), rest = hashed.where((s) => !has(s)).toList();
      hashed
        ..clear()
        ..addAll(first)
        ..addAll(rest);
    }
    final links = <String>[...direct], files = <String, String>{};
    for (final s in hashed) {
      final src = magnetOf(s), file = '${s['filename'] ?? ''}'.trim();
      if (!links.contains(src)) links.add(src);
      if (file.isNotEmpty) files[src] = file;
    }
    final pick = links.take(maxSourceTries).toList();
    if (pick.isEmpty) return null;
    final hints = <String, String>{};
    for (final x in pick) {
      final f = files[x];
      if (f != null) hints[x] = f;
    }
    return SourceHit(pick.first, more: pick.skip(1).toList(), thenVod: thenVod, files: hints);
  }

  Future<SourceHit?> tryOne(Future<SourceHit?> Function() f) async {
    try {
      return await f();
    } catch (_) {
      return null;
    }
  }
}
