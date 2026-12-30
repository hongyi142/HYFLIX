import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'data.dart';
import 'state.dart';

// Made to be public: it only opens what the server lets anyone, or the signed-in person, use.
const server = 'https://gpyibgnovezzrquymbim.supabase.co', serverKey = 'sb_publishable_58L4n4JIBCXOQDgYumw5bw_HmTW_Cz-';

typedef Query = Map<String, String>;

/// Asks the server, and keeps the answers while the app is open.
class Api {
  /// Swapped out in tests.
  Future<Json> Function(Query q) ask = _http;
  Future<Json> Function(Query q) askSource = _source;
  Future<Json> Function(Query q) askSubs = _subs;
  Future<Json> Function(Query q) askDanmu = _danmu;

  final _got = <String, (DateTime, Json)>{};
  final _busy = <String, Future<Json>>{};
  Timer? _again;

  String _id(Query q) => Uri(queryParameters: {...q, if (app.language != 'English') 'lang': 'zh'}).query;

  Json? peek(Query q) => _got[_id(q)]?.$2;
  bool old(Query q) => DateTime.now().difference(_got[_id(q)]?.$1 ?? DateTime(0)) > const Duration(hours: 1);

  Future<Json> get(Query q) {
    final id = _id(q);
    if (_got[id] case final g? when !old(q)) return Future.value(g.$2);
    return _busy[id] ??= ask(Uri.splitQueryString(id)).then((d) {
      // The language may have changed while this was on its way.
      if (id == _id(q)) {
        _got[id] = (DateTime.now(), d);
        learn(d);
        app.update(() {});
      }
      return d;
    }).whenComplete(() {
      // Returning the removed future would make it wait for itself.
      _busy.remove(id);
    });
  }

  /// Everything about one title.
  Future<Json> title(String k) => get({'page': 'title', 'k': k});

  /// Videos and torrents from the built-in sources.
  Future<Json> source(Query q) => askSource(q);

  /// A subtitle from the internet: its text and kind, and where to go on for another one.
  Future<Json> subs(Query q) => askSubs(q);

  bool get waiting => _busy.isNotEmpty;

  /// Loads what the library mentions. Keeps trying while the connection is down.
  /// shortcut: one call per title, ask for many at once when real libraries get long.
  Future<void> need() async {
    _again?.cancel();
    var failed = false;
    await Future.wait([
      for (final k in {for (final w in app.hist) w.k, ...app.list, for (final d in app.dl.items) d.k})
        if (!titleOf(k).full) title(k).then<void>((_) {}, onError: (_) {
          failed = true;
        }),
    ]);
    if (failed && app.signedIn) _again = Timer(const Duration(seconds: 15), need);
  }

  /// Starts over, for a new language.
  void reset() {
    _got.clear();
    _busy.clear();
    forgetTitles();
    need();
  }

  void halt() => _again?.cancel();
}

final api = Api();

final _client = http.Client();

Future<Json> _http(Query q) => _fetch('tmdb', q, const Duration(seconds: 25));
Future<Json> _source(Query q) => _fetch('sources', q, const Duration(seconds: 45));
Future<Json> _subs(Query q) => _fetch('subs', q, const Duration(seconds: 60));
Future<Json> _danmu(Query q) => _fetch('danmu', q, const Duration(seconds: 90));

Future<Json> _fetch(String name, Query q, Duration limit) => () async {
  final r = await _client.get(Uri.parse('$server/functions/v1/$name').replace(queryParameters: q), headers: {'apikey': serverKey});
  if (r.statusCode != 200) throw http.ClientException('Server answered ${r.statusCode}');
  return jsonDecode(utf8.decode(r.bodyBytes)) as Json;
}().timeout(limit);
