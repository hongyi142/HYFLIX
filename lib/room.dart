/// A watch party, live between devices. Everyone plays their own copy of the
/// video; only places, presses and messages travel.
library;

import 'dart:async';
import 'dart:math';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'data.dart';
import 'fetch.dart' show Trouble;
import 'state.dart';
import 'ui.dart' show nav, openPlayer;
import 'words.dart';

/// Carries a party's messages. Swapped out in tests.
abstract class Wire {
  /// Completes once connected. [people] gets everyone there each time that changes.
  Future<void> open(void Function(List<Json>) people, void Function(Json) heard);

  /// What the others see about me.
  void show(Json me);
  Future<void> send(Json m);
  Future<void> close();
}

Wire Function(String code) newWire = _Live.new;

class _Live implements Wire {
  _Live(String code) : _c = Supabase.instance.client.channel('party:$code', opts: const RealtimeChannelConfig(private: true, enabled: true));
  final RealtimeChannel _c;
  Json? _me;
  bool _on = false;

  @override
  Future<void> open(void Function(List<Json>) people, void Function(Json) heard) {
    final ready = Completer<void>();
    _c
      ..onPresenceSync((_) => people([for (final x in _c.presenceState()) for (final p in x.presences) p.payload]))
      ..onBroadcast(event: 'm', callback: (m) => heard(m['payload'] is Map ? Json.from(m['payload']) : m))
      ..subscribe((s, e) {
        _on = s == RealtimeSubscribeStatus.subscribed;
        if (_on) {
          if (!ready.isCompleted) ready.complete();
          // Also after a dropped connection comes back.
          if (_me != null) _c.track(_me!).ignore();
        } else if (!ready.isCompleted) {
          ready.completeError(const Trouble('Can’t connect. Check your internet connection, then try again.'));
        }
      });
    return ready.future.timeout(const Duration(seconds: 15), onTimeout: () => throw const Trouble('Can’t connect. Check your internet connection, then try again.'));
  }

  @override
  void show(Json me) {
    _me = me;
    if (_on) _c.track(me).ignore();
  }

  @override
  Future<void> send(Json m) async {
    if (_on) await _c.sendBroadcastMessage(event: 'm', payload: m);
  }

  @override
  Future<void> close() async {
    await Supabase.instance.client.removeChannel(_c);
  }
}

/// "KM7X4QPR" as "KM7X 4QPR".
String spaced(String code) => code.length < 5 ? code : '${code.substring(0, 4)} ${code.substring(4)}';

/// Easy to read out: no 0, O, 1 or I.
String newCode() {
  final r = Random.secure();
  return [for (var i = 0; i < 8; i++) 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'[r.nextInt(32)]].join();
}

final room = Room();

class Room {
  Wire? _wire;
  String _me = '', _host = '';

  /// Found by its code, but not joined yet.
  Party? found;

  /// The player that is showing the party, if one is open.
  void Function(Json)? follow;

  /// Told when the host is done, instead of a notice.
  void Function()? over;
  Timer? _lost;

  /// Seconds a message takes from the host to here, half of there and back.
  double _lag = 0;
  final _watch = Stopwatch()..start();
  int? _asked;

  void _ask() {
    final now = _watch.elapsedMilliseconds;
    if (_asked != null && now - _asked! < 30000) return;
    _asked = now;
    _wire?.send({'do': 'ask', 'from': _me, 'at': now}).ignore();
  }

  String _id() => '${newCode()}${newCode()}';
  bool _joined = false;

  // ---------- Hosting

  void host(String k, int ep) {
    close();
    _me = _host = _id();
    _joined = true;
    final p = Party(k, ep, host: true, code: newCode());
    app.update(() => app.party = p);
    final w = _wire = newWire(p.code);
    w.open(_people, _heard).then((_) => _wire == w ? _show() : null, onError: (_) {
      if (_wire != w) return;
      app.leaveParty();
      app.say('Can’t connect. Check your internet connection, then try again.');
    });
  }

  /// Everyone who is waiting starts too.
  void start() {
    app.update(() => app.party!.live = true);
    _show();
  }

  void _show() {
    final p = app.party;
    if (p == null) return;
    _wire?.show({'id': _me, 'name': app.name, if (p.host) ...{'host': true, 'k': p.k, 'ep': p.ep, 'live': p.live}});
  }

  // ---------- Joining

  /// Looks behind a code without being seen. Throws when nobody hosts there.
  Future<Party> find(String code) async {
    close();
    _me = _id();
    final w = _wire = newWire(code), seen = Completer<Party>();
    try {
      await w.open((l) {
        if (_joined) return _people(l);
        for (final x in l) {
          final k = x['k'], ep = x['ep'], name = x['name'];
          // Comes from someone else's device, so nothing is taken for granted.
          if (x['host'] != true || k is! String || !RegExp(r'^[mt]\d{1,9}$').hasMatch(k) || ep is! int || ep < 0 || ep > 9999 || name is! String) continue;
          _host = '${x['id']}';
          final p = Party(k, ep, host: false, code: code, hostName: _short(name, 40))..live = x['live'] == true;
          _names(p, l);
          found = p;
          if (!seen.isCompleted) seen.complete(p);
          return;
        }
      }, _heard);
      return await seen.future.timeout(const Duration(seconds: 5), onTimeout: () => throw const Trouble('No party has this code. It may have ended.'));
    } catch (_) {
      if (_wire == w) close();
      rethrow;
    }
  }

  /// Goes in. Opens the player when it has already started.
  void accept() {
    final p = found;
    if (p == null) return;
    _joined = true;
    found = null;
    app.update(() => app.party = p);
    _show();
    if (p.live) _begin(p);
  }

  void _begin(Party p) {
    app.update(() => p.live = true);
    nav.currentState!.popUntil((r) => r.isFirst);
    openPlayer(nav.currentContext!, p.k, p.ep);
  }

  // ---------- While it runs

  static String _short(String s, int n) => s.trim().isEmpty ? 'HYFLIX' : s.trim().characters(n);

  void _names(Party p, List<Json> l) {
    final seen = <String>{_me, _host};
    p.people = [if (!p.host) p.hostName, for (final x in l) if (seen.add('${x['id']}')) _short('${x['name']}', 40)];
  }

  void _people(List<Json> l) {
    final p = app.party;
    if (p == null) return;
    app.update(() => _names(p, l));
    if (p.host) return;
    final h = l.where((x) => x['id'] == _host).firstOrNull;
    if (h == null) {
      // The host's connection may only have dropped for a moment.
      _lost ??= Timer(const Duration(seconds: 30), _ended);
      return;
    }
    _lost?.cancel();
    _lost = null;
    if (h['live'] == true && !p.live) _begin(p);
  }

  /// Tells the others what I did: play, pause, seek, episode, or beat for the host's steady clock.
  void tell(String what, double t, bool playing) {
    final p = app.party;
    if (p == null || _wire == null) return;
    if (what == 'episode' && p.host) _show();
    _wire!.send({'do': what, 'from': _me, 'name': app.name, 't': t, 'playing': playing, 'ep': p.ep}).ignore();
  }

  void say(String text) {
    final s = _short(text, 500);
    app.update(() => app.party!.said.add(Line(app.name, s, me: true)));
    _wire?.send({'do': 'say', 'from': _me, 'name': app.name, 'text': s}).ignore();
  }

  void _heard(Json m) {
    final p = app.party, from = '${m['from']}';
    if (p == null || from == _me) return;
    final name = _short('${m['name']}', 40);
    switch (m['do']) {
      case 'say':
        if (m['text'] is String) app.update(() => p.said.add(Line(name, _short(m['text'], 500))));
      case 'end':
        if (from == _host) _ended();
      case 'ask':
        if (p.host) _wire?.send({'do': 'answer', 'from': _me, 'to': from, 'at': m['at']}).ignore();
      case 'answer':
        final at = m['at'];
        if (from != _host || m['to'] != _me || at != _asked) return;
        final way = _watch.elapsedMilliseconds - _asked!;
        // A slow one says more about a bad moment than about the distance.
        if (way < 3000) _lag = way / 2000;
      case final what when const ['play', 'pause', 'seek', 'episode', 'beat'].contains(what):
        final t = m['t'], ep = m['ep'];
        if (t is! num || !t.isFinite || t < 0 || ep is! int || ep < 0 || ep > 9999) return;
        if (what == 'beat' && from != _host) return;
        if (what == 'beat') _ask();
        // One that isn't in this list would leave everyone waiting for it.
        final all = episodesOf(p.k).length;
        if (p.k[0] == 'm' ? ep != 0 : ep == 0 || all > 0 && ep > all) return;
        // A beat sent just before a change of episode is old news. The player sorts that out.
        if (p.ep != ep && (what != 'beat' || follow == null)) {
          app.update(() => p.ep = ep);
          if (p.host) _show();
        }
        final on = m['playing'] == true;
        // The video went on while this was on its way.
        follow?.call({...m, 'name': name, 't': t + (on ? _lag : 0.0), 'playing': on});
    }
    if (p.said.length > 300) p.said.removeRange(0, 100);
  }

  /// A line in the chat about what happened.
  void note(String text) => app.update(() => app.party?.said.add(Line('', text)));

  void _ended() {
    final p = app.party;
    if (p == null || p.host) return;
    if (over != null) return over!();
    app.leaveParty();
    app.say(tx('${p.hostName} ended the party', '${p.hostName}结束了一起看'));
  }

  void close() {
    final w = _wire, wasHost = app.party?.host ?? false;
    _wire = null;
    _joined = false;
    found = null;
    _lost?.cancel();
    _lost = null;
    _lag = 0;
    _asked = null;
    if (w == null) return;
    () async {
      try {
        if (wasHost) await w.send({'do': 'end', 'from': _me});
      } finally {
        await w.close();
      }
    }().ignore();
  }
}

extension on String {
  /// The first [n] letters, without cutting an emoji in half.
  String characters(int n) => runes.length <= n ? this : String.fromCharCodes(runes.take(n));
}
