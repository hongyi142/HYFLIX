import 'package:flutter_test/flutter_test.dart';
import 'package:hyflix/api.dart';
import 'package:hyflix/data.dart';
import 'package:hyflix/source.dart';
import 'package:hyflix/state.dart';

void main() {
  late Future<Json> Function(Query) real;

  setUp(() {
    real = api.askSource;
    forgetTitles();
    app.torrents = 'Off';
    app.found.clear();
  });

  tearDown(() {
    api.askSource = real;
    app.torrents = 'Off';
    forgetTitles();
  });

  test('a magnet link carries the hash, name and trackers', () {
    final m = magnetOf({'infoHash': 'ABC123', 'filename': 'Film 2014.mkv'});
    expect(m, startsWith('magnet:?xt=urn:btih:abc123'));
    expect(m, contains('&dn=Film%202014.mkv'));
    expect(m, contains('&tr=udp'));
  });

  test('Chinese titles are recognised from where they were made', () {
    learn({'k': 't1', 'kind': 'show', 'name': 'Joy of Life', 'places': ['Mainland China']});
    learn({'k': 't2', 'kind': 'movie', 'name': 'Interstellar', 'places': ['United States'], 'langs': ['English']});
    learn({'k': 't3', 'kind': 'donghua', 'name': 'Link Click'});
    expect([isChineseTitle(titleOf('t1')), isChineseTitle(titleOf('t2')), isChineseTitle(titleOf('t3'))], [true, false, true]);
  });

  test('a Chinese title tries the video sites first, and no torrents when they are off', () async {
    learn({
      'k': 't1',
      'kind': 'show',
      'name': 'Joy of Life',
      'orig': '庆余年',
      'year': 2019,
      'seasons': 2,
      'places': ['Mainland China'],
      'eps': [{'s': 1, 'n': 1, 'name': '', 'blurb': '', 'still': '', 'min': 45}],
    });
    final asked = <Query>[];
    api.askSource = (q) async {
      asked.add(q);
      return {'url': 'https://cdn.test/ep1.m3u8', 'source': 'Luxury'};
    };
    final hit = await resolveSource(titleOf('t1'), 1);
    expect(hit?.src, 'https://cdn.test/ep1.m3u8');
    expect(asked.map((q) => q['page']), ['vod']);
    expect([asked.first['name'], asked.first['orig'], asked.first['season'], asked.first['n']], ['Joy of Life', '庆余年', '1', '1']);
  });

  test('a foreign title asks the torrent add-ons first and falls back to the video sites', () async {
    learn({'k': 'm1', 'kind': 'movie', 'name': 'Interstellar', 'orig': '', 'year': 2014, 'places': ['United States'], 'eps': []});
    app.torrents = 'Direct';
    final asked = <String>[];
    api.askSource = (q) async {
      asked.add(q['page']!);
      if (q['page'] == 'torrents') return {'streams': [{'infoHash': 'ABCDEF', 'filename': 'Interstellar.mkv'}]};
      return {'url': null};
    };
    expect((await resolveSource(titleOf('m1'), 0))?.src, startsWith('magnet:?xt=urn:btih:abcdef'));
    expect(asked, ['torrents']);

    asked.clear();
    api.askSource = (q) async {
      asked.add(q['page']!);
      if (q['page'] == 'torrents') return {'streams': []};
      return {'url': 'https://cdn.test/interstellar.m3u8'};
    };
    expect((await resolveSource(titleOf('m1'), 0))?.src, 'https://cdn.test/interstellar.m3u8');
    expect(asked, ['torrents', 'vod']);
  });

  test('a source that cannot be reached answers nothing', () async {
    learn({'k': 'm2', 'kind': 'movie', 'name': 'Dark', 'orig': '', 'year': 2017, 'eps': []});
    api.askSource = (_) async => throw 'offline';
    expect(await resolveSource(titleOf('m2'), 0), null);
  });
}
