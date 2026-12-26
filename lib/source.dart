/// Finds a video for a title in the built-in Chinese sites or torrent add-ons.
library;

import 'api.dart';
import 'data.dart';
import 'state.dart';

/// A playable link: a direct video URL or a magnet link.
class SourceHit {
  const SourceHit(this.src);
  final String src;
}

/// Swapped out in tests.
Future<SourceHit?> Function(Title t, int ep, {bool fresh}) findSource = resolveSource;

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

/// Finds a playable link from the built-in sources, or null when none has it.
Future<SourceHit?> resolveSource(Title t, int ep, {bool fresh = false}) async {
  final e = ep == 0 ? null : episodesOf(t.k).elementAtOrNull(ep - 1);
  final torrentsOn = app.torrents != 'Off';

  Future<SourceHit?> vod() async {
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
    return url is String && url.isNotEmpty ? SourceHit(url) : null;
  }

  Future<SourceHit?> torrents() async {
    if (!torrentsOn) return null;
    final d = await api.source({
      'page': 'torrents',
      'k': t.k,
      'type': t.isMovie ? 'movie' : 'tv',
      if (e != null) ...{'season': '${e.season}', 'episode': '${e.inSeason}'},
      if (fresh) 'fresh': '1',
    });
    final list = d['streams'];
    if (list is! List) return null;
    for (final s in list.whereType<Json>()) {
      final url = '${s['url'] ?? ''}';
      if (url.startsWith('http')) return SourceHit(url);
      final hash = '${s['infoHash'] ?? ''}';
      if (hash.isNotEmpty) return SourceHit(magnetOf(s));
    }
    return null;
  }

  Future<SourceHit?> tryOne(Future<SourceHit?> Function() f) async {
    try {
      return await f();
    } catch (_) {
      return null;
    }
  }

  // The chosen default decides what is tried first; the other one is always the fallback.
  if (!torrentsOn) return tryOne(vod);
  final vodFirst = switch (app.sourceOrder) {
    'Torrents' => false,
    'Video sites' => true,
    _ => isChineseTitle(t),
  };
  return vodFirst ? await tryOne(vod) ?? await tryOne(torrents) : await tryOne(torrents) ?? await tryOne(vod);
}
