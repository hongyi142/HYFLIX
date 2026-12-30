/// What the app knows about titles. [learn] fills it from the server's answers,
/// and the screens ask for [titleOf] and [episodesOf].
library;

import 'words.dart';

enum Kind { movie, show, anime, donghua }

typedef Json = Map<String, dynamic>;

/// One spot in a series, and the day it airs.
class Spot {
  Spot(Json j) : season = j['s'], n = j['n'], date = DateTime.tryParse(j['date']) ?? DateTime(1900);
  final int season, n;
  final DateTime date;
}

class Title {
  Title(this.j) : kind = Kind.values.byName(j['kind']), tags = [...?j['tags'] as List?], last = j['last'] == null ? null : Spot(j['last']), next = j['next'] == null ? null : Spot(j['next']);

  /// Stands in until the server has answered.
  Title.unknown(String k) : this({'k': k, 'kind': k.startsWith('m') ? 'movie' : 'show'});

  final Json j;
  final Kind kind;
  final List<String> tags;

  /// The newest episode out, and the one to come.
  final Spot? last, next;

  /// Episodes with a date from today on, soonest first. Until the title's own page has loaded, only the next one.
  late final List<Spot> soon = j['soon'] == null ? [?last, ?next] : [for (final s in j['soon']) Spot(s)];

  String get k => j['k'];
  String get name => j['name'] ?? '';
  /// The name where it was made. In English everything stays in English.
  String get orig => zh ? j['orig'] ?? '' : '';
  String get blurb => j['blurb'] ?? '';
  String get poster => j['poster'] ?? '';
  String get wide => j['wide'] ?? '';
  int get year => j['year'] ?? 0;

  /// Minutes for a movie, episodes in all for a series. 0 when not known.
  int get size => j['size'] ?? 0;
  int get seasons => j['seasons'] ?? 1;
  double get rating => (j['rating'] as num? ?? 0).toDouble();

  bool get known => name.isNotEmpty;

  /// Episodes, cast and similar titles only come with the title's own page.
  bool get full => j['eps'] != null;
  List<(String name, String role, String photo)> get cast => [for (final c in j['cast'] ?? const []) (c['name'], c['role'], c['photo'])];

  /// On YouTube. Empty when there is none.
  String get trailer => j['trailer'] ?? '';
  List<String> get by => [...?j['by'] as List?];
  List<String> get langs => [...?j['langs'] as List?];
  List<String> get places => [...?j['places'] as List?];
  List<Title> get similar => titlesIn(j['similar']);

  bool get isMovie => kind == Kind.movie;
  bool get isAnime => kind == Kind.anime || kind == Kind.donghua;
  String get section => isMovie ? 'Movies' : isAnime ? 'Anime' : 'Shows';
  String get kindName => tr(const ['Movie', 'Show', 'Anime', 'Donghua'][kind.index]);
  String get caption => tr(tags.firstOrNull ?? kindName);
  String get length => size == 0 ? '' : isMovie ? mins(size) : seasons > 1 ? tx('$seasons seasons', '$seasons 季') : episodes(size);
  String get when => year == 0 ? '' : '$year';
}

String episodes(int n) => tx('$n ${n == 1 ? 'episode' : 'episodes'}', '$n 集');

String mins(int m) => m >= 60 ? tx('${m ~/ 60}h ${(m % 60).toString().padLeft(2, '0')}m', '${m ~/ 60} 小时 ${m % 60} 分钟') : tx('${m}m', '$m 分钟');

/// Joins what is there: "Drama, 2026, 40 episodes".
String facts(List<String> l) => l.where((x) => x.isNotEmpty).join(tx(', ', '，'));

class Episode {
  const Episode(this.n, this.season, this.inSeason, this.name, this.blurb, this.still, this.minutes);

  /// Counts through the whole series; [inSeason] is the number people know.
  final int n, season, inSeason, minutes;
  final String name, blurb, still;
}

final _known = <String, Title>{};
final _eps = <String, List<Episode>>{};

Title titleOf(String k) => _known[k] ?? Title.unknown(k);
List<Title> titlesIn(dynamic l) => [for (final x in l as List? ?? const []) titleOf(x['k'])];

/// Remembers every title inside an answer. A short entry never wipes out what
/// a fuller one said.
void learn(dynamic x) {
  if (x is List) x.forEach(learn);
  if (x is! Json) return;
  final k = x['k'];
  if (k is String) {
    _known[k] = Title({..._known[k]?.j ?? const {}, ...x});
    if (x['eps'] != null) _eps.remove(k);
  }
  x.forEach((key, v) => key == 'eps' || key == 'cast' ? null : learn(v));
}

void forgetTitles() {
  _known.clear();
  _eps.clear();
}

/// Episodes that are out. Empty until the title's own page has loaded.
List<Episode> episodesOf(String k) {
  final l = _known[k]?.j['eps'] as List?;
  if (l == null) return const [];
  return _eps[k] ??= [for (final (i, e) in l.indexed) Episode(i + 1, e['s'], e['n'], e['name'].isEmpty ? tx('Episode ${e['n']}', '第 ${e['n']} 集') : e['name'], e['blurb'], e['still'], e['min'])];
}

/// "E12", or "S1, E4" when there is more than one season.
String epShort(String k, int n) {
  final e = episodesOf(k).elementAtOrNull(n - 1);
  return e != null && titleOf(k).seasons > 1 ? tx('S${e.season}, E${e.inSeason}', '第 ${e.season} 季第 ${e.inSeason} 集') : tx('E${e?.inSeason ?? n}', '第 ${e?.inSeason ?? n} 集');
}

String epLong(String k, int n) {
  final e = episodesOf(k).elementAtOrNull(n - 1);
  return e != null && titleOf(k).seasons > 1 ? tx('Season ${e.season}, episode ${e.inSeason}', '第 ${e.season} 季第 ${e.inSeason} 集') : tx('Episode ${e?.inSeason ?? n}', '第 ${e?.inSeason ?? n} 集');
}

/// Never 0, so places and time left can always be worked out.
int minutesOf(String k, int ep) {
  final m = ep == 0 ? titleOf(k).size : episodesOf(k).elementAtOrNull(ep - 1)?.minutes ?? 0;
  return m > 0 ? m : ep == 0 ? 100 : 45;
}

const _days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// Whole days from today, ignoring clock changes.
int daysTo(DateTime d, [DateTime? now]) {
  final n = now ?? DateTime.now();
  return DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(n.year, n.month, n.day)).inDays;
}

/// "today", "3 days ago", or "Monday" for a day to come. Further off, "3 Dec".
String dayOf(DateTime d, [DateTime? now]) => switch (daysTo(d, now)) {
  0 => tr('today'),
  -1 => tr('yesterday'),
  1 => tr('tomorrow'),
  final n when n < 0 && n > -7 => tx('${-n} days ago', '${-n} 天前'),
  > 0 && < 7 => tr(_days[d.weekday - 1]),
  _ => tx('${d.day} ${_months[d.month - 1]}', '${d.month}月${d.day}日'),
};

/// What the titles [keys] have on the day [day] days from today, one entry for each title.
List<(Title, List<Spot>)> airingOn(Iterable<String> keys, int day, [DateTime? now]) => [
  for (final k in keys)
    if (titleOf(k).soon.where((s) => daysTo(s.date, now) == day).toList() case final l when l.isNotEmpty) (titleOf(k), l),
];

/// The first episode still to come, today's included.
Spot? nextUp(Title t, [DateTime? now]) => t.soon.where((s) => daysTo(s.date, now) >= 0).firstOrNull;

/// "Mon"
String dayShort(DateTime d) => tx(_days[d.weekday - 1].substring(0, 3), tr(_days[d.weekday - 1]));

String spotName(Title t, Spot s) => t.seasons > 1 ? tx('S${s.season}, E${s.n}', '第 ${s.season} 季第 ${s.n} 集') : tx('Episode ${s.n}', '第 ${s.n} 集');

/// "Episode 14, today"
String newest(Title t) => t.last == null ? t.caption : facts([spotName(t, t.last!), dayOf(t.last!.date)]);

// Browse
/// The simple filters: one row, one choice.
const chipsOf = {
  'Movies': ['All', 'Thriller', 'Action', 'Sci-Fi', 'Romance', 'Drama', 'Horror', 'Comedy'],
  'Shows': ['All', 'Chinese', 'Korean', 'Western', 'Historical', 'Romance', 'Mystery', 'Crime'],
  'Anime': ['All', 'Japanese', 'Donghua', 'Fantasy', 'Action', 'Comedy'],
};

/// The advanced ones: a row each.
const genresOf = {
  'Movies': ['Drama', 'Comedy', 'Romance', 'Action', 'Thriller', 'Crime', 'Mystery', 'Horror', 'Sci-Fi', 'Fantasy', 'Adventure', 'Documentary', 'War', 'Family', 'History'],
  'Shows': ['Drama', 'Comedy', 'Romance', 'Historical', 'Action', 'Thriller', 'Crime', 'Mystery', 'Horror', 'Sci-Fi', 'Documentary', 'War', 'Family', 'Youth', 'Variety'],
  'Anime': ['Action', 'Fantasy', 'Comedy', 'Romance', 'Drama', 'Mystery', 'Horror', 'Youth', 'Family'],
};
const _regions = ['Mainland China', 'South Korea', 'Western', 'Hong Kong', 'Taiwan', 'Japan', 'United States', 'United Kingdom', 'France', 'Germany', 'Italy', 'Spain', 'India', 'Thailand', 'Russia'];
const regionsOf = {'Movies': _regions, 'Shows': _regions, 'Anime': ['Japan', 'Mainland China']};
const years = ['2026', '2025', '2024', '2023', '2022', '2021', '2020', '2019', '2018', '2017', '2016', '2015', '2014', '2013', '2012', '2011', '2010', 'Earlier'];

/// Shelves and chips named after a place stand for that region.
const regionFor = {'Chinese': 'Mainland China', 'Korean': 'South Korea', 'Western': 'Western', 'Japanese': 'Japan', 'Donghua': 'Mainland China'};

// Search
const categories = ['Drama', 'Thriller', 'Sci-Fi', 'Romance', 'Horror', 'Comedy', 'Documentary', 'Family'];
