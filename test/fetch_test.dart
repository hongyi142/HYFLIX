import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyflix/api.dart';
import 'package:hyflix/data.dart';
import 'package:hyflix/fetch.dart';
import 'package:hyflix/state.dart';
import 'package:hyflix/torrent.dart';
import 'fake.dart';

/// Real downloads from a small server on this computer.
void main() {
  late HttpServer server;
  late Directory dir;
  late Future<void> Function(HttpRequest) answer;
  final asked = <String>[];

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('hyflix-test');
    asked.clear();
    server = await HttpServer.bind('127.0.0.1', 0);
    server.listen((q) async {
      asked.add('${q.uri} ${q.headers.value('range') ?? ''}'.trim());
      await answer(q);
      await q.response.close().then((_) {}, onError: (_) {});
    });
  });
  tearDown(() async {
    await server.close(force: true);
    await dir.delete(recursive: true);
  });

  Uri at(String path) => Uri.parse('http://127.0.0.1:${server.port}$path');
  Download item(String src) => Download('m1', 0, 0, 0, Dl.downloading, src: src);
  Future<String> save(String path) => fetchLink(at(path), dir, item(path), () {}, Stop());
  Matcher says(String text) => throwsA(isA<Trouble>().having((e) => e.text, 'text', text));

  test('a link carries on where it stopped', () async {
    final all = List.generate(5000, (i) => i % 251);
    await File('${dir.path}/video.part').writeAsBytes(all.sublist(0, 2000));
    answer = (q) async {
      q.response
        ..statusCode = 206
        ..headers.set('content-range', 'bytes 2000-4999/5000')
        ..add(all.sublist(2000));
    };
    final path = await save('/a.mkv');
    expect(path, endsWith('video.mkv'));
    expect(await File(path).readAsBytes(), all);
    expect(asked, ['/a.mkv bytes=2000-']);
  });

  test('a server that starts over does not double the start', () async {
    await File('${dir.path}/video.part').writeAsBytes([9, 9, 9]);
    answer = (q) async => q.response.add([1, 2, 3, 4]);
    expect(await File(await save('/a.mp4')).readAsBytes(), [1, 2, 3, 4]);
  });

  test('web pages and dead links say so', () async {
    answer = (q) async => q.uri.path == '/page' ? (q.response..headers.contentType = ContentType.html..write('hi')) : q.response.statusCode = 404;
    await expectLater(save('/page'), says('This link opens a web page, not a video.'));
    await expectLater(save('/gone.mp4'), says('This link no longer works.'));
  });

  test('a playlist is saved with its sound and keys, in the chosen size', () async {
    app.dlQuality = '720p';
    addTearDown(() => app.dlQuality = '1080p');
    answer = (q) async => q.response.write(switch (q.uri.path) {
      '/v/main.m3u8' => '#EXTM3U\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="s",NAME="A",DEFAULT=YES,URI="a.m3u8"\n#EXT-X-STREAM-INF:BANDWIDTH=9,RESOLUTION=1920x1080,AUDIO="s"\nbig.m3u8\n#EXT-X-STREAM-INF:BANDWIDTH=5,RESOLUTION=1280x720,AUDIO="s"\nmid.m3u8',
      '/v/mid.m3u8' => '#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="/k"\n#EXTINF:4,\n1.ts?t=1\n#EXTINF:4,\n2.ts\n#EXT-X-ENDLIST',
      '/v/a.m3u8' => '#EXTM3U\n#EXTINF:8,\na.ts\n#EXT-X-ENDLIST',
      _ => 'data ${q.uri.path}',
    });
    final path = await save('/v/main.m3u8');
    expect(await File(path).readAsString(), allOf(contains('sound.m3u8'), contains('video720.m3u8')));
    final list = await File('${dir.path}/video720.m3u8').readAsString();
    expect(list, isNot(contains('/k')));
    final first = const LineSplitter().convert(list).firstWhere((x) => !x.startsWith('#'));
    expect(await File('${dir.path}/$first').readAsString(), 'data /v/1.ts');
    expect(asked.where((x) => x.contains('big')), isEmpty);
  });

  test('live and protected streams are refused', () {
    expect(() => localList('#EXTM3U\n1.ts', at('/'), 'v'), says('This is a live stream, so it can’t be downloaded.'));
    expect(() => localList('#EXTM3U\n#EXT-X-KEY:METHOD=SAMPLE-AES,URI="k"\n1.ts\n#EXT-X-ENDLIST', at('/'), 'v'), says('This video is protected, so it can’t be downloaded.'));
  });

  test('finds an episode by its number', () {
    Part? find(List<String> names, int season, int n, {int seasons = 1}) => numbered([for (final (i, x) in names.indexed) Part(i, x, 1)], Episode(n, season, n, '', '', '', 40), seasons);
    expect(find(['Show.S01E02.1080p.mkv', 'Show.S01E12.mkv'], 1, 2)!.id, 0);
    expect(find(['Show.S01E02.mkv', 'Show.S02E02.mkv'], 2, 2, seasons: 2)!.id, 1);
    expect(find(['[Sub] Show - 07 [1080p].mkv', '[Sub] Show - 08v2 [1080p].mkv'], 1, 8)!.id, 1);
    expect(find(['剧名 第3集.mp4', '剧名 第13集.mp4'], 1, 3)!.id, 0);
    expect(find(['01.mp4', '02.mp4'], 1, 2)!.id, 1);
    // Two seasons and no season in the name: only the person knows.
    expect(find(['Show - 02.mkv'], 1, 2, seasons: 2), null);
    learn(full('t90761'));
    expect(() => partFor(const [Part(0, 'a.mkv', 1), Part(1, 'b.mkv', 2)], 't90761', 3, null), throwsA(isA<Which>()));
    expect(partFor(const [Part(0, 'a.mkv', 1), Part(1, 'sample.mkv', 9), Part(2, 'b.txt', 99)], 'm1', 0, null).id, 0);
  });

  test('a movie in a collection picks the file named for it, never the largest', () {
    learn({'k': 'm98', 'kind': 'movie', 'name': 'Barbie in the Nutcracker', 'orig': '', 'year': 2001});
    const files = [Part(0, 'Barbie Collection/Barbie as Rapunzel 2002.mkv', 900), Part(1, 'Barbie Collection/Barbie in the Nutcracker 2001.mkv', 500)];
    expect(partFor(files, 'm98', 0, null).id, 1);
    expect(partFor(files, 'm98', 0, null, hint: 'Barbie in The Nutcracker 2001.Title1.mkv').id, 1);
    // A hint that names another film cannot override the film asked for.
    expect(partFor(files, 'm98', 0, null, hint: 'Barbie as Rapunzel 2002.mkv').id, 1);
  });

  test('a movie torrent with no matching file asks, and a hint picks among neutral names', () {
    learn({'k': 'm98', 'kind': 'movie', 'name': 'Barbie in the Nutcracker', 'orig': '', 'year': 2001});
    const odd = [Part(0, 'Pack/a.mkv', 900), Part(1, 'Pack/b.mkv', 500)];
    expect(() => partFor(odd, 'm98', 0, null), throwsA(isA<Which>()));
    expect(partFor(odd, 'm98', 0, null, hint: 'b.mkv').id, 1);
    // A short title does not match a longer word.
    learn({'k': 'm97', 'kind': 'movie', 'name': 'Dark', 'orig': '', 'year': 2017});
    const same = [Part(0, 'Darkness.mkv', 900), Part(1, 'Dark.mkv', 500)];
    expect(partFor(same, 'm97', 0, null).id, 1);
  });

  test('TorBox: adds the torrent, waits for it, even when it isn’t listed yet, skips a server that cuts off and never shows the key', () async {
    TorBox.base = 'http://127.0.0.1:${server.port}';
    var looks = 0, links = 0, early = 2;
    answer = (q) async {
      if (q.uri.path == '/blocked/3') return (await q.response.detachSocket(writeHeaders: false)).destroy();
      if (q.uri.path == '/open/3') return;
      final body = await utf8.decoder.bind(q).join();
      if (q.headers.value('authorization') != 'Bearer good') {
        q.response.statusCode = 403;
        return;
      }
      if (q.uri.path == '/torrents/mylist' && early-- > 0) {
        q.response.statusCode = 404;
        q.response.write(jsonEncode({'success': true, 'error': 'ITEM_NOT_FOUND', 'data': null}));
        return;
      }
      final data = switch (q.uri.path) {
        '/torrents/createtorrent' => body.contains('magnet:?xt') ? {'torrent_id': 7} : null,
        '/torrents/mylist' => {'download_finished': ++looks > 1, 'download_present': true, 'files': [{'id': 3, 'name': 'Film/film.mkv', 'size': 10}, {'id': 4, 'name': 'Film/notes.txt', 'size': 1}]},
        '/torrents/requestdl' => '${TorBox.base}/${links++ == 0 ? 'blocked' : 'open'}/${q.uri.queryParameters['file_id']}',
        _ => {},
      };
      q.response.write(jsonEncode({'success': data != null, 'data': data}));
    };
    const src = 'magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567';
    expect(await TorBox('good', Stop()).link(src, 'm1', 0, null), '${TorBox.base}/open/3');
    await expectLater(TorBox('bad', Stop()).check(), says('TorBox didn’t accept your key.'));
    await expectLater(TorBox('', Stop()).check(), says('Add your TorBox key in Settings, Sources.'));
  });

  test('a download comes back from disk as it was', () {
    final d = Download('t1', 2, 30, 100, Dl.ready, src: 'https://x.test/a', part: 'a.mkv', path: 'C:/old/t1-2/a.mkv');
    final b = Download.from(jsonDecode(jsonEncode(d.json('C:/old'))), 'D:/new');
    expect((b.k, b.ep, b.st, b.src, b.part, b.path), ('t1', 2, Dl.ready, 'https://x.test/a', 'a.mkv', 'D:/new/t1-2/a.mkv'));
  });

  test('subtitles are saved next to a download, and found again', () async {
    final dir = await Directory.systemTemp.createTemp('hyflix-test');
    addTearDown(() => dir.delete(recursive: true));
    api.askSubs = (q) async => q['lang'] == 'en' ? {'text': 'hello', 'ext': 'srt', 'next': 1} : {'text': null, 'ext': null, 'next': null};
    expect((await saveSubs('m1', 0, 'en', dir, 'hyflix-en')).$2, 1);
    expect((await saveSubs('m1', 0, 'zh', dir, 'hyflix-zh')).$1, null);
    expect(await (await savedSubs(dir, 'en'))!.readAsString(), 'hello');
    expect(await savedSubs(dir, 'zh'), null);
  });

  test('a download in a chosen folder stays there', () {
    final d = Download('t1', 2, 30, 100, Dl.ready, path: 'E:/HYFLIX/t1-2/a.mkv', root: 'E:/HYFLIX');
    final b = Download.from(jsonDecode(jsonEncode(d.json('C:/usual'))), 'D:/new');
    expect((b.root, b.path), ('E:/HYFLIX', 'E:/HYFLIX/t1-2/a.mkv'));
  });

  test('only complete links are taken, and torrents only when they are on', () {
    app.torrents = 'Off';
    expect(wrongWith('https://x.test/a.mp4'), null);
    expect(wrongWith('ftp://x.test/a.mp4'), isNotNull);
    expect(wrongWith('https://x.test/a.torrent'), torrentsOff);
    app.torrents = 'Direct';
    expect(wrongWith('magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567'), null);
    expect(wrongWith('magnet:?dn=nothing'), 'This magnet link isn’t complete.');
    app.torrents = 'Off';
  });
}
