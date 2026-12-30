import 'package:hyflix/api.dart';
import 'package:hyflix/data.dart';

const _names = ['Dark', 'The Further Mis-Adventures of the Lighthouse Keeper’s Daughter', '凡人修仙传之风起天南与一个非常长的名字', 'Line Nine', 'Three Thousand Years of Waiting for Rain'];

/// Stands in for the server. Pictures are left out, as tests have no network.
Json title(String k, {int i = 0}) => {
  'k': k, 'name': _names[i % _names.length], 'orig': i.isEven ? '九号线' : '', 'kind': k.startsWith('m') ? 'movie' : i % 4 == 3 ? 'anime' : 'show', //
  'year': i % 7 == 6 ? 0 : 2024, 'tags': i % 5 == 4 ? <String>[] : ['Drama', 'Crime'], 'rating': 8.1, 'pop': 5, 'blurb': 'Tonight the doors open there. ' * (i % 9), 'poster': '', 'wide': '',
};

Json _aired(String k, int i) => {...title(k, i: i), 'size': 40, 'seasons': 1 + i % 2, 'last': _spot(i % 5), 'next': _spot(-1 - i % 5)};
Json _spot(int ago) => {'s': 1, 'n': 12, 'date': DateTime.now().subtract(Duration(days: ago)).toIso8601String().substring(0, 10)};
List<Json> _some(int n, [int from = 0]) => [for (var i = from; i < from + n; i++) i % 3 == 0 ? title('m${900 + i}', i: i) : _aired('t${900 + i}', i)];

Json full(String k) => {
  ...title(k), 'size': k.startsWith('m') ? 118 : 40, 'seasons': k == 't95480' ? 2 : 1, 'last': null, 'next': null, //
  'eps': k.startsWith('m') || k == 't1' ? [] : [for (var i = 0; i < 40; i++) {'s': k == 't95480' ? i ~/ 20 + 1 : 1, 'n': k == 't95480' ? i % 20 + 1 : i + 1, 'name': i == 3 ? '' : 'The Borrowed Name', 'blurb': 'A servant answers to a title that was never hers.', 'still': '', 'min': 46}],
  'cast': [for (var i = 0; i < 12; i++) {'name': 'Mara  Venn-Adeyo', 'role': 'Captain Ilse Roe of the Northern Watch', 'photo': ''}],
  'by': ['Noor Halvorsen'], 'langs': ['English'], 'places': ['South Korea'], 'similar': _some(12, 40),
};

Future<Json> fake(Query q) async => switch (q['page']) {
  'home' => {'popular': _some(10), 'episodes': _some(12, 10), 'top': _some(10, 20), 'movies': _some(14, 30), 'banner': title('m999', i: 1), 'shelves': [for (final (i, n) in const ['Top Trending Series', 'Top Trending Hong Kong Series'].indexed) {'name': n, 'items': _some(10, 70 + i * 10)}]},
  'browse' => {'featured': _some(4), 'fresh': _some(12), 'top': _some(10, 20), 'shelves': [for (final n in const {'Movies': ['Thriller', 'Action', 'Drama'], 'Shows': ['Chinese', 'Korean', 'Western'], 'Anime': ['Japanese', 'Donghua']}[q['type']]!) {'name': n, 'items': _some(16, 50)}]},
  'list' => {'items': _some(20, 100 * int.parse(q['n']!)), 'total': 33114, 'more': true},
  'bangumi' => {'items': _some(6, 200)},
  'search' => {'items': q['q'] == 'zzz' ? [] : _some(20, 60)},
  _ => full(q['k']!),
};
