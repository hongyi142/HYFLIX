import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyflix/remote.dart';
import 'package:hyflix/engine.dart';
import 'package:hyflix/fetch.dart';
import 'package:hyflix/torrent.dart';
import 'package:hyflix/account.dart';
import 'package:hyflix/api.dart';
import 'package:hyflix/danmu.dart';
import 'package:hyflix/data.dart';
import 'package:hyflix/load.dart' show many;
import 'package:hyflix/main.dart';
import 'package:hyflix/room.dart';
import 'package:hyflix/save.dart';
import 'package:hyflix/screens/party.dart';
import 'package:hyflix/screens/player.dart';
import 'package:hyflix/source.dart';
import 'package:hyflix/state.dart';
import 'package:hyflix/ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;
import 'fake.dart';

const sizes = {'phone': Size(390, 844), 'tablet': Size(820, 1180), 'small desktop': Size(1024, 700), 'desktop': Size(1440, 900)};

Future<void> start(WidgetTester t, Size s, {bool fresh = false}) async {
  t.view
    ..physicalSize = s
    ..devicePixelRatio = 1;
  addTearDown(t.view.reset);
  // Computers are drawn smaller than phones and tablets.
  zoom = s.width >= 1024 ? .87 : 1;
  addTearDown(() => app.language = 'English');
  api
    ..ask = fake
    ..askSubs = ((_) async => {'text': null, 'ext': null, 'next': null})
    ..reset();
  newEngine = FakeEngine.new;
  newWire = FakeWire.new;
  // Sample downloads stay as they are.
  fetch = (_, _, _, _) => Completer<String>().future;
  app.torrents = 'Off';
  app.parts.clear();
  app.found.clear();
  findSource = (_, _, {fresh = false}) async => null;
  findVodSource = (_, _, {fresh = false}) async => null;
  findTorrent = (_, _, _, _, _, {String? hint}) async => throw const Trouble('No torrent for this test.');
  FakeEngine.opened.clear();
  app.mine.clear();
  app.videos
    ..clear()
    ..addAll({('t90761', 12): 'https://x.test/12.mp4', ('t225008', 2): 'https://x.test/2.mp4'});
  app
    ..party = null
    ..advancedFilters = false
    ..signIn(fresh: fresh);
  await t.pumpWidget(const Hyflix());
  await t.pump(const Duration(seconds: 1));
}

/// Looks for English the app wrote itself. Titles, people and brands may stay.
void noEnglish() {
  const fine = ['HYFLIX', 'TorBox', 'Bangumi', 'Hana Lin', 'hana@example.com', 'KM7X', 'QPR', 'Mei', 'Jon', 'Ana', 'You', 'Google', 'TMDB', 'API', 'Wi-Fi', 'GB', 'MB', 'https', 'zzz', 'MV',
    'Dark', 'The Further Mis-Adventures of the Lighthouse Keeper’s Daughter', 'Line Nine', 'Three Thousand Years of Waiting for Rain', 'Tonight the doors open there.', 'The Borrowed Name', 'A servant answers to a title that was never hers.',
    'Mara  Venn-Adeyo', 'Captain Ilse Roe of the Northern Watch', 'Noor Halvorsen', 'That lantern was lit for me.', 'the'];
  final left = <String>{};
  for (final w in find.byType(RichText).evaluate()) {
    var s = (w.widget as RichText).text.toPlainText();
    for (final f in fine) {
      s = s.replaceAll(f, '');
    }
    if (RegExp('[A-Za-z]{2}').hasMatch(s) && s != 'English') left.add(s);
  }
  expect(left, isEmpty);
}

/// Jon hosts a party at KM7X4QPR.
class FakeWire implements Wire {
  FakeWire(this.code) {
    last = this;
  }
  static FakeWire? last;
  final String code;
  late void Function(List<Json>) here;
  late void Function(Json) heard;
  final sent = <Json>[];
  void jon({bool live = false}) => here([{'id': 'j', 'name': 'Jon', 'host': true, 'k': 't90761', 'ep': 12, 'live': live}]);
  @override
  Future<void> open(void Function(List<Json>) people, void Function(Json) heard) async {
    here = people;
    this.heard = heard;
    if (code == 'KM7X4QPR') jon();
  }

  @override
  void show(Json me) {}
  @override
  Future<void> send(Json m) async => sent.add(m);
  @override
  Future<void> close() async {}
}

/// One account, mei@example.com with "lantern-9". The code is always 12345678.
class FakeAccount extends Account {
  String pass = 'lantern-9', who = '';
  final calls = <String>[];
  @override
  bool get hasPassword => true;
  @override
  void enter() => app.signIn(fresh: true, name: 'Mei', email: who);
  @override
  Future<void> signIn(String email, String password) async {
    if (email == 'new@example.com') throw const AuthException('', code: 'email_not_confirmed');
    if (email != 'mei@example.com' || password != pass) throw const AuthException('', code: 'invalid_credentials');
    who = email;
  }
  @override
  Future<bool> signUp(String name, String email, String password) async => (who = email) != 'mei@example.com';
  @override
  Future<void> confirm(String email, String code) async => code == '12345678' ? null : throw const AuthException('', code: 'otp_expired');
  @override
  Future<void> sendAgain(String email) async => calls.add('again $email');
  @override
  Future<void> forgot(String email) async => calls.add('forgot $email');
  @override
  Future<void> reset(String email, String code, String password) async {
    await confirm(who = email, code);
    pass = password;
  }
  @override
  Future<void> changePassword(String password, String next) async {
    await signIn('mei@example.com', password);
    pass = next;
  }
  @override
  void speak() {}
  @override
  void signOut() => app.signOut();
}

/// Plays 45 minutes of nothing, one second at a time. A link with "bad" in it doesn't open.
class FakeEngine extends Engine {
  static FakeEngine? last;
  static final opened = <String>[];
  late final Timer _tick;
  List<Track?> picked = const [];
  double rate = 1;
  @override
  void open(String src, double from, {bool slow = false}) {
    last = this;
    opened.add(src);
    if (src.contains('bad')) failed = true;
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (failed || !playing || ended) return;
      t = math.min(t + 1, dur);
      ended = t >= dur;
      notifyListeners();
    });
    if (failed) return scheduleMicrotask(notifyListeners);
    dur = 2700;
    t = dur * from / 100;
    buffering = false;
    pictures = const [Track('1', height: 1080)];
    subs = const [Track('1', lang: 'chi', title: '繁體'), Track('2', lang: 'chi', title: '简体'), Track('3', lang: 'eng')];
    lines = const ['That lantern was lit for me.', '那盏灯是为我点的。'];
  }
  @override
  void play() { playing = true; notifyListeners(); }
  @override
  void pause() { playing = false; notifyListeners(); }
  @override
  void seek(double to) { t = to; ended = false; notifyListeners(); }
  @override
  void speed(double x) => rate = x;
  @override
  void volume(double x) {}
  @override
  void delaySubs(double seconds) {}
  @override
  void pickSubs(Track? first, Track? second) => picked = [first, second];
  @override
  Future<void> addSubs(String path, String lang, String title) async {
    subs = [...subs, Track('${subs.length + 1}', lang: lang, title: title)];
    notifyListeners();
  }
  @override
  void pickAudio(Track? x) {}
  @override
  void pickPicture(Track? x) {}
  @override
  Widget view() => const ColoredBox(color: Color(0xff223344));
  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }
}

/// Stops timers so nothing is left running after a test.
Future<void> finish(WidgetTester t) async {
  app.toast.value = null;
  app.leaveParty();
  app.halt();
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 1));
}

void main() {
  setUp(() => account = FakeAccount());
  // The default test font is far wider than the real one.
  setUpAll(() => (FontLoader('Inter')..addFont(rootBundle.load('assets/fonts/Inter-Variable.ttf'))).load());

  test('downloads run one at a time and come back in order', () async {
    final jobs = <String, Completer<String>>{};
    fetch = (d, _, _, _) => (jobs[d.k] = Completer()).future;
    final d = Downloads()..add('a', 1, 'https://x.test/a.mp4');
    d.add('b', 1, 'https://x.test/b.mp4');
    Future<void> settle() => Future.delayed(Duration.zero);
    await settle();
    expect(d.items.map((x) => x.st), [Dl.downloading, Dl.waiting]);
    jobs['a']!.complete('a.mp4');
    await settle();
    expect(d.items.map((x) => x.st), [Dl.ready, Dl.downloading]);
    expect(d.ready('a', 1)!.path, 'a.mp4');
    final gone = [(1, d.items[1])];
    d.remove([d.items[1]]);
    d
      ..add('c', 1, 'https://x.test/c.mp4')
      ..restore(gone);
    expect(d.items.map((x) => x.k), ['a', 'b', 'c']);
    expect(d.items.where((x) => x.st == Dl.downloading).length, 1);
    d.press([d.items[2]]);
    expect(d.items.map((x) => x.st), [Dl.ready, Dl.downloading, Dl.paused]);
    // One that was stopped can't finish by itself, and a new one waits until it has let go.
    jobs['b']!.completeError(const Trouble('This link no longer works.'));
    await settle();
    await settle();
    jobs['b']!.completeError(const Trouble('This link no longer works.'));
    await settle();
    expect((d.items[1].st, d.items[1].note), (Dl.failed, 'This link no longer works.'));
    d.stop();
  });

  test('titles keep what is known, and episodes are numbered through', () {
    forgetTitles();
    learn(full('t95480'));
    learn({'items': [{...title('t95480'), 'name': 'New name'}]});
    expect((titleOf('t95480').name, titleOf('t95480').full), ('New name', true));
    expect((epShort('t95480', 21), epLong('t95480', 3)), ('S2, E1', 'Season 1, episode 3'));
    expect((epShort('t95480', 999), minutesOf('t95480', 999), minutesOf('m5', 0)), ('E999', 45, 100));
    expect(episodesOf('t95480')[3].name, 'Episode 4');
    final now = DateTime(2026, 3, 29, 23);
    expect([for (final d in [0, -1, 1, -3, -20]) dayOf(DateTime(2026, 3, 29 + d), now)], ['today', 'yesterday', 'tomorrow', '3 days ago', '9 Mar']);
    expect(many(33114), '33,114');
  });

  testWidgets('no connection says so, and Try again works', (t) async {
    await start(t, sizes['desktop']!);
    api.ask = (_) async => throw 'offline';
    api.reset();
    app.go(Section.shows);
    // A new page comes a frame after its button lights up.
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Can’t load titles').hitTestable(), findsOneWidget);
    api.ask = fake;
    await t.tap(find.text('Try again').hitTestable());
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('New Episodes').hitTestable(), findsOneWidget);
    await finish(t);
  });

  testWidgets('filters narrow a page, and a shelf opens its region', (t) async {
    await start(t, sizes['desktop']!);
    Query? last;
    api.ask = (q) {
      if (q['page'] == 'list') last = q;
      return fake(q);
    };
    Future<void> wait() async {
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(seconds: 1));
    }

    app.go(Section.shows);
    await wait();
    await t.tap(find.text('Korean').hitTestable().first);
    await wait();
    expect((last!['genre'], last!['region']), ('All', 'South Korea'));
    app.update(() => app.advancedFilters = true);
    await wait();
    await t.tap(find.text('Clear filters').hitTestable());
    await wait();
    await t.tap(find.text('Variety').hitTestable());
    await wait();
    expect((last!['type'], last!['genre']), ('Variety', 'All'));
    await t.tap(find.text('Romance').hitTestable());
    await t.tap(find.text('Hong Kong').hitTestable());
    await t.tap(find.text('2025').hitTestable());
    await wait();
    expect([last!['type'], last!['genre'], last!['region'], last!['year']], ['Shows', 'Romance', 'Hong Kong', '2025']);
    await t.tap(find.text('Clear filters').hitTestable());
    await wait();
    expect(find.text('New Episodes').hitTestable(), findsOneWidget);
    // A year has no place in the simple row, so turning Advanced off lets go of it.
    await t.tap(find.text('2025').hitTestable());
    await wait();
    app.update(() => app.advancedFilters = false);
    await wait();
    expect(find.text('New Episodes').hitTestable(), findsOneWidget);
    await finish(t);
  });

  testWidgets('search waits for typing, categories open and load more', (t) async {
    await start(t, sizes['desktop']!);
    var calls = 0;
    api.ask = (q) => () {
      if (q['page'] == 'search') calls++;
      return fake(q);
    }();
    app.go(Section.search);
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    await t.enterText(find.byType(TextField).hitTestable(), 'zz');
    await t.pump(const Duration(milliseconds: 100));
    await t.enterText(find.byType(TextField).hitTestable(), 'zzz');
    await t.pump(const Duration(milliseconds: 500));
    await t.pump();
    expect((calls, find.text('No titles match “zzz”').evaluate().length), (1, 1));
    await t.enterText(find.byType(TextField).hitTestable(), '');
    await t.pump();
    await t.tap(find.text('Drama').hitTestable());
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    final before = find.byType(Poster).evaluate().length;
    await t.drag(find.byType(Poster).hitTestable().first, const Offset(0, -20000));
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(Poster).evaluate().length, greaterThan(before));
    await finish(t);
  });

  testWidgets('a show asks which episodes to download', (t) async {
    await start(t, sizes['desktop']!);
    app.dl.set([]);
    app.hist.removeWhere((w) => w.k == 't95480');
    app.videos[('t95480', 1)] = 'https://x.test/1.mp4';
    openTitle(nav.currentContext!, 't95480');
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.bySemanticsLabel('Download'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    // The next one is chosen already.
    expect(find.text('Download S1, E1'), findsOneWidget);
    await t.tap(find.text('Whole season'));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Download 20 episodes'), findsOneWidget);
    await t.tap(find.text('Next 5'));
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('Download 5 episodes'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    // Only the first has a video, so the rest are asked for together.
    expect(app.dl.items.map((d) => d.ep), [1]);
    expect(find.text('Choose a video for 4 episodes'), findsOneWidget);
    await t.enterText(find.byType(TextField).hitTestable(), 'magnet:?xt=urn:btih:abc');
    app.torrents = 'TorBox';
    await t.tap(find.text('Download link'));
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    expect(app.dl.items.map((d) => d.ep), [1, 2, 3, 4, 5]);
    expect((app.dl.shared(app.dl.items[0]), app.dl.shared(app.dl.items[1])), (false, true));
    // One video can't stand for all of them.
    expect(partFor(const [Part(0, 'Dark.S01E03.mkv', 1)], 't95480', 3, null, pack: true).id, 0);
    expect(() => partFor(const [Part(0, 'Dark.S01E03.mkv', 1)], 't95480', 4, null, pack: true), throwsA(isA<Trouble>()));
    app.dl.set([]);
    await finish(t);
  });

  for (final (cn, MapEntry(key: size0, value: size)) in [for (final cn in [false, true]) for (final e in sizes.entries) (cn, e)]) {
    final name = '$size0${cn ? ' in Chinese' : ''}';
    testWidgets('every screen fits on $name', (t) async {
      app.language = cn ? '简体中文' : 'English';
      await start(t, size);
      Future<void> look() async {
        await t.pump(const Duration(milliseconds: 700));
        if (cn) noEnglish();
      }
      for (final s in Section.values) {
        app.go(s);
        await look();
      }
      app.update(() => app.advancedFilters = true);
      for (final s in [Section.movies, Section.shows, Section.anime]) {
        app.go(s);
        await look();
      }
      app.update(() => app.advancedFilters = false);
      app.go(Section.search);
      await look();
      await t.enterText(find.byType(TextField).hitTestable().first, 'the');
      await look();
      app.go(Section.library);
      for (final h in [tr('Downloads'), tr('My List'), tx('History', '观看记录')]) {
        await look();
        await Scrollable.ensureVisible(t.element(find.bySemanticsLabel(h).first), alignment: .5);
        await t.pump();
        await t.tap(find.bySemanticsLabel(h).first);
        await look();
        await t.tap(find.text(tr('Edit')));
        await look();
        await t.tap(find.text(tr('Done')));
        await look();
        await t.tap(find.bySemanticsLabel(tr('View as list')));
        await look();
        await t.tap(find.bySemanticsLabel(tr('View as grid')));
        app.stepBack[Section.library]!();
      }
      app.go(Section.settings);
      for (final x in ['Account', 'Playback', 'Sources', 'Subtitles', 'Filters', 'Add-ons', 'Downloads', 'Language']) {
        await look();
        await t.tap(find.bySemanticsLabel(RegExp('^${tr(x)}')).first);
        await look();
        app.stepBack[Section.settings]!();
      }
      for (final k in ['t90761', 'm396535', 't95480', 't1']) {
        openTitle(nav.currentContext!, k);
        await look();
        await look();
        nav.currentState!.pop();
        await look();
      }
      final party = app.party = Party('t90761', 12, host: false, code: 'KM7X4QPR', hostName: 'Jon')..people = ['Jon', 'Mei'];
      for (final v in PartyView.values) {
        nav.currentState!.push(pageRoute(PartyPage(v, was: party)));
        await look();
        await look();
        nav.currentState!.pop();
        await look();
      }
      await finish(t);
    });

    testWidgets('player fits on $name', (t) async {
      app.language = cn ? '简体中文' : 'English';
      for (final s in [size, if (size0 == 'phone') size.flipped]) {
        await start(t, s);
        openPlayer(nav.currentContext!, 't90761', 12);
        await t.pump();
        await t.pump(const Duration(milliseconds: 600));
        for (final b in ['Subtitles', 'Quality', 'Episodes']) {
          await t.tap(find.bySemanticsLabel(tr(b)).hitTestable().first);
          await t.pump(const Duration(milliseconds: 400));
          expect(find.text(tr(b == 'Subtitles' ? 'Style and timing' : b == 'Quality' ? 'Speed' : 'Playing now')), findsOneWidget);
          await t.sendKeyEvent(LogicalKeyboardKey.escape);
          await t.pump(const Duration(milliseconds: 400));
        }
        await t.tap(find.bySemanticsLabel(tr('Watch together')).hitTestable());
        FakeWire.last!
          ..here([{'id': 'a', 'name': 'Ana'}])
          ..heard({'do': 'say', 'from': 'a', 'name': 'Ana', 'text': 'zzz'});
        await t.pump();
        await t.pump(const Duration(milliseconds: 600));
        expect(find.text('zzz'), findsOneWidget);
        await finish(t);
      }
    });

    testWidgets('sign in fits on $name', (t) async {
      app.language = cn ? '简体中文' : 'English';
      await start(t, size);
      app.signOut();
      await t.pump(const Duration(seconds: 1));
      await t.tap(find.text(tr('Create account')).first);
      await t.pump(const Duration(seconds: 1));
      await t.ensureVisible(find.text(tr('Create account')).last);
      await t.tap(find.text(tr('Create account')).last);
      await t.pump();
      expect(find.text(tr('Enter your email.')), findsOneWidget);
      await finish(t);
    });
  }

  testWidgets('accounts: sign up, wrong password, forgotten password, change it', (t) async {
    final me = FakeAccount();
    account = me;
    await start(t, sizes['desktop']!);
    app.signOut();
    Future<void> go(String button) async {
      await t.pump(const Duration(milliseconds: 600));
      await t.ensureVisible(find.text(button).last);
      await t.tap(find.text(button).last);
      await t.pump(const Duration(milliseconds: 600));
    }
    Future<void> fill(List<String> l) async {
      await t.pump(const Duration(milliseconds: 600));
      for (final (i, x) in l.indexed) {
        await t.enterText(find.byType(TextField).hitTestable().at(i), x);
      }
    }
    // A taken email says so, a new one asks for the code.
    await go('Create account');
    await fill(['Ada', 'mei@example.com', 'long enough']);
    await go('Create account');
    expect(find.text('This email already has an account.'), findsOneWidget);
    await fill(['Ada', 'ada@example.com', 'long enough']);
    await go('Create account');
    await fill(['11111111']);
    await go('Confirm');
    expect(find.text('That code is wrong or has expired.'), findsOneWidget);
    await fill(['12345678']);
    await go('Confirm');
    await go('Start watching');
    expect((app.signedIn, app.email), (true, 'ada@example.com'));
    account.signOut();

    // Never confirmed: goes back to asking for the code.
    await fill(['new@example.com', 'whatever']);
    await go('Sign in');
    expect((find.text('Check your email').evaluate().length, me.calls.last), (1, 'again new@example.com'));
    await go('Sign in');

    await fill(['mei@example.com', 'wrong']);
    await go('Sign in');
    expect((app.signedIn, find.text('That email and password don’t match.').evaluate().length), (false, 1));
    await go('reset your password');
    await go('Send code');
    await fill(['12345678', 'new lantern']);
    await go('Save and sign in');
    expect((app.signedIn, me.pass), (true, 'new lantern'));

    app.go(Section.settings);
    await t.pumpAndSettle();
    await t.tap(find.bySemanticsLabel('Change password'));
    await fill(['wrong', 'third lantern']);
    await go('Save');
    expect(find.text('That password isn’t right.'), findsOneWidget);
    await fill(['new lantern', 'third lantern']);
    await go('Save');
    expect(me.pass, 'third lantern');
    await finish(t);
  });

  test('a name is always found', () {
    expect(nameFrom({'name': ' Mei '}, 'a@b.c'), 'Mei');
    expect(nameFrom({'full_name': 'Mei Tan'}, 'a@b.c'), 'Mei Tan');
    expect(nameFrom({'name': ' '}, 'mei@b.c'), 'mei');
  });

  testWidgets('add-ons are off until switched on in Settings', (t) async {
    await start(t, sizes['phone']!);
    expect(find.text('New Chinese Animation'), findsNothing);
    app.go(Section.settings);
    await t.pumpAndSettle();
    await t.tap(find.text('Add-ons'));
    await t.pumpAndSettle();
    await t.tap(find.text('Bangumi'));
    await t.ensureVisible(find.text('Danmu'));
    await t.pumpAndSettle();
    await t.tap(find.text('Danmu'));
    await t.pumpAndSettle();
    expect((app.bangumi, app.danmu, app.keep()['set']!['danmu']), (true, true, true));
    app.go(Section.home);
    await t.pumpAndSettle();
    expect(find.text('New Chinese Animation'), findsOneWidget);
    app.update(() => app.bangumi = app.danmu = false);
    await finish(t);
  });

  testWidgets('danmu fly over the video and can be hidden in its menu', (t) async {
    await start(t, sizes['phone']!);
    api.askDanmu = (q) async => {'lines': [for (var i = 0; i < 1400; i++) [i * 2, 0xffffff, '前方高能 $i']]};
    app.danmu = true;
    openPlayer(nav.currentContext!, 't90761', 12);
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(seconds: 1));
    }
    expect(find.byType(Danmu), findsOneWidget);
    await t.tapAt(const Offset(40, 300));
    await t.pump(const Duration(seconds: 1));
    if (find.bySemanticsLabel('Subtitles').evaluate().isEmpty) await t.pump(const Duration(seconds: 1));
    await t.tap(find.bySemanticsLabel('Subtitles').first);
    await t.pump(const Duration(seconds: 1));
    await t.ensureVisible(find.text('Style and timing'));
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('Style and timing'));
    await t.pump(const Duration(seconds: 1));
    final before = t.widget<Danmu>(find.byType(Danmu));
    for (final x in [find.text('Large').last, find.text('50%')]) {
      await t.ensureVisible(x);
      await t.pump(const Duration(seconds: 1));
      await t.tap(x);
      await t.pump(const Duration(seconds: 1));
    }
    final after = t.widget<Danmu>(find.byType(Danmu));
    expect(after.z / before.z, closeTo(1.3, .01));
    expect(after.opacity, .5);
    expect((app.keep()['set']!['danmuSize'], app.keep()['set']!['danmuOpacity']), ('Large', '50%'));
    app.danmuSize = 'Medium';
    app.danmuOpacity = '75%';
    await t.ensureVisible(find.text('Style and timing'));
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('Style and timing'));
    await t.pump(const Duration(seconds: 1));
    await t.ensureVisible(find.text('1400 comments'));
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('1400 comments'));
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(Danmu), findsNothing);
    app.danmu = false;
    await finish(t);
  });

  testWidgets('phone tab bar marks the current tab', (t) async {
    await start(t, sizes['phone']!);
    await t.tap(find.text('Library'));
    await t.pump();
    bool on(String n) => t.widget<Tap>(find.ancestor(of: find.text(n), matching: find.byType(Tap)).last).on!;
    expect((on('Home'), on('Library')), (false, true));
    await finish(t);
  });

  testWidgets('a menu opens from its button and picks an option', (t) async {
    await start(t, sizes['phone']!);
    openTitle(nav.currentContext!, 't95480');
    await t.pumpAndSettle();
    final b = find.bySemanticsLabel(RegExp('^Showing ')).first;
    await Scrollable.ensureVisible(t.element(b), alignment: .5);
    await t.pumpAndSettle();
    await t.tap(b);
    await t.pumpAndSettle();
    expect(find.text('Season 2'), findsOneWidget);
    await t.tap(find.text('Season 2'));
    await t.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp('^Showing Season 2')), findsOneWidget);
    await finish(t);
  });

  testWidgets('a new account starts empty', (t) async {
    await start(t, sizes['desktop']!, fresh: true);
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Popular Right Now'), findsOneWidget);
    app.go(Section.library);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Your library starts here'), findsOneWidget);
    await finish(t);
  });

  testWidgets('removing from My List can be undone in place', (t) async {
    await start(t, sizes['desktop']!);
    final before = [...app.list];
    app.go(Section.library);
    await t.pumpAndSettle();
    await Scrollable.ensureVisible(t.element(find.bySemanticsLabel('My List').first), alignment: .5);
    await t.pumpAndSettle();
    await t.tap(find.bySemanticsLabel('My List').first);
    await t.pumpAndSettle();
    await t.tap(find.text('Edit'));
    await t.pump();
    await t.tap(find.bySemanticsLabel(RegExp('^Select ')).at(2));
    await t.pump();
    await t.tap(find.text('Remove'));
    await t.pump(const Duration(milliseconds: 400));
    expect(app.list.length, before.length - 1);
    await t.tap(find.text('Undo'));
    expect(app.list, before);
    await finish(t);
  });

  testWidgets('lists only the subtitles and sound this video has', (t) async {
    addTearDown(() => app.sub = 'Both');
    await start(t, sizes['desktop']!);
    app.sub = 'Both';
    openPlayer(nav.currentContext!, 't90761', 12);
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    await t.tap(find.bySemanticsLabel('Subtitles').first);
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    for (final x in ['Off', 'English', 'Simplified Chinese', 'Traditional Chinese', 'English and Chinese']) {
      expect(find.text(x), findsOneWidget, reason: x);
    }
    await t.tap(find.text('Traditional Chinese'));
    await t.pump();
    expect(FakeEngine.last!.picked.first?.id, '1');
    await t.tap(find.text('English'));
    await t.pump();
    expect((FakeEngine.last!.picked.first?.id, app.sub), ('3', 'English'));
    await t.tap(find.text('Audio'));
    await t.pump();
    expect(find.text('Original audio'), findsOneWidget);
    expect(find.text('English dub'), findsNothing);
    // One language is left, so there is nothing to show together.
    FakeEngine.last!
      ..subs = const [Track('3', lang: 'eng')]
      ..notifyListeners();
    await t.tap(find.text('Subtitles').last);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('English and Chinese'), findsNothing);
    expect(find.text('Simplified Chinese'), findsNothing);
    await finish(t);
  });

  testWidgets('cover box moves, stays inside the video and is kept per show', (t) async {
    app.covers.clear();
    await start(t, sizes['desktop']!);
    openPlayer(nav.currentContext!, 't90761', 12);
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    await t.tap(find.bySemanticsLabel('Subtitles').first);
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text('Style and timing'));
    await t.pump();
    await t.tap(find.bySemanticsLabel('Cover built-in subtitles').last);
    await t.pump();
    await t.ensureVisible(find.text('Move or resize the box'));
    await t.pumpAndSettle();
    await t.tap(find.text('Move or resize the box'));
    await t.pump(const Duration(milliseconds: 400));
    final b = app.coverFor('t90761'), y = b.y;
    await t.dragFrom(const Offset(720, 760), const Offset(0, -81));
    await t.pump();
    expect(b.y, greaterThan(y + 5));
    await t.dragFrom(const Offset(720, 680), const Offset(0, 400));
    await t.pump();
    expect(b.y, 0);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    expect(b.y, 1);
    await t.tap(find.text('Done'));
    await t.pump(const Duration(milliseconds: 400));
    expect(app.coverFor('t90761').on, true);
    expect(app.coverFor('t225008').on, false);
    await finish(t);
  });

  testWidgets('says when there is no video, asks for one only from Sources, then plays it', (t) async {
    await start(t, sizes['desktop']!);
    Future<void> wait() async {
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
    }
    Future<void> add() async {
      await t.tap(find.text('Sources').last);
      await wait();
      await t.tap(find.text('Add a file or link'));
      await wait();
    }
    openPlayer(nav.currentContext!, 't90761', 13);
    await wait();
    expect(find.text('This episode won’t play right now'), findsOneWidget);
    expect(find.textContaining('couldn’t find a video'), findsOneWidget);
    expect(find.text('Choose a video for this episode'), findsNothing);
    await add();
    await t.enterText(find.byType(TextField).last, 'lantern');
    await t.tap(find.text('Play link'));
    await wait();
    expect(find.text('Paste a full link, starting with https://'), findsOneWidget);
    await t.enterText(find.byType(TextField).last, 'https://x.test/bad.mp4');
    await t.tap(find.text('Play link'));
    await wait();
    expect(find.text('This episode won’t play right now'), findsOneWidget);
    await add();
    await t.enterText(find.byType(TextField).last, 'https://x.test/13.mp4');
    await t.tap(find.text('Play link'));
    await wait();
    expect(find.textContaining('That lantern was lit for me.'), findsOneWidget);
    expect(FakeEngine.last!.picked.map((x) => x?.id), ['3', '2']);
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    expect(FakeEngine.last!.playing, false);
    await finish(t);
  });

  testWidgets('switches between your own sources from the same place, and keeps them', (t) async {
    await start(t, sizes['desktop']!);
    Future<void> wait() async {
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
    }
    openPlayer(nav.currentContext!, 't225008', 2);
    await wait();
    FakeEngine.last!.seek(1000);
    await t.tap(find.bySemanticsLabel('Sources').first);
    await wait();
    await t.tap(find.text('Add a file or link'));
    await wait();
    await t.enterText(find.byType(TextField).last, 'https://x.test/dub.mp4');
    await t.tap(find.text('Play link'));
    await wait();
    expect(FakeEngine.opened.last, 'https://x.test/dub.mp4');
    await t.tap(find.bySemanticsLabel('Sources').first);
    await wait();
    await t.tap(find.text('2'));
    await wait();
    expect(FakeEngine.opened.last, 'https://x.test/2.mp4');
    expect(FakeEngine.last!.t, inInclusiveRange(990, 1010));
    await t.tap(find.bySemanticsLabel('Sources').first);
    await wait();
    await t.tap(find.text('Edit'));
    await wait();
    await t.tap(find.bySemanticsLabel('Remove dub.mp4').first);
    await wait();
    expect(app.sourcesFor('t225008', 2), ['https://x.test/2.mp4']);
    await finish(t);
  });

  testWidgets('a torrent asks which file, and brings the other episodes along', (t) async {
    await start(t, sizes['desktop']!);
    var closed = 0;
    findTorrent = (src, k, ep, part, stop, {String? hint}) async {
      const files = [Part(0, 'Pack/One E14.mkv', 9), Part(1, 'Pack/Extra.mkv', 5)];
      return Found('http://127.0.0.1:1/${partFor(files, k, ep, part, hint: hint).name}', files, () => closed++);
    };
    Future<void> wait() async {
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
    }
    openPlayer(nav.currentContext!, 't90761', 13);
    await wait();
    await t.tap(find.text('Sources').last);
    await wait();
    await t.tap(find.text('Add a file or link'));
    await wait();
    Future<void> paste() async {
      await t.enterText(find.byType(TextField).last, 'magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567');
      await t.tap(find.text('Play link'));
      await wait();
    }
    await paste();
    expect(find.text(torrentsOff), findsOneWidget);
    app.torrents = 'Direct';
    await paste();
    await t.tap(find.text('Extra.mkv'));
    await wait();
    expect(FakeEngine.last!.playing, true);
    expect(app.parts[('t90761', 13)], 'Extra.mkv');
    expect(app.videoFor('t90761', 14), startsWith('magnet:'));
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await wait();
    await wait();
    expect(closed, 1);
    await finish(t);
  });

  testWidgets('a download goes on when its page is left, and says when nothing was found', (t) async {
    await start(t, sizes['desktop']!);
    app.dl.set([]);
    var asked = 0;
    late Completer<SourceHit?> answer;
    findSource = (title, ep, {fresh = false}) {
      asked++;
      return (answer = Completer()).future;
    };
    Future<void> wait() async {
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
    }
    const movie = 'm999';
    Future<void> pressAndLeave() async {
      openTitle(nav.currentContext!, movie);
      await wait();
      await t.tap(find.bySemanticsLabel('Download'));
      await t.pump();
      await t.tap(find.bySemanticsLabel('Download'));
      await t.pump();
      nav.currentState!.pop();
      await wait();
    }
    await pressAndLeave();
    expect(asked, 1);
    answer.complete(null);
    await wait();
    expect(find.textContaining('No video found for'), findsOneWidget);
    expect(find.text('Download link'), findsNothing);
    await pressAndLeave();
    expect(asked, 2);
    answer.complete(const SourceHit('https://x.test/from-source.mp4'));
    await wait();
    expect(app.dl.of(movie, 0)?.src, 'https://x.test/from-source.mp4');
    expect(find.textContaining('Downloading'), findsWidgets);
    await finish(t);
  });

  testWidgets('a video found by the built-in sources plays by itself', (t) async {
    await start(t, sizes['desktop']!);
    findSource = (title, ep, {fresh = false}) async => const SourceHit('https://x.test/from-source.mp4');
    Future<void> wait() async {
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
    }
    openPlayer(nav.currentContext!, 't90761', 13);
    await wait();
    expect(FakeEngine.last!.playing, true);
    expect(app.found[('t90761', 13)], 'https://x.test/from-source.mp4');
    expect(find.text('Choose a video for this episode'), findsNothing);
    expect(find.textContaining('That lantern was lit for me.'), findsOneWidget);
    await finish(t);
  });

  testWidgets('a torrent found by the add-ons goes through the torrent picker', (t) async {
    await start(t, sizes['desktop']!);
    app.torrents = 'Direct';
    findSource = (title, ep, {fresh = false}) async => const SourceHit('magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567');
    findTorrent = (src, k, ep, part, stop, {String? hint}) async {
      const files = [Part(0, 'Pack/One E14.mkv', 9), Part(1, 'Pack/Extra.mkv', 5)];
      return Found('http://127.0.0.1:1/${partFor(files, k, ep, part, hint: hint).name}', files, () {});
    };
    Future<void> wait() async {
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
    }
    openPlayer(nav.currentContext!, 't90761', 13);
    await wait();
    expect(find.text('Which file is this episode?'), findsOneWidget);
    await t.tap(find.text('Extra.mkv'));
    await wait();
    expect(FakeEngine.last!.playing, true);
    expect(app.found[('t90761', 13)], startsWith('magnet:'));
    expect(app.videoFor('t90761', 14), startsWith('magnet:'));
    await finish(t);
  });

  testWidgets('a movie torrent plays the file for the chosen film, not the largest', (t) async {
    await start(t, sizes['desktop']!);
    app.torrents = 'Direct';
    const magnet = 'magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567';
    String? gotHint;
    findSource = (title, ep, {fresh = false}) async => const SourceHit(magnet, files: {magnet: 'Dark 2024.mkv'});
    findTorrent = (src, k, ep, part, stop, {String? hint}) async {
      gotHint = hint;
      const files = [Part(0, 'Pack/A Bigger Film 2020.mkv', 999), Part(1, 'Pack/Dark 2024.mkv', 400)];
      final want = partFor(files, k, ep, part, hint: hint);
      return Found('http://127.0.0.1:1/${want.name}', files, () {});
    };
    Future<void> wait() async {
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
    }
    openPlayer(nav.currentContext!, 'm1', 0);
    await wait();
    expect(gotHint, 'Dark 2024.mkv');
    expect(FakeEngine.opened.last, 'http://127.0.0.1:1/Dark 2024.mkv');
    expect(FakeEngine.last!.playing, true);
    await finish(t);
  });

  testWidgets('a movie torrent with no matching film asks which file instead of picking the largest', (t) async {
    await start(t, sizes['desktop']!);
    app.torrents = 'Direct';
    const magnet = 'magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567';
    findSource = (title, ep, {fresh = false}) async => const SourceHit(magnet, files: {magnet: 'Not Here.mkv'});
    findTorrent = (src, k, ep, part, stop, {String? hint}) async {
      const files = [Part(0, 'Pack/a.mkv', 999), Part(1, 'Pack/b.mkv', 10)];
      final want = partFor(files, k, ep, part, hint: hint);
      return Found('http://127.0.0.1:1/${want.name}', files, () {});
    };
    Future<void> wait() async {
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      await t.pump();
    }
    openPlayer(nav.currentContext!, 'm1', 0);
    await wait();
    expect(find.text('Which file is this movie?'), findsOneWidget);
    expect(FakeEngine.opened, isEmpty);
    await t.tap(find.text('b.mkv'));
    await wait();
    expect(FakeEngine.opened.last, 'http://127.0.0.1:1/b.mkv');
    expect(FakeEngine.last!.playing, true);
    await finish(t);
  });

  testWidgets('two failed torrents switch to the video sites', (t) async {
    await start(t, sizes['desktop']!);
    app.torrents = 'Direct';
    final first = 'magnet:?xt=urn:btih:${'1' * 40}', second = 'magnet:?xt=urn:btih:${'2' * 40}', third = 'magnet:?xt=urn:btih:${'3' * 40}';
    final tried = <String>[];
    findSource = (title, ep, {fresh = false}) async => SourceHit(first, more: [second, third], thenVod: true);
    findTorrent = (src, k, ep, part, stop, {String? hint}) async {
      tried.add(src);
      throw const Trouble('Nobody is sharing this torrent right now.');
    };
    var vod = 0;
    findVodSource = (title, ep, {fresh = false}) async {
      vod++;
      return const SourceHit('https://x.test/from-vod.mp4');
    };
    Future<void> wait() async {
      for (var i = 0; i < 12; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
    }
    openPlayer(nav.currentContext!, 't90761', 13);
    await wait();
    expect(tried, [first, second]);
    expect(vod, 1);
    expect(FakeEngine.opened, ['https://x.test/from-vod.mp4']);
    expect(FakeEngine.last!.playing, true);
    expect(app.found[('t90761', 13)], 'https://x.test/from-vod.mp4');
    await finish(t);
  });

  testWidgets('two streams that will not play switch to the video sites', (t) async {
    await start(t, sizes['desktop']!);
    findSource = (title, ep, {fresh = false}) async => const SourceHit(
      'https://x.test/bad-one.mp4',
      more: ['https://x.test/bad-two.mp4', 'https://x.test/bad-three.mp4'],
      thenVod: true,
    );
    var vod = 0;
    findVodSource = (title, ep, {fresh = false}) async {
      vod++;
      return const SourceHit('https://x.test/good-vod.mp4');
    };
    Future<void> wait() async {
      for (var i = 0; i < 12; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
    }
    openPlayer(nav.currentContext!, 't90761', 13);
    await wait();
    expect(FakeEngine.opened, ['https://x.test/bad-one.mp4', 'https://x.test/bad-two.mp4', 'https://x.test/good-vod.mp4']);
    expect(vod, 1);
    expect(FakeEngine.last!.playing, true);
    expect(app.found[('t90761', 13)], 'https://x.test/good-vod.mp4');
    await finish(t);
  });

  testWidgets('the failure is shown when the video sites have nothing too', (t) async {
    await start(t, sizes['desktop']!);
    findSource = (title, ep, {fresh = false}) async => const SourceHit(
      'https://x.test/bad-one.mp4',
      more: ['https://x.test/bad-two.mp4'],
      thenVod: true,
    );
    Future<void> wait() async {
      for (var i = 0; i < 12; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
    }
    openPlayer(nav.currentContext!, 't90761', 13);
    await wait();
    expect(find.text('This episode won’t play right now'), findsOneWidget);
    expect(find.text('Choose a video for this episode'), findsNothing);
    await finish(t);
  });

  testWidgets('the next episode starts by itself when it has a video', (t) async {
    await start(t, sizes['desktop']!);
    app.videos[('t90761', 13)] = 'https://x.test/13.mp4';
    openPlayer(nav.currentContext!, 't90761', 12);
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    final first = FakeEngine.last!..seek(2692);
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(seconds: 1));
    }
    expect(FakeEngine.last, isNot(first));
    expect(app.watched('t90761', 12)!.done, true);
    await finish(t);
  });

  testWidgets('a finished episode leads to the next one, and the last one to nothing', (t) async {
    await start(t, sizes['desktop']!);
    await api.title('t90761');
    app.hist = [];
    app.saveProgress('t90761', 5, 40);
    expect(app.resume('t90761')!.ep, 5);
    app.saveProgress('t90761', 5, 96);
    expect((app.resume('t90761')!.ep, app.resume('t90761')!.p), (6, 0));
    // Goes on where the next one was left.
    app.saveProgress('t90761', 6, 30);
    app.saveProgress('t90761', 5, 100);
    expect(app.resume('t90761')!.p, 30);
    app.saveProgress('t90761', 40, 100);
    expect(app.resume('t90761'), null);
    app.saveProgress('m157336', 0, 100);
    expect(app.resume('m157336'), null);
    await finish(t);
  });

  test('watched downloads go after a day, but not ones downloaded again since', () async {
    final dir = await Directory.systemTemp.createTemp('hyflix-test');
    final ago = DateTime.now().subtract(const Duration(days: 3));
    Future<Download> made(String k, DateTime at) async {
      final f = await File('${dir.path}/$k.mp4').writeAsString('x');
      await f.setLastModified(at);
      return Download(k, 0, 1, 100, Dl.ready, path: f.path);
    }

    app.dl.set([await made('m1', ago), await made('m2', DateTime.now()), await made('m3', ago), await made('m4', ago)]);
    final two = DateTime.now().subtract(const Duration(days: 2));
    app
      ..hist = [Watch('m1', 0, 100, two), Watch('m2', 0, 100, two), Watch('m3', 0, 50, two), Watch('m4', 0, 100, DateTime.now())]
      ..cleanUp = false
      ..tidy();
    expect(app.dl.items.length, 4);
    app
      ..cleanUp = true
      ..tidy();
    expect(app.dl.items.map((x) => x.k), ['m2', 'm3', 'm4']);
    app.toast.value!.undo!();
    app.tidy();
    expect(app.dl.items.length, 4);
    app
      ..cleanUp = false
      ..hist = []
      ..toast.value = null
      ..dl.set([]);
    await dir.delete(recursive: true);
  });

  test('picks subtitles by language and finds chapters', () {
    const all = [Track('1', lang: 'eng', title: 'Forced'), Track('2', lang: 'eng'), Track('3', lang: 'zh-TW'), Track('4', title: '简体中文')];
    expect(subFor(all, isEnglish)!.id, '2');
    expect(subFor(all, isChinese)!.id, '4');
    expect(subFor(const [Track('1', lang: 'jpn')], isEnglish), null);
    // One that doesn't say, and Japanese filed as English.
    expect(subFor(const [Track('1')], isEnglish), null);
    expect(subFor(const [Track('1', lang: 'eng', title: 'Japanese'), Track('2', lang: 'eng', title: 'Full')], isEnglish)!.id, '2');
    expect(marksIn([{'title': 'Start', 'time': 0}, {'title': 'Opening', 'time': 60}, {'title': 'Part 1', 'time': 150}, {'title': 'Credits', 'time': 1300}], 1400), ((60.0, 150.0), 1300.0));
  });

  testWidgets('one press of Back on a TV leaves a playing video', (t) async {
    isTv = true;
    addTearDown(() => isTv = false);
    await start(t, sizes['desktop']!);
    openPlayer(nav.currentContext!, 't225008', 2);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    // Long enough for the buttons to hide.
    await t.pump(const Duration(seconds: 4));
    // Android sends the key first, then the request to leave.
    await t.sendKeyEvent(LogicalKeyboardKey.goBack, platform: 'android', physicalKey: PhysicalKeyboardKey.exit);
    await t.pump();
    await t.binding.handlePopRoute();
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(Player), findsNothing);
  });

  testWidgets('clicking the bottom bar hides the buttons, a finger keeps them, and the video plays on', (t) async {
    await start(t, sizes['desktop']!);
    openPlayer(nav.currentContext!, 't225008', 2);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    bool shown() => t.widget<IgnorePointer>(find.ancestor(of: find.byKey(const Key('bar')), matching: find.byType(IgnorePointer)).first).ignoring == false;
    expect(shown(), true);
    final gap = t.getCenter(find.byKey(const Key('bar'))) + const Offset(0, 25);
    await t.tapAt(gap);
    await t.pump(const Duration(milliseconds: 400));
    expect(shown(), true);
    await t.tapAt(gap, kind: PointerDeviceKind.mouse);
    await t.pump(const Duration(milliseconds: 400));
    expect(shown(), false);
    expect(FakeEngine.last!.playing, true);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('recovery waits for disposal, resumes once and keeps the source', (t) async {
    await start(t, sizes['desktop']!);
    openPlayer(nav.currentContext!, 't225008', 2);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    final original = FakeEngine.last!..seek(1234);
    final source = FakeEngine.opened.last;
    final before = FakeEngine.opened.length;
    final release = Completer<void>();
    pendingRelease = release.future;
    original.onDegraded!();
    await t.pump();
    expect(FakeEngine.opened.length, before);
    pendingRelease = null;
    release.complete();
    await t.pump();
    final replacement = FakeEngine.last!;
    expect(replacement, isNot(original));
    expect(replacement.startAt, 1234);
    expect(FakeEngine.opened.last, source);
    replacement.onDegraded!();
    await t.pump();
    expect(FakeEngine.opened.length, before + 1);
    await finish(t);
  });

  testWidgets('a finger holds for 2x, swipes, and taps twice to skip, but never pauses', (t) async {
    await start(t, sizes['desktop']!);
    openPlayer(nav.currentContext!, 't225008', 2);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    final e = FakeEngine.last!, w = sizes['desktop']!.width, right = Offset(w * .8, 300);
    Future<void> twice(Offset at) async {
      await t.tapAt(at);
      await t.pump(const Duration(milliseconds: 100));
      await t.tapAt(at);
      await t.pump(const Duration(milliseconds: 50));
    }

    e.seek(1000);
    await t.tapAt(right);
    await t.pump(const Duration(milliseconds: 300));
    expect((e.playing, e.t < 1003), (true, true));
    e.seek(1000);
    await twice(right);
    await t.tapAt(right);
    expect(e.t, inInclusiveRange(1010, 1012));
    await t.pump(const Duration(seconds: 1));
    e.seek(1000);
    await twice(Offset(w * .2, 300));
    expect(e.t, inInclusiveRange(995, 997));
    await t.pump(const Duration(seconds: 1));
    final hold = await t.startGesture(right);
    await t.pump(const Duration(milliseconds: 600));
    expect(e.rate, 2);
    await hold.cancel();
    await t.pump();
    expect(e.rate, 1);
    e.seek(1000);
    await t.dragFrom(Offset(w * .3, 300), Offset(w / 2, 0));
    await t.pump();
    expect(e.t, inInclusiveRange(1040, 1048));
    // A click still pauses.
    await t.tapAt(right, kind: PointerDeviceKind.mouse);
    await t.pump(const Duration(milliseconds: 300));
    expect(e.playing, false);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('player saves the place, and a guest party opens by itself', (t) async {
    await start(t, sizes['desktop']!);
    openPlayer(nav.currentContext!, 't225008', 2);
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    final was = app.watched('t225008', 2)!.p;
    await t.pump(const Duration(seconds: 20));
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(Player), findsNothing);
    expect(app.hist.first.k, 't225008');
    expect(app.hist.first.p, greaterThan(was));

    app.go(Section.party);
    await t.pump();
    await t.pump();
    await t.enterText(find.byType(TextField).first, 'https://x.test/km7x4qpr');
    await t.tap(find.text('Join'));
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('Join party'));
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('Browse while you wait'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Waiting for Jon to start'), findsOneWidget);
    FakeWire.last!.jon(live: true);
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(Player), findsOneWidget);
    // A small gap is closed by going a little faster or slower, a large one by jumping.
    void beat(double by, {bool on = true}) => FakeWire.last!.heard({'do': 'beat', 'from': 'j', 'name': 'Jon', 't': FakeEngine.last!.t + by, 'playing': on, 'ep': 12});
    beat(.1);
    expect(FakeEngine.last!.rate, 1);
    beat(1);
    expect(FakeEngine.last!.rate, 1.05);
    beat(-1);
    expect(FakeEngine.last!.rate, .95);
    // Without another beat it ends by itself.
    await t.pump(const Duration(seconds: 10));
    expect(FakeEngine.last!.rate, 1);
    final at = FakeEngine.last!.t;
    beat(20);
    expect(FakeEngine.last!.t, closeTo(at + 20, .5));
    expect(FakeEngine.last!.rate, 1);
    // A pause puts me exactly where Jon is.
    final still = FakeEngine.last!.t;
    beat(1, on: false);
    expect(FakeEngine.last!.t, closeTo(still + 1, .01));
    expect(FakeEngine.last!.playing, false);
    beat(0);
    // It asked Jon once how long messages take.
    expect(FakeWire.last!.sent.where((m) => m['do'] == 'ask').length, 1);
    // After a message is sent, the next letters are still for the chat.
    await t.enterText(find.byType(TextField).hitTestable(), 'hi');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pump();
    expect(FakeWire.last!.sent.last['text'], 'hi');
    expect(typing(), true);
    final on = FakeEngine.last!.playing;
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    await t.pump();
    expect(FakeEngine.last!.playing, on);
    FocusManager.instance.primaryFocus!.unfocus(disposition: UnfocusDisposition.previouslyFocusedChild);
    await t.pump();
    // Jon's place becomes mine, and my pause reaches Jon.
    FakeWire.last!.heard({'do': 'seek', 'from': 'j', 'name': 'Jon', 't': 600, 'playing': true, 'ep': 12});
    await t.pump(const Duration(seconds: 1));
    expect(FakeEngine.last!.t, closeTo(600, 5));
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    await t.pump();
    expect(FakeWire.last!.sent.last['do'], 'pause');
    // Strangers' nonsense does nothing.
    FakeWire.last!.heard({'do': 'seek', 'from': 'x', 'name': 4, 't': 'far', 'ep': -1});
    FakeWire.last!.heard({'do': 'end', 'from': 'x'});
    FakeWire.last!.heard({'do': 'episode', 'from': 'x', 'name': 'Ana', 't': 0, 'playing': true, 'ep': 9999});
    // Sent before my pause arrived, so it moves nothing.
    FakeWire.last!.heard({'do': 'beat', 'from': 'j', 'name': 'Jon', 't': 5, 'playing': true, 'ep': 11});
    await t.pump();
    expect(app.party, isNotNull);
    expect(app.party!.ep, 12);
    FakeWire.last!.heard({'do': 'end', 'from': 'j'});
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Jon ended the party'), findsOneWidget);
    await finish(t);
  });

  test('two devices are merged, not overwritten', () {
    Json a(int at, [int p = 0]) => {'at': at, 'p': p};
    // Same as before here: what the account says goes, also when removed there.
    expect(merge({'x': a(1)}, {'x': a(1)}, {}), {});
    expect(merge({'x': a(1)}, {'x': a(1)}, {'x': a(2), 'y': a(3)}), {'x': a(2), 'y': a(3)});
    // Changed only here.
    expect(merge({'x': a(2)}, {'x': a(1)}, {'x': a(1)}), {'x': a(2)});
    expect(merge({}, {'x': a(1)}, {'x': a(1)}), {});
    // Both: the later one, and a change beats a removal.
    expect(merge({'x': a(3, 9)}, {'x': a(1)}, {'x': a(2)}), {'x': a(3, 9)});
    expect(merge({'x': a(2)}, {'x': a(1)}, {'x': a(3, 9)}), {'x': a(3, 9)});
    expect(merge({}, {'x': a(1)}, {'x': a(2)}), {'x': a(2)});
    expect(merge({'x': a(2)}, {'x': a(1)}, {}), {'x': a(2)});
    // The server may return 1.0 as 1.
    expect(alike({'a': 1.0, 'b': 2}, {'b': 2, 'a': 1}), true);
  });

  test('a file name is read for people', () {
    void same((String, List<String>) x, String name, List<String> marks) => expect((x.$1, x.$2.join(' ')), (name, marks.join(' ')));
    same(versionOf('Interstellar.2014.1080p.English.mkv', 'Interstellar'), 'English', ['1080p']);
    same(versionOf('Interstellar (2014) 2160p HDR10 BluRay Dubbed DDP5.1 x265-GROUP.mkv', 'Interstellar'), 'Dubbed', ['4K', 'HDR']);
    same(versionOf('Up.2009.720p.mp4', 'Up'), 'Up', ['720p']);
    same(versionOf('Upgrade.mp4', 'Up'), 'Upgrade', []);
  });

  test('what is kept comes back the same', () {
    final x = AppState()
      ..signIn()
      ..videos.addAll({('t1', 2): 'https://x.test/a.mp4', ('t1', 3): r'C:\a.mp4'})
      ..mine.addAll({('t1', 2): ['https://x.test/a.mp4', r'C:\b.mp4']})
      ..speed = '1.5x';
    final y = AppState()..restore(x.keep(), x.keepHere());
    expect(y.list, x.list);
    expect([for (final w in y.hist) (w.k, w.ep)], [for (final w in x.hist) (w.k, w.ep)]);
    expect(y.videos, x.videos);
    expect(y.mine, x.mine);
    expect(y.speed, '1.5x');
    // Files on this device stay out of the account.
    expect(x.keep().containsKey('video/t1/3'), false);
  });
}
