import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'data.dart';
import 'state.dart';

// Made to be public: it only opens what the server lets anyone, or the signed-in person, use.
const server = 'https://gpyibgnovezzrquymbim.supabase.co', serverKey = 'sb_publishable_58L4n4JIBCXOQDgYumw5bw_HmTW_Cz-';

typedef Query = Map<String, String>;

/// Asks the server, and keeps the answers while the app is open.
class Api {
  /// Swapped out in tests.
  Future<Json> Function(Query q) ask = _http;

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

final _client = HttpClient()..connectionTimeout = const Duration(seconds: 10);

Future<Json> _http(Query q) => () async {
  final r = await (await _client.getUrl(Uri.parse('$server/functions/v1/tmdb').replace(queryParameters: q))..headers.set('apikey', serverKey)).close();
  final body = await r.transform(utf8.decoder).join();
  if (r.statusCode != 200) throw HttpException('Server answered ${r.statusCode}');
  return jsonDecode(body) as Json;
}().timeout(const Duration(seconds: 25));
