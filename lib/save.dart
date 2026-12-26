/// Keeps the library and settings with the account, and a copy on this device
/// for when there is no connection.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'api.dart';
import 'data.dart';
import 'state.dart';

typedef Items = Map<String, Json>;

/// The same text for the same content, whatever order the server returns it in.
String _flat(dynamic x) => switch (x) {
  Map() => '{${[for (final k in [...x.keys]..sort()) '${jsonEncode(k)}:${_flat(x[k])}'].join(',')}}',
  List() => '[${x.map(_flat).join(',')}]',
  num() => '${x.toDouble()}',
  _ => jsonEncode(x),
};
bool alike(Json? a, Json? b) => _flat(a) == _flat(b);

/// Joins what changed here and elsewhere since [base], the last time both agreed.
Items merge(Items here, Items base, Items there) {
  final out = <String, Json>{};
  for (final id in {...here.keys, ...there.keys}) {
    final h = here[id], b = base[id], t = there[id];
    // Changed on both sides: the later one, and a change beats a removal.
    final Json? x = alike(h, b)
        ? t
        : alike(t, b) || t == null
        ? h
        : h == null || (t['at'] ?? 0) > (h['at'] ?? 0)
        ? t
        : h;
    if (x != null) out[id] = x;
  }
  return out;
}

final saver = Saver();

class Saver {
  String? _who;
  File? _file;

  /// What the server had when we last spoke.
  Items _base = {};
  Timer? _soon, _later;
  bool _busy = false, _again = false;
  SupabaseClient get _db => Supabase.instance.client;

  /// Shows the copy on this device at once, then catches up with the account.
  Future<void> start(String who) async {
    close();
    _who = who;
    // Settings nobody touched must not win from the ones in the account.
    _base = app.keep();
    final at = await getApplicationSupportDirectory();
    if (_who != who) return;
    final f = File('${at.path}/library-$who.json');
    try {
      if (await f.exists()) {
        final j = jsonDecode(await f.readAsString()) as Json;
        if (_who != who) return;
        Items items(dynamic x) => {for (final e in (x as Json).entries) e.key: e.value as Json};
        app.restore(items(j['now']), items(j['here']));
        _base = items(j['base']);
      }
    } catch (_) {} // A damaged copy is replaced by the account's.
    if (_who != who) return;
    _file = f;
    app.addListener(_changed);
    api.need();
    await sync();
  }

  void _changed() {
    _soon ??= Timer(const Duration(seconds: 1), () {
      _soon = null;
      _write();
      if (!_same(app.keep(), _base)) _later ??= Timer(const Duration(seconds: 2), sync);
    });
  }

  bool _same(Items a, Items b) => a.length == b.length && a.entries.every((e) => alike(e.value, b[e.key]));

  void _write() {
    final f = _file;
    if (f == null) return;
    try {
      f.parent.createSync(recursive: true);
      // Swapped in whole, so a crash halfway can't damage it.
      File('${f.path}.new')
        ..writeAsStringSync(jsonEncode({'now': app.keep(), 'base': _base, 'here': app.keepHere()}))
        ..renameSync(f.path);
    } on FileSystemException {
      // Tried again with the next change.
    }
  }

  /// Takes in what changed on other devices, and sends what changed here.
  Future<void> sync() async {
    _later?.cancel();
    _later = null;
    final who = _who;
    if (who == null || _file == null) return;
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    try {
      final there = <String, Json>{};
      for (var from = 0; ; from += 1000) {
        final rows = await _db.from('saved').select('id, data').order('id').range(from, from + 999);
        if (_who != who) return;
        for (final r in rows) {
          // Kinds from a newer version of the app are left alone.
          if (AppState.kinds.contains((r['id'] as String).split('/').first)) there[r['id']] = r['data'];
        }
        if (rows.length < 1000) break;
      }
      final here = app.keep(), all = merge(here, _base, there);
      if (!_same(all, here)) {
        app.restore(all);
        api.need();
      }
      final now = app.keep();
      final send = [for (final e in now.entries) if (!alike(e.value, there[e.key])) {'id': e.key, 'data': e.value}], gone = [for (final id in there.keys) if (!now.containsKey(id)) id];
      for (var i = 0; i < send.length; i += 200) {
        await _db.from('saved').upsert(send.skip(i).take(200).toList());
      }
      for (var i = 0; i < gone.length; i += 50) {
        await _db.from('saved').delete().inFilter('id', gone.skip(i).take(50).toList());
      }
      if (_who != who) return;
      _base = now;
      _write();
    } catch (_) {
      // No connection. What changed here is safe on this device until there is one.
      if (_who == who) _later ??= Timer(const Duration(seconds: 30), sync);
    } finally {
      _busy = false;
      if (_again) {
        _again = false;
        sync().ignore();
      }
    }
  }

  /// Stops following the app. What isn't sent yet goes with the next sign-in here.
  void close({bool forget = false}) {
    app.removeListener(_changed);
    _soon?.cancel();
    _later?.cancel();
    _soon = _later = null;
    if (forget) {
      try {
        _file?.deleteSync();
      } on FileSystemException {
        // Nothing was written yet.
      }
    } else {
      _write();
    }
    _who = null;
    _file = null;
  }
}
