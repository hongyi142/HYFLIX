import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' hide Title;
import 'package:flutter/services.dart';
import '../danmu.dart';
import '../data.dart';
import '../engine.dart';
import '../fetch.dart';
import '../load.dart';
import '../penguin.dart';
import '../room.dart';
import '../sound.dart';
import '../source.dart';
import '../remote.dart';
import '../state.dart';
import '../torrent.dart';
import '../ui.dart';
import '../web/device.dart' if (dart.library.js_interop) '../web/browser.dart';
import 'choose.dart';
import 'party.dart';
import 'settings.dart' show subSizes, subStyle;


void showPlayer(BuildContext context, String k, int ep, {bool replace = false}) {
  final r = pageRoute(PlayerGate(k, ep));
  replace ? Navigator.of(context).pushReplacement(r) : Navigator.of(context).push(r);
}

const grey = mute;

String clock(num s) {
  final x = math.max(0, s.floor()), h = x ~/ 3600, m = x % 3600 ~/ 60, z = (x % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$z' : '$m:$z';
}

/// Reads a video's file name the way a person would: what sets this one apart from the
/// others, without the [title], and its quality.
(String, List<String>) versionOf(String file, String title) {
  String plain(String x) => x.replaceAll(RegExp(r'[\s._()\[\]+]+'), ' ').trim();
  bool has(String x) => RegExp('\\b(?:$x)\\b', caseSensitive: false).hasMatch(plain(file));
  final size = has('2160p|4k|uhd') ? '4K' : const ['1080p', '720p', '480p'].where(has).firstOrNull;
  var x = plain(file.replaceFirst(RegExp(r'\.(mkv|mp4|m4v|mov|webm|avi|ts|m3u8|torrent)$', caseSensitive: false), ''));
  // The group that made it is named last, after the codec.
  if (has('[xh] ?26[45]|hevc|av1|avc')) x = x.replaceFirst(RegExp(r'-\w+$'), '');
  x = x.replaceFirst(RegExp('^${RegExp.escape(plain(title))}(?![a-z0-9])', caseSensitive: false), '');
  x = x.replaceAll(RegExp(r'\b(?:(?:19|20)\d\d|s\d+ ?e\d+|2160p|1080p|720p|480p|4k|uhd|hdr(?:10)?|dv|dolby vision|[xh] ?26[45]|hevc|avc|av1|10 ?bit|(?:web-?dl|webrip|blu-?ray|bdrip|remux)|(?:ddp?|aac|ac3|eac3|dts(?:-hd)?|truehd|atmos)(?: ?\d \d)?)\b', caseSensitive: false), ' ');
  x = x.replaceAll(RegExp(r'\s+'), ' ').replaceAll(RegExp(r'^[\s-]+|[\s-]+$'), '');
  return (x.isEmpty ? title : x[0].toUpperCase() + x.substring(1), [?size, if (has('dv|dolby vision')) 'Dolby Vision' else if (has('hdr|hdr10')) 'HDR']);
}

enum _Menu { none, subs, tune, src, eps }

enum _Head { normal, invite, end }

/// A subtitle from the internet for one language.
class _Net {
  /// What it is called in the video, empty until it's there.
  String title = '';

  /// Where to go on for another one, null when this was the last.
  int? next = 0;
  bool looking = false, failed = false;
}

/// Gets the episode list first, then opens the player.
class PlayerGate extends StatelessWidget {
  const PlayerGate(this.k, this.ep, {super.key});
  final String k;
  final int ep;

  @override
  Widget build(BuildContext context) {
    Widget over(Widget child) => Screen(
      child: Stack(
        fit: StackFit.expand,
        children: [
          child,
          Positioned(left: 20, top: Fit(context).top + 6, child: Round('back', 'Back', () => Navigator.pop(context))),
        ],
      ),
    );
    Widget open() {
      if (titleOf(k).isMovie) return Player(k, 0);
      final n = episodesOf(k).length;
      return n == 0 ? over(const Center(child: T('No episodes are out yet.', z: 18, c: mute))) : Player(k, ep.clamp(1, n));
    }

    // A download has to open without a connection, and brought its episodes along.
    if (titleOf(k).full && app.dl.ready(k, ep) != null) return open();
    return Load({'page': 'title', 'k': k}, wait: over(Center(child: SizedBox.square(dimension: 36, child: CircularProgressIndicator(strokeWidth: 3, color: white, semanticsLabel: tr('Loading'))))), fail: over, (_, _) => open());
  }
}

/// A mouse counts as dragged from the first pixel, which would take over clicks and holds.
class _Swipe extends HorizontalDragGestureRecognizer {
  _Swipe({super.supportedDevices});
  @override
  bool hasSufficientGlobalDistanceToAccept(PointerDeviceKind kind, double? slop) => globalDistanceMoved.abs() > 12 && super.hasSufficientGlobalDistanceToAccept(kind, slop);
}

/// The full player. Plays the file or link chosen for [ep], and says so when there is none.
class Player extends StatefulWidget {
  const Player(this.k, this.ep, {super.key});
  final String k;
  final int ep;
  @override
  State<Player> createState() => _PlayerState();
}

class _PlayerState extends State<Player> {
  late final Title title = titleOf(widget.k);
  late final List<Episode> eps = episodesOf(widget.k);
  late final box = app.coverFor(widget.k);
  late int ep = widget.ep;
  Engine? engine;

  /// Where to start, 0 to 100.
  double _from = 0;
  bool show = true, next = true, full = false, chat = true;
  bool adjust = false, dimmed = false;
  double vol = 80, offset = 0;
  bool mute = false;
  String note = '';
  _Menu menu = _Menu.none;
  _Head head = _Head.normal;
  Timer? _clock, _hide, _note, _drag, _tap, _skip;
  double _watched = 0;
  late final FocusNode keys = isTv ? Hold(() => off) : FocusNode();
  final msg = TextEditingController();

  /// Looking up a torrent: how to stop, what was found, and what went wrong or is still a question.
  Stop? _stop;
  Found? _found;
  String trouble = '';
  List<Part>? which;

  /// Looking up a built-in source.
  bool searching = false;
  bool get finding => _stop != null || searching;

  /// The video being played was found by the built-in sources.
  bool _auto = false;

  /// Links still to try if the current one fails, and whether the video sites come last.
  final _more = <String>[];

  /// The add-on's file name for each link, so a film in a pack is told from the rest.
  final _fileHints = <String, String>{};
  bool _thenVod = false, _vodTried = false, _freshSource = false;
  int _tries = 0;
  String _why = '';
  bool _gaveUp = false;
  Engine? _leaving;

  bool get _canFailover => (_more.isNotEmpty && _tries < maxSourceTries) || (_thenVod && !_vodTried);

  void _resetFlow() {
    _more.clear();
    _fileHints.clear();
    _thenVod = false;
    _vodTried = false;
    _tries = 0;
    _why = '';
    _gaveUp = false;
    _leaving = null;
  }

  /// Bumped whenever a lookup is left behind, so late answers are ignored.
  int _gen = 0;

  /// Chosen just now, so it comes before a download too.
  String? _pick;
  double? _switchAt;

  List<TorrentSource> _torrentChoices = [];
  String? _vodChoice, _vodNow;
  Object? _choiceRequest;

  /// Taking sources out of the list.
  bool _tidying = false;

  /// Where the subtitles menu is.
  bool _audioTab = false, _styling = false;

  /// Asked for something else than what's there.
  bool _anew = false;

  /// Until the video loads, its length comes from the catalogue.
  double get dur => engine != null && engine!.dur > 0 ? engine!.dur : minutesOf(widget.k, ep) * 60;
  double get t => engine != null && engine!.dur > 0 ? engine!.t.clamp(0, dur) : _from / 100 * dur;
  bool get playing => engine?.playing ?? false;
  bool get failed => trouble.isNotEmpty || _gaveUp || (engine?.failed ?? false);

  /// Nothing to control: no video chosen, or it didn't open.
  bool get off => engine == null || failed;
  String? get video => _anew ? null : _pick ?? app.videoFor(widget.k, ep);
  int get at => eps.indexWhere((e) => e.n == ep);
  Episode? get after => at >= 0 && at + 1 < eps.length ? eps[at + 1] : null;
  bool get inParty => app.party?.k == widget.k && app.party!.live;
  /// The intro the video marks itself, otherwise the one the viewer marked for the show.
  (double, double)? get opening {
    final x = ep == 0 ? null : app.intros[widget.k];
    return engine?.intro ?? (x == null ? null : (x.from, x.to));
  }

  bool get intro => !off && engine!.dur > 0 && opening != null && t >= opening!.$1 && t < opening!.$2 - 1;

  /// Skipping by itself waits until the start was set, as a scene can come before the intro.
  bool get _surely => engine?.intro != null || (app.intros[widget.k]?.sure ?? false);

  /// Asked for early in an episode, while nothing is known yet.
  bool get _canMark => ep > 0 && !off && engine!.dur > 0 && opening == null && t >= 5 && t < 300;

  /// Offered from the credits when the video marks them, otherwise for the last seconds.
  double get outro => engine?.credits ?? dur - 10;
  double get leaveAt => math.min(outro + 10, dur);
  bool get nextUp => app.autoNext && next && !off && engine!.dur > 0 && after != null && (app.videoFor(widget.k, after!.n) != null || _auto) && t >= outro;

  /// Esc in a browser leaves full screen without asking us.
  late final void Function() _unfull;

  @override
  void initState() {
    super.initState();
    _unfull = onLeftFull(() => mounted ? setState(() => full = false) : null);
    _open(ep);
    _clock = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    app
      ..addListener(_changed)
      ..keepPlace = _keepPlace;
    room
      ..follow = _follow
      ..over = _partyOver;
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _turn();
      poke();
    });
  }

  void _open(int n) {
    final w = app.watched(widget.k, n);
    ep = n;
    _from = w == null || w.done ? 0 : w.p;
    next = true;
    _anew = false;
    _pick = null;
    _switchAt = null;
    _torrentChoices = [];
    _vodChoice = _vodNow = null;
    _choiceRequest = null;
    _resetFlow();
    _load();
  }

  /// A new engine for each video, so nothing carries over from the last one.
  void _load([bool find = true, bool fresh = false]) {
    _shut();
    if (_danmuFor != (widget.k, ep) || !app.danmu) {
      _danmuFor = null;
      _danmu = null;
    }
    _peek?.cancel();
    _peek = null;
    trim = _marked = false;
    _was.clear();
    _catchUp = 0;
    _over = false;
    offset = 0;
    if (video case final v? when kIsWeb && isTorrent(v) && app.torrents == 'Off') {
      // A browser can only play torrents through TorBox, so they have to be on.
      trouble = torrentsOff;
    } else if (video case final v?) {
      _auto = v == app.found[(widget.k, ep)] && v != app.videos[(widget.k, ep)];
      if (_auto && _pick == null && !isTorrent(v)) _vodNow = v;
      isTorrent(v) ? _find(v).ignore() : _start(v);
    } else if (find && !_anew) {
      _lookup(fresh: fresh);
    }
  }

  /// Asks the built-in sources for this video, then plays what they find.
  void _lookup({bool fresh = false}) {
    final gen = ++_gen, n = ep;
    _resetFlow();
    _freshSource = fresh;
    searching = true;
    findSource(title, n, fresh: fresh).then<void>((hit) {
      if (!mounted || gen != _gen) return;
      if (hit == null) return setState(() => searching = false);
      searching = false;
      _auto = true;
      _vodNow = hit.isVod ? hit.src : null;
      _startFlow([hit.src, ...hit.more], hit.thenVod, hit.files);
    }, onError: (_) {
      if (mounted && gen == _gen) setState(() => searching = false);
    });
  }

  /// Starts with [links] in order; after [thenVod] says to, the video sites come next.
  void _startFlow(List<String> links, bool thenVod, [Map<String, String> files = const {}]) {
    _more
      ..clear()
      ..addAll(links);
    _fileHints
      ..clear()
      ..addAll(files);
    _thenVod = thenVod;
    _vodTried = false;
    _tries = 0;
    _why = '';
    _nextLink();
  }

  /// Tries the next torrent link, or goes to the video sites after two tries.
  void _nextLink() {
    if (_more.isNotEmpty && _tries < maxSourceTries) {
      final src = _more.removeAt(0);
      _tries++;
      _why = '';
      _auto = true;
      trouble = '';
      which = null;
      app.found[(widget.k, ep)] = src;
      if (isTorrent(src)) {
        _find(src).ignore();
      } else {
        _start(src, slow: true);
      }
      if (mounted) setState(() {});
      return;
    }
    _toVod();
  }

  void _failover() {
    if (!mounted || !_canFailover) return;
    _stopNow();
    _nextLink();
  }

  Future<void> _toVod() async {
    if (!_thenVod || _vodTried) return _finish();
    _vodTried = true;
    _thenVod = false;
    _stopNow();
    final gen = _gen;
    searching = true;
    if (mounted) setState(() {});
    SourceHit? hit;
    try {
      hit = await findVodSource(title, ep, fresh: _freshSource);
    } catch (_) {
      hit = null;
    }
    if (!mounted || gen != _gen) return;
    searching = false;
    if (hit == null) return _finish();
    _more.clear();
    _fileHints.clear();
    _tries = 0;
    _auto = true;
    _vodNow = hit.src;
    app.found[(widget.k, ep)] = hit.src;
    if (isTorrent(hit.src)) {
      _find(hit.src).ignore();
    } else {
      _start(hit.src, slow: true);
    }
    if (mounted) setState(() {});
  }

  void _finish() {
    if (!mounted) return;
    setState(() {
      trouble = _why;
      _gaveUp = true;
    });
  }

  int _restartCount = 0;
  int _opening = 0;

  void _restart(Engine previous, String url, bool slow) {
    if (!mounted || previous != engine || off || !playing || inParty || trim || adjust || _fast) return;
    if (_restartCount >= 1) {
      previous.onDegraded = null;
      say(tx('Playback is struggling. Try another source.', '播放不流畅，请尝试其他来源。'));
      return;
    }
    _restartCount++;
    PaintingBinding.instance.imageCache.clear();
    _switchAt = t;
    _from = _pct;
    previous.removeListener(_moved);
    previous.dispose();
    engine = null;
    _net.clear();
    _start(url, slow: slow, recovering: true);
    setState(() {});
  }

  void _start(String url, {bool slow = false, bool recovering = false}) {
    if (!recovering) _restartCount = 0;
    final token = ++_opening;
    final releasing = pendingRelease;
    if (releasing != null) {
      engine = null;
      searching = true;
      releasing.then((_) {
        if (!mounted || token != _opening) return;
        setState(() {
          searching = false;
          _attach(url, slow);
        });
      });
      return;
    }
    _attach(url, slow);
  }

  void _attach(String url, bool slow) {
    _was.clear();
    _leaving = null;
    final current = newEngine();
    engine = current;
    current.onDegraded = () => _restart(current, url, slow);
    current
      ..startAt = _switchAt
      ..addListener(_moved)
      ..open(url, _from, slow: slow);
    _switchAt = null;
    _sync();
  }

  Future<void> _find(String src) async {
    final stop = _stop = Stop(), n = ep;
    try {
      final f = await findTorrent(src, widget.k, n, app.parts[(widget.k, n)], stop, hint: _fileHints[src]);
      // Left, or chose something else meanwhile.
      if (stop.on) return f.close();
      _found = f;
      var url = f.url;
      final want = _heard;
      if (f.swap != null && want != null && want.id != '0') {
        try {
          url = await f.swap!(want);
        } catch (_) {} // The first sound is better than nothing.
        if (stop.on) return f.close();
      }
      // A whole season in one torrent also covers the other episodes.
      final v = videosIn(f.files);
      final links = _auto ? app.found : app.videos;
      for (final e in eps) {
        if (e.n != n && numbered(v, e, title.seasons) != null) links.putIfAbsent((widget.k, e.n), () => src);
      }
      _start(url, slow: true);
    } catch (e) {
      if (stop.on) return;
      if (identical(_stop, stop)) _stop = null;
      if (e is Which) {
        which = e.files;
      } else {
        final why = e is Trouble ? e.text : 'This torrent can’t be opened.';
        if (_auto && _canFailover) {
          _why = why;
          _failover();
          return;
        }
        trouble = why;
      }
    }
    if (identical(_stop, stop)) _stop = null;
    if (mounted) setState(() {});
  }

  void _stopNow() {
    _opening++;
    _gen++;
    _net.clear();
    _stop?.call();
    _stop = null;
    searching = false;
    trouble = '';
    which = null;
    engine?.removeListener(_moved);
    engine?.dispose();
    engine = null;
    _found?.close();
    _found = null;
    _leaving = null;
    _gaveUp = false;
  }

  void _shut() {
    _stopNow();
    _auto = false;
  }

  bool _over = false;

  void _moved() {
    if (!mounted) return;
    _sync();
    captions(_words);
    // In a browser, a video that has played keeps its place and offers to try again.
    if (engine!.failed && _restartCount == 0 && _auto && _canFailover && !(kIsWeb && _watched > 0) && !identical(_leaving, engine)) {
      final e = engine!;
      _leaving = e;
      return scheduleMicrotask(() {
        if (mounted && engine == e && e.failed) _failover();
      });
    }
    if (engine!.ended && !_over) {
      _over = true;
      // The next episode replaces this engine, which can't happen while it is still calling.
      final e = engine;
      return scheduleMicrotask(() => mounted && engine == e ? _end() : null);
    }
    _over = engine!.ended;
    setState(() {});
  }

  // ---------- Danmu, the comments that fly over the video

  (String, int)? _danmuFor;

  /// Null while looking, or when that failed.
  List<Flyer>? _danmu;
  bool _danmuFailed = false, _danmuHid = false;

  Future<void> _comments() async {
    final want = _danmuFor = (widget.k, ep);
    _danmu = null;
    _danmuFailed = false;
    List<Flyer>? got;
    try {
      got = await findDanmu(widget.k, ep);
    } catch (_) {} // The video matters more, so only the menu says so.
    if (!mounted || _danmuFor != want) return;
    setState(() {
      _danmu = got;
      _danmuFailed = got == null;
    });
  }

  /// Faint behind the title and buttons, or neither can be read.
  List<Widget> _flying(double z, {bool faint = false}) => [
    if (engine != null && app.danmu && !_danmuHid && !adjust && !trim && _danmuFor == (widget.k, ep) && (_danmu?.isNotEmpty ?? false))
      Positioned.fill(
        child: AnimatedOpacity(
          opacity: faint ? .25 : 1,
          duration: ms(context, 250),
          child: Danmu(engine!, _danmu!, z: z * danmuSizes[app.danmuSize]! / zoom, opacity: danmuOpacities[app.danmuOpacity]!),
        ),
      ),
  ];

  Widget _danmuRow() {
    final n = _danmu?.length ?? 0;
    if (_danmuFailed) return _choice('Danmu', 'Can’t load comments. Press to try again', false, () => setState(() => _comments().ignore()));
    if (_danmu == null) return _quiet('Looking for danmu…');
    if (n == 0) return _quiet('No danmu for this video');
    return _choice('Danmu', tx('$n comments', '$n 条弹幕'), !_danmuHid, () => setState(() => _danmuHid = !_danmuHid));
  }

  // ---------- Subtitles from the internet, for what the video doesn't have

  final _net = <String, _Net>{};

  /// Those in the video. The ones from the internet have names of their own, so one language never stands in for the other.
  List<Track> get _own => [for (final x in engine?.subs ?? const <Track>[]) if (!x.title.startsWith('HYFLIX ')) x];

  /// The one chosen by hand from the video. It stays for the next episodes that have it too.
  Track? _hand;
  Track? get _handIn {
    final p = _hand;
    if (p == null) return null;
    final same = _own.where((x) => x.lang == p.lang && x.title == p.title), id = writtenIn(p);
    return same.where((x) => x.id == p.id).firstOrNull ?? same.firstOrNull ?? (id.isEmpty ? null : _own.where((x) => writtenIn(x) == id).firstOrNull);
  }

  Track? _subIn(String lang) {
    final all = engine?.subs ?? const <Track>[], mine = _net[lang]?.title ?? '';
    return subFor(_own, lang == 'en' ? isEnglish : isChinese) ?? (mine.isEmpty ? null : all.where((x) => x.title == mine).firstOrNull);
  }

  Future<void> _online(String lang) async {
    final x = _net[lang] ??= _Net(), video = engine, n = ep, from = x.next;
    if (x.looking || from == null || video == null) return;
    x
      ..looking = true
      ..failed = false;
    bool gone() => !mounted || engine != video || _net[lang] != x;
    try {
      if (kIsWeb) {
        final (text, _, more) = await findSubs(widget.k, n, lang, from: from);
        x.next = more;
        if (gone()) return;
        if (text != null) {
          await video.addSubs(text, lang, 'HYFLIX $lang $from');
          if (gone()) return;
          x.title = 'HYFLIX $lang $from';
        }
        x.looking = false;
        return setState(_sync);
      }
      final mine = from == 0 ? app.dl.ready(widget.k, n) : null;
      var f = mine == null ? null : await savedSubs(app.dl.dirOf(mine), lang);
      if (f != null) {
        // The one that came along was the first, so another starts from the second.
        x.next = 1;
      } else {
        final dir = await Directory('${Directory.systemTemp.path}/hyflix-subs').create(recursive: true);
        final (got, more) = await saveSubs(widget.k, n, lang, dir, '${widget.k}-$n-$lang-$from', from: from);
        f = got;
        x.next = more;
      }
      if (gone()) return;
      if (f != null) {
        final title = 'HYFLIX $lang $from';
        await video.addSubs(f.path, lang, title);
        if (gone()) return;
        x.title = title;
      }
    } catch (_) {
      x.failed = true;
    }
    x.looking = false;
    if (gone()) return;
    setState(_sync);
  }

  /// The ones showing. The usual choice stays as it is when this video only has part of it.
  List<Track> get _showing {
    if (_handIn case final x?) return [x];
    final en = _subIn('en'), cn = _subIn('zh');
    return switch (app.sub) { 'English' => [?en], '简体中文' => [?cn], 'Both' => {?en, ?cn}.toList(), _ => const [] };
  }

  /// The sound chosen by hand. It stays for the next episodes.
  Track? _sound;
  List<Track> get _sounds => _found?.swap != null ? _found!.sounds : engine?.audios ?? const [];
  Track? get _heard => soundFor(_sounds, picked: _sound, dub: app.audio == 'English dub', home: homeTongues(titleOf(widget.k)));

  Future<void> _hear(Track x) async {
    final f = _found, e = engine, was = _sound;
    if (x.id == _heard?.id) return;
    setState(() => _sound = x);
    if (f?.swap == null) return _sync();
    bool gone() => !mounted || _found != f || engine != e || _sound != x;
    try {
      final url = await f!.swap!(x);
      if (gone()) return;
      _from = _pct;
      e?.removeListener(_moved);
      e?.dispose();
      _net.clear();
      _was.clear();
      _start(url, slow: true);
      setState(() {});
    } catch (_) {
      if (gone()) return;
      setState(() => _sound = was);
      say('Can’t switch the audio right now');
    }
  }

  final _was = <String, Object?>{};

  /// Passes on whatever changed: choices are kept in the app, the engine only follows.
  void _sync() {
    final e = engine;
    if (e == null) return;
    void on(String what, Object? v, VoidCallback f) {
      if (_was.containsKey(what) && _was[what] == v) return;
      _was[what] = v;
      f();
    }

    // Together only works when everyone goes equally fast, but for closing a small gap.
    final speed = !inParty ? (_fast ? '2x' : app.speed) : _catchUp > 0 ? '1.05x' : _catchUp < 0 ? '0.95x' : '1x';
    on('speed', speed, () => e.speed(double.parse(speed.replaceAll('x', ''))));
    on('volume', mute ? 0.0 : vol, () => e.volume(mute ? 0 : vol));
    on('delay', offset, () => e.delaySubs(offset));
    if (e.pictures.isEmpty) return;
    if (app.danmu && _danmuFor != (widget.k, ep)) _comments().ignore();
    // The menu lists only what is there, so it looks for both.
    for (final (lang, wants) in const [('en', ['English', 'Both']), ('zh', ['简体中文', 'Both'])]) {
      if ((menu == _Menu.subs || _handIn == null && wants.contains(app.sub)) && _subIn(lang) == null && !_net.containsKey(lang)) _online(lang).ignore();
    }
    final picks = _showing;
    on('subs', [for (final x in picks) x.id].join(','), () => e.pickSubs(picks.firstOrNull, picks.elementAtOrNull(1)));
    if (e.audios.length > 1) on('audio', _heard?.id, () => e.pickAudio(_heard));
    final want = const {'4K': 2160, '1080p': 1080, '720p': 720}[app.quality];
    // The sharpest that isn't above what was asked, or the smallest there is.
    final sizes = [...e.pictures]..sort((a, b) => b.height - a.height);
    final pic = want == null || sizes.length < 2 ? null : sizes.where((x) => x.height <= want + 80).firstOrNull ?? sizes.last;
    on('picture', pic?.id, () => e.pickPicture(pic));
  }

  @override
  void dispose() {
    for (final x in [_clock, _hide, _note, _drag, _tap, _skip, _peek]) {
      x?.cancel();
    }
    app.removeListener(_changed);
    if (app.keepPlace == _keepPlace) app.keepPlace = null;
    // Another player may have taken over already.
    if (room.follow == _follow) {
      room
        ..follow = null
        ..over = null;
    }
    // The tree is locked here, so save right after.
    final (k, e, p) = (widget.k, ep, _reached);
    if (_worth) scheduleMicrotask(() => app.saveProgress(k, e, p));
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations(const []);
    _unfull();
    if (full) fillScreen(false);
    _shut();
    keys.dispose();
    msg.dispose();
    super.dispose();
  }

  /// Opening something for a moment doesn't put it in History, nor undo that it was finished.
  bool get _worth {
    final w = app.watched(widget.k, ep);
    return _watched >= (w?.done ?? false ? 60 : 5) || w != null && !w.done;
  }

  /// The place in percent. The length can be unknown until the video loads.
  double get _pct => dur > 0 ? (t / dur * 100).clamp(0, 100).toDouble() : _from;

  /// What to remember. Stopping in the credits counts as finished.
  double get _reached {
    // The picture is only showing where the intro is.
    if (trim && dur > 0) return (_trimFrom / dur * 100).clamp(0, 100).toDouble();
    final e = engine;
    return e != null && e.dur > 0 && (e.ended || e.credits != null && t >= e.credits!) ? 100 : _pct;
  }

  void _keepPlace() {
    if (_worth) app.saveProgress(widget.k, ep, _reached);
  }

  bool? _wasParty;

  void _changed() {
    if (_wasParty != inParty) _turn();
    _sync();
    setState(() {});
  }

  /// Phones play sideways, and upright when there is a chat to read.
  void _turn() {
    _wasParty = inParty;
    if (!mounted || isDesktopOs || isTv || MediaQuery.sizeOf(context).shortestSide >= 600) return;
    SystemChrome.setPreferredOrientations(inParty ? const [DeviceOrientation.portraitUp] : const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
  }

  /// Once a second, whatever the video is doing.
  void _tick() {
    if (off || engine!.dur == 0) return;
    // Lets the others keep up, and newcomers find the place.
    if (inParty && app.party!.host && _clock!.tick % 5 == 0) room.tell('beat', t, playing);
    if (!playing || engine!.buffering) return;
    _watched++;
    if (_catchUp != 0) {
      _catchUp -= _catchUp.sign;
      _sync();
    }
    // In case the app is stopped from outside.
    if (_watched % 30 == 0) _keepPlace();
    if (app.skipIntros && intro && _surely && !inParty) return seek(opening!.$2);
    if (nextUp && t >= leaveAt && _leads) go(after!.n);
  }

  void _end() {
    if (nextUp && _leads) return go(after!.n);
    setState(() => show = true);
  }

  /// In a party, the host's app moves everyone to the next episode.
  bool get _leads => !inParty || app.party!.host;

  /// The host ended the party.
  void _partyOver() {
    if (!inParty) return;
    final p = app.party!, minutes = (_watched / 60).ceil();
    app.leaveParty();
    Navigator.of(context).pushReplacement(pageRoute(PartyPage(PartyView.ended, minutes: minutes, was: p)));
  }

  /// Seconds left of going 5% faster, or slower when below 0, to get back in step with the party.
  int _catchUp = 0;

  DateTime _mine = DateTime(0);
  void _tell(String what, double at, bool on) {
    if (!inParty) return;
    _mine = DateTime.now();
    room.tell(what, at, on);
  }

  /// Does what someone else in the party did.
  void _follow(Json m) {
    if (!mounted || !inParty) return;
    final String what = m['do'], who = m['name'];
    final double to = m['t'];
    final bool on = m['playing'];
    // What I just did may not have reached the host yet.
    if (what == 'beat' && DateTime.now().difference(_mine).inSeconds < 3) return;
    if (m['ep'] != ep) {
      if (ep == 0 || !eps.any((e) => e.n == m['ep'])) return;
      if (what == 'episode') room.note(tx('$who changed the episode', '$who换了一集'));
      return go(m['ep'], tell: false);
    }
    // The host's clock brings a video that is still loading to the right place.
    if (off || engine!.dur == 0) return;
    final gap = to - t;
    // Nobody notices a jump in a still picture, so a pause puts everyone in the same place.
    if (gap.abs() > (!on ? .25 : what == 'seek' ? .5 : 3) && to < dur) {
      engine!.seek(to);
      _catchUp = 0;
    } else if (!on) {
      _catchUp = 0;
    } else if (what == 'beat' && gap.abs() > .25) {
      // At 5% each second closes a twentieth. The next beat counts again, and this ends by itself without one.
      _catchUp = (gap * 20).round().clamp(-8, 8);
    }
    _sync();
    if (on != playing && !engine!.ended) on ? engine!.play() : engine!.pause();
    if (what == 'pause') room.note(tx('$who paused at ${clock(to)}', '$who在 ${clock(to)} 暂停了'));
    if (what != 'beat') poke();
  }

  void poke() {
    _hide?.cancel();
    if (!mounted) return;
    if (!show) setState(() => show = true);
    if (MediaQuery.accessibleNavigationOf(context)) return;
    _hide = Timer(const Duration(seconds: 3), () {
      if (mounted && playing && menu == _Menu.none && !off) hide();
    });
  }

  /// Where the bar was pressed to hide the buttons. A hand is never quite still, so the mouse has to leave it to bring them back.
  Offset? _hidAt;

  void hide() {
    setState(() => show = false);
    // The buttons are gone, so the remote is back to moving through the video.
    if (isTv) keys.requestFocus();
  }

  void act(VoidCallback f) {
    setState(f);
    poke();
  }

  void toggle() => act(() {
    if (off) return;
    final on = !playing || engine!.ended, at = engine!.ended ? 0.0 : t;
    if (engine!.ended) engine!.seek(0);
    on ? engine!.play() : engine!.pause();
    _tell(on ? 'play' : 'pause', at, on);
    if (!on) _keepPlace();
  });

  /// [quiet] leaves the buttons as they are.
  void seek(double x, {bool quiet = false}) {
    if (off || engine!.dur == 0) return;
    (quiet ? setState : act)(() {
      engine!.seek(x.clamp(0, dur));
      next = true;
    });
    // Dragging seeks many times a second, so only the last one is told.
    _drag?.cancel();
    _drag = Timer(const Duration(milliseconds: 250), () => off ? null : _tell('seek', t, playing));
    _mine = DateTime.now();
  }

  // ---------- Gestures on the picture

  /// Held down, so it plays at twice the speed.
  bool _fast = false;

  /// Where a swipe has got to, in seconds, and where it began.
  double? _slide;
  double _slideFrom = 0;

  /// The last place a swipe showed, kept while its time fades.
  double? _slid;

  /// Seconds skipped by tapping one side again and again, below 0 for back. It stays while its label fades.
  int _skipped = 0;
  bool _skipping = false;
  int _side = 0;

  /// This tap brought the buttons. Until it is known to be the only one, the next can't press them.
  bool _brought = false;

  bool get _still => off || engine!.dur == 0 || menu != _Menu.none;

  void _tapped(TapUpDetails d, double w) {
    keys.requestFocus();
    if (menu != _Menu.none) return act(() => menu = _Menu.none);
    final side = d.localPosition.dx < w / 2 ? -1 : 1, mouse = d.kind == PointerDeviceKind.mouse;
    if (!_still && (_skipping || side == _side && (_tap?.isActive ?? false))) return _skipBy(side);
    final shown = show;
    _tap?.cancel();
    _side = side;
    // A mouse brings the buttons by moving, so its click plays and pauses.
    if (!mouse && !shown) {
      _brought = true;
      poke();
    }
    _tap = Timer(const Duration(milliseconds: 260), () {
      if (!mounted) return;
      setState(() => _brought = false);
      if (mouse) {
        toggle();
      } else if (shown) {
        hide();
      }
    });
  }

  void _skipBy(int side) {
    _tap?.cancel();
    final brought = _brought, to = (t + side * 5).clamp(0.0, dur);
    setState(() {
      if (brought) show = false;
      _brought = false;
      if (!_skipping || _skipped.sign != side) _skipped = 0;
      _skipped += side * 5;
      _skipping = true;
    });
    seek(to, quiet: true);
    _skip?.cancel();
    _skip = Timer(const Duration(milliseconds: 700), () => mounted ? setState(() => _skipping = false) : null);
  }

  void _hold(bool on) {
    if (on == _fast || on && (_still || inParty || !playing)) return;
    setState(() => _fast = on);
    _sync();
  }

  void _swipe(double dx, double w) {
    if (_slide case final at?) setState(() => _slide = _slid = (at + dx / w * 90).clamp(0, math.max(0, dur - 1)));
  }

  void _swiped() {
    final to = _slide;
    if (to == null) return;
    setState(() => _slide = null);
    seek(to, quiet: true);
  }

  /// Hold for 2×, swipe through the video, and tap twice to skip.
  Widget _touch(double w, Widget child) => Listener(
    // A press the system takes away ends too, and isn't told to the detector below.
    onPointerUp: (_) => _hold(false),
    onPointerCancel: (_) {
      _hold(false);
      if (_slide != null) setState(() => _slide = null);
    },
    child: RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      gestures: {
        TapGestureRecognizer: GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(TapGestureRecognizer.new, (r) => r.onTapUp = (d) => _tapped(d, w)),
        LongPressGestureRecognizer: GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(LongPressGestureRecognizer.new, (r) => r.onLongPressStart = (_) => _hold(true)),
        _Swipe: GestureRecognizerFactoryWithHandlers<_Swipe>(
          () => _Swipe(supportedDevices: {...PointerDeviceKind.values}..remove(PointerDeviceKind.trackpad)),
          (r) => r
            ..onStart = ((_) => _still ? null : setState(() => _slide = _slid = _slideFrom = t))
            ..onUpdate = ((d) => _swipe(d.delta.dx, w))
            ..onEnd = ((_) => _swiped()),
        ),
      },
      child: child,
    ),
  );

  /// What a gesture is doing.
  List<Widget> _cues(bool small, double w) => [
    for (final side in const [-1, 1])
      Positioned(
        left: side < 0 ? 0 : null,
        right: side > 0 ? 0 : null,
        top: 0,
        bottom: 0,
        width: w * .42,
        child: IgnorePointer(
          child: AnimatedOpacity(
            opacity: _skipping && _skipped.sign == side ? 1 : 0,
            duration: ms(context, _skipping ? 90 : 260),
            child: DecoratedBox(
              decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment(side.toDouble(), 0), end: Alignment(-side.toDouble(), 0), colors: const [Color(0x8c000000), Color(0x59000000), Color(0x1a000000), Color(0x00000000)], stops: const [0, .4, .75, 1])),
              child: _skipped.sign != side
                  ? null
                  : TweenAnimationBuilder(
                      // Each tap gives it another push.
                      key: ValueKey(_skipped),
                      tween: Tween(begin: 1.0, end: 0.0),
                      duration: ms(context, 320),
                      curve: settle,
                      builder: (_, x, c) => Transform.translate(offset: Offset(-side * 14 * x, 0), child: c),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        spacing: 4,
                        children: [
                          if (side < 0) Ic('back', size: small ? 26 : 32, stroke: 2.4),
                          Text(tx('${_skipped.abs()}s', '${_skipped.abs()} 秒'), style: _cue(small ? 24 : 30)),
                          if (side > 0) Ic('next', size: small ? 26 : 32, stroke: 2.4),
                        ],
                      ),
                    ),
            ),
          ),
        ),
      ),
    Positioned(
      left: 0,
      right: 0,
      top: small ? 16 : 34,
      child: IgnorePointer(
        child: AnimatedOpacity(
          opacity: _fast ? 1 : 0,
          duration: ms(context, 150),
          child: Center(
            child: Semantics(
              liveRegion: _fast,
              child: !_fast
                  ? const SizedBox(height: 40)
                  : Row(mainAxisSize: MainAxisSize.min, spacing: 4, children: [Text('2×', style: _cue(small ? 24 : 30)), Ic('next', size: small ? 26 : 32, stroke: 2.4)]),
            ),
          ),
        ),
      ),
    ),
  ];

  /// The timeline while a swipe moves it, exactly over the real one, with the time riding above.
  Widget _slideLine(double z) {
    final on = _slide != null, to = _slid;
    if (to == null) return const SizedBox();
    final wide = dur >= 3600 ? 66.0 : 50.0, big = z > 14 ? 44.0 : 32.0;
    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: on ? 1 : 0,
        duration: ms(context, on ? 150 : 250),
        child: Row(
          children: [
            _time('${to < _slideFrom ? '−' : '+'}${clock((to - _slideFrom).abs().round())}', wide, z: z - 1),
            Expanded(
              child: LayoutBuilder(
                builder: (_, b) {
                  final w = b.maxWidth, x = w * (to / dur).clamp(0.0, 1.0);
                  return SizedBox(
                    height: 44,
                    child: TweenAnimationBuilder(
                      tween: Tween(end: on ? 1.0 : 0.0),
                      duration: ms(context, 300),
                      curve: settle,
                      builder: (_, k, _) => Stack(
                        clipBehavior: Clip.none,
                        alignment: Alignment.centerLeft,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: SizedBox(
                              width: w,
                              height: 6 + 5 * k,
                              child: Stack(children: [Positioned.fill(child: ColoredBox(color: wash(.3))), SizedBox(width: x, height: 11, child: const ColoredBox(color: white))]),
                            ),
                          ),
                          // Where the swipe began.
                          Positioned(left: w * (_slideFrom / dur).clamp(0.0, 1.0) - 1, child: Container(width: 2, height: 6 + 16 * k, decoration: BoxDecoration(color: const Color(0xffdcdde2), borderRadius: BorderRadius.circular(1)))),
                          Positioned(
                            // It stops at the screen's edges.
                            left: (x - 110).clamp(-wide - 40, math.max(-wide - 40, w - 172 + wide)),
                            bottom: 36 + 4 * k,
                            width: 220,
                            child: Text(clock(to), textAlign: TextAlign.center, maxLines: 1, softWrap: false, style: _cue(big).copyWith(letterSpacing: big * -.02, height: 1)),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            _time('-${clock(dur - to)}', wide + 8, a: TextAlign.right, z: z - 1),
          ],
        ),
      ),
    );
  }

  TextStyle _cue(double z) => ts(z, w: 600, sh: const [Shadow(blurRadius: 12, color: Color(0x66000000))]).copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

  void go(int n, {bool tell = true}) {
    if (_worth) app.saveProgress(widget.k, ep, nextUp ? 100 : _reached);
    if (inParty) {
      app.party!.ep = n;
      if (tell) _tell('episode', 0, true);
    }
    act(() {
      _watched = 0;
      _open(n);
      menu = _Menu.none;
    });
  }

  void say(String s) {
    _note?.cancel();
    setState(() => note = s);
    _note = Timer(const Duration(milliseconds: 2600), () => setState(() => note = ''));
  }

  void open(_Menu m) => act(() {
    menu = menu == m ? _Menu.none : m;
    _tidying = _audioTab = _styling = false;
    if (menu == _Menu.subs) _sync();
    if (menu == _Menu.src && _choiceRequest == null && _torrentChoices.isEmpty && _vodChoice == null) {
      _findChoices().ignore();
    }
  });

  Future<void> _findChoices() async {
    final request = _choiceRequest = Object(), n = ep, movie = title;
    final (torrents, vod) = await (
      resolveTorrentChoices(movie, n),
      Future<SourceHit?>.sync(() => findVodSource(movie, n)).onError((_, _) => null),
    ).wait;
    if (!mounted || _choiceRequest != request) return;
    setState(() {
      _torrentChoices = torrents;
      _vodChoice = vod?.src;
      _choiceRequest = null;
    });
  }

  // ---------- Choosing what to play

  void use(String v) {
    _resetFlow();
    app.addSource(widget.k, ep, _pick = v);
    // shortcut: a torrent picked again asks which file again. Keep the file per source if that gets annoying.
    app.parts.remove((widget.k, ep));
    app.found.remove((widget.k, ep));
    _anew = false;
    act(_load);
    keys.requestFocus();
  }

  /// Keeps the place, so the next choice carries on from here.
  void retry() => act(() {
    _from = _pct;
    final picked = _pick, hint = _fileHints[picked];
    _resetFlow();
    if (_auto && picked != null) {
      if (hint != null) _fileHints[picked] = hint;
      menu = _Menu.none;
      return _load();
    }
    _switchAt = null;
    // Nothing found before may be found now.
    final fresh = _auto || video == null;
    if (_auto) {
      app.parts.remove((widget.k, ep));
      app.found.remove((widget.k, ep));
      _pick = null;
    }
    menu = _Menu.none;
    _load(true, fresh);
  });

  /// Another source, from the same place.
  void _swapTo(String v, {TorrentSource? torrent, bool vod = false, bool mine = false}) {
    if (v == video && !failed) return act(() => menu = _Menu.none);
    if (engine != null && engine!.dur > 0) _switchAt = t;
    _from = _pct;
    menu = _Menu.none;
    if (mine) return use(v);
    _resetFlow();
    final key = (widget.k, ep);
    app.parts.remove(key);
    if (v != app.dl.ready(widget.k, ep)?.path) {
      app.found[key] = v;
      _vodNow = vod ? v : null;
      if (torrent != null && torrent.file.isNotEmpty) _fileHints[v] = torrent.file;
    }
    _pick = v;
    _anew = false;
    act(_load);
    keys.requestFocus();
  }

  /// Asks for another one. What is there stays until it is chosen.
  void _addSource() => act(() {
    if (engine != null && engine!.dur > 0) _switchAt = t;
    _from = _pct;
    _resetFlow();
    _anew = true;
    menu = _Menu.none;
    _load(false);
  });

  void party() {
    final p = app.party;
    if (inParty) return act(() => chat = !chat);
    if (p != null) return say(tx('You’re already in a party for ${titleOf(p.k).name}', '你已经在《${titleOf(p.k).name}》的房间里了'));
    room
      ..host(widget.k, ep)
      ..start();
    act(() {
      chat = true;
      head = _Head.invite;
    });
  }

  void leaveParty() {
    app.leaveParty();
    Navigator.pop(context);
  }

  Future<void> fullScreen() async {
    full = !full;
    poke();
    await fillScreen(full);
    if (!full || !mounted) return;
    // Android's browser only turns the screen while it is full.
    if (kIsWeb) _turn();
    captions(_words);
  }

  /// Apps on phones and TVs always fill the screen.
  bool get _fills => (isDesktopOs || kIsWeb) && canFill;

  /// The subtitles on screen now.
  /// Once each: some Chinese subtitles carry the English line too.
  String get _words => off || adjust || app.sub == 'Off' && _handIn == null || trim ? '' : {for (final l in engine!.lines) for (final x in l.split('\n')) if (x.trim().isNotEmpty) x.trim()}.join('\n');

  // ---------- Cover box

  void moveBox({double? w, double? h, double? y}) => app.update(() {
    box.w = (w ?? box.w).clamp(15, 100);
    box.h = (h ?? box.h).clamp(5, 40);
    box.y = (y ?? box.y).clamp(0, 100 - box.h);
    dimmed = false;
  });

  void startAdjust() => setState(() {
    _paused = playing;
    engine?.pause();
    box.on = true;
    adjust = true;
    dimmed = false;
    menu = _Menu.none;
    keys.requestFocus();
  });

  bool _paused = false;
  void endAdjust() => act(() {
    adjust = false;
    if (_paused) engine?.play();
  });

  // ---------- Marking the intro

  /// Just marked, so it can still be changed or undone.
  bool _marked = false;

  /// Setting where the intro starts and ends.
  bool trim = false;
  double _cutFrom = 0, _cutTo = 0;

  /// How much of the video the strip covers, where the viewer was, and where a drag has got to.
  double _span = 180, _trimFrom = 0, _raw = 0;

  /// The end the arrow keys move.
  bool _atEnd = false;
  Timer? _peek;

  void markIntro() {
    if (!_canMark) return;
    final to = t;
    app.update(() => app.intros[widget.k] = (from: 0, to: to, sure: false));
    act(() => _marked = true);
    keys.requestFocus();
  }

  void _unmark() {
    app.update(() => app.intros.remove(widget.k));
    act(() => _marked = false);
    keys.requestFocus();
  }

  /// The message has been up long enough. The buttons go with it.
  void _markedDone() {
    setState(() => _marked = false);
    if (playing && menu == _Menu.none) hide();
  }

  void startTrim() {
    final x = app.intros[widget.k];
    if (x == null || off) return;
    setState(() {
      _paused = playing;
      _trimFrom = t;
      engine!.pause();
      _cutFrom = x.from;
      _cutTo = math.min(x.to, dur);
      _span = math.min(dur, math.max(180, _cutTo + 60));
      _atEnd = _marked = false;
      trim = true;
      menu = _Menu.none;
    });
    engine!.seek(_cutFrom);
    keys.requestFocus();
  }

  void _cut(bool end, double to) {
    setState(() {
      _atEnd = end;
      end ? _cutTo = to.clamp(math.min(_cutFrom + 3, _span), _span) : _cutFrom = to.clamp(0, math.max(0, _cutTo - 3));
    });
    // A drag moves many times a second, more than a video can follow.
    _peek ??= Timer(const Duration(milliseconds: 150), () {
      _peek = null;
      if (trim && !off) engine!.seek(_atEnd ? _cutTo : _cutFrom);
    });
  }

  void endTrim({bool drop = false}) {
    _peek?.cancel();
    _peek = null;
    app.update(() => drop ? app.intros.remove(widget.k) : app.intros[widget.k] = (from: _cutFrom, to: _cutTo, sure: true));
    act(() {
      trim = false;
      if (off) return;
      engine!.seek(_trimFrom);
      if (_paused) engine!.play();
    });
    keys.requestFocus();
  }

  /// Left and right move an end, down changes to the other one, up goes to the buttons.
  KeyEventResult _trimKey(LogicalKeyboardKey k, bool press) {
    if (k == LogicalKeyboardKey.escape) {
      if (press) endTrim();
      return KeyEventResult.handled;
    }
    if (!keys.hasPrimaryFocus) {
      if (k != LogicalKeyboardKey.arrowDown) return KeyEventResult.ignored;
      keys.requestFocus();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowRight) {
      _cut(_atEnd, (_atEnd ? _cutTo : _cutFrom) + (k == LogicalKeyboardKey.arrowLeft ? -1 : 1));
    } else if (k == LogicalKeyboardKey.arrowDown) {
      if (press) _cut(!_atEnd, _atEnd ? _cutFrom : _cutTo);
    } else if (k == LogicalKeyboardKey.arrowUp) {
      if (press) land(inside: keys.enclosingScope);
    } else if (isOk(k)) {
      if (press) endTrim();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// What Back does on a TV before it leaves: puts away whatever is on top.
  bool get _backs => isTv && !off && (menu != _Menu.none || adjust || trim || nextUp);
  void _back() {
    if (menu != _Menu.none) return act(() => menu = _Menu.none);
    if (adjust) return endAdjust();
    if (trim) return endTrim();
    if (nextUp) act(() => next = false);
  }

  /// While a video plays, left and right move through it, OK pauses, and up or down goes to the buttons.
  KeyEventResult? _remote(LogicalKeyboardKey k, bool press) {
    if (k == LogicalKeyboardKey.escape) {
      if (press) Navigator.maybePop(context);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.mediaPlayPause || k == LogicalKeyboardKey.mediaPlay && !playing || k == LogicalKeyboardKey.mediaPause && playing) {
      if (press) toggle();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.mediaRewind || k == LogicalKeyboardKey.mediaFastForward) {
      seek(t + (k == LogicalKeyboardKey.mediaRewind ? -10 : 10));
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.mediaTrackNext && after != null && !off) {
      if (press) go(after!.n);
      return KeyEventResult.handled;
    }
    if (adjust) {
      final wide = k == LogicalKeyboardKey.arrowRight ? 2.0 : k == LogicalKeyboardKey.arrowLeft ? -2.0 : 0.0;
      if (wide != 0) moveBox(w: box.w + wide);
      final tall = k == LogicalKeyboardKey.arrowUp ? 1.0 : k == LogicalKeyboardKey.arrowDown ? -1.0 : 0.0;
      if (tall != 0) moveBox(y: box.y + tall);
      if (isOk(k) && press) endAdjust();
      return wide != 0 || tall != 0 || isOk(k) ? KeyEventResult.handled : null;
    }
    if (!keys.hasPrimaryFocus || off) {
      poke();
      return KeyEventResult.ignored;
    }
    if (k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.arrowDown) {
      poke();
      WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? land(inside: keys.enclosingScope) : null);
      return KeyEventResult.handled;
    }
    if (isOk(k)) {
      if (press) intro ? seek(opening!.$2) : nextUp ? go(after!.n) : toggle();
      return KeyEventResult.handled;
    }
    return null;
  }

  KeyEventResult onKey(FocusNode n, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    if (typing()) return KeyEventResult.ignored;
    final k = e.logicalKey, press = e is KeyDownEvent;
    if (isTv) {
      // Android sends Back again as a request to leave, so the key itself does nothing.
      if (k == LogicalKeyboardKey.goBack) return KeyEventResult.ignored;
      if (trim && !off) return _trimKey(k, press);
      if (_remote(k, press) case final done?) return done;
    }
    if (trim && !off) return _trimKey(k, press);
    if (adjust) {
      final (dx, dy) = switch (k) {
        LogicalKeyboardKey.arrowUp => (0.0, 1.0),
        LogicalKeyboardKey.arrowDown => (0.0, -1.0),
        LogicalKeyboardKey.arrowLeft => (-2.0, 0.0),
        LogicalKeyboardKey.arrowRight => (2.0, 0.0),
        _ => (0.0, 0.0),
      };
      if (k == LogicalKeyboardKey.escape) {
        endAdjust();
      } else if (dx != 0 || dy != 0) {
        HardwareKeyboard.instance.isShiftPressed ? moveBox(w: box.w + dx, h: box.h + dy) : moveBox(y: box.y + dy);
      } else {
        return KeyEventResult.ignored;
      }
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.space && press && keys.hasPrimaryFocus) {
      toggle();
    } else if (k == LogicalKeyboardKey.arrowLeft) {
      seek(t - 10);
    } else if (k == LogicalKeyboardKey.arrowRight) {
      seek(t + 10);
    } else if (k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.arrowDown) {
      act(() {
        vol = (vol + (k == LogicalKeyboardKey.arrowUp ? 5 : -5)).clamp(0, 100);
        mute = false;
      });
    } else if (k == LogicalKeyboardKey.keyM && press) {
      act(() => mute = !mute);
    } else if (k == LogicalKeyboardKey.keyC && press) {
      open(_Menu.subs);
    } else if (k == LogicalKeyboardKey.keyF && press && _fills) {
      fullScreen();
    } else if (k == LogicalKeyboardKey.escape && press) {
      if (menu != _Menu.none) {
        act(() => menu = _Menu.none);
      } else if (full) {
        fullScreen();
      } else {
        Navigator.maybePop(context);
      }
    } else {
      poke();
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  // ---------- Build

  @override
  Widget build(BuildContext context) {
    final s = MediaQuery.sizeOf(context), small = s.width < 700 || s.height < 560, upright = s.width < 1024 && s.height > s.width;
    final side = inParty && chat;
    return PopScope(
      canPop: !_backs,
      onPopInvokedWithResult: (did, _) => did ? null : _back(),
      child: Scaffold(
      backgroundColor: const Color(0xff000000),
      body: Focus(
        focusNode: keys,
        autofocus: true,
        onKeyEvent: onKey,
        // Choosing a video, or one that won't play, takes the whole screen. So does moving the cover box.
        child: inParty && upright && !off && !adjust
            ? _uprightParty(s)
            : Row(
                children: [
                  Expanded(child: _stage(small)),
                  AnimatedSize(
                    duration: ms(context, 400),
                    curve: settle,
                    alignment: Alignment.centerLeft,
                    child: side
                        ? SizedBox(
                            width: math.min(380, s.width * .45),
                            height: double.infinity,
                            child: ColoredBox(color: const Color(0xff141519), child: SafeArea(left: false, child: _chat(small ? 18 : 24))),
                          )
                        : const SizedBox(height: double.infinity),
                  ),
                ],
              ),
      ),
    ));
  }

  Widget get _picture => engine?.view() ?? Art(widget.k, still: ep == 0 ? null : eps[at].still, big: true);

  Widget _fade(bool on, Widget child) => IgnorePointer(
    ignoring: !on || _brought,
    child: ExcludeFocus(
      excluding: !on,
      child: AnimatedOpacity(opacity: on ? 1 : 0, duration: ms(context, 250), child: child),
    ),
  );

  Widget _stage(bool small) => LayoutBuilder(
    builder: (context, b) {
      final w = b.maxWidth, h = b.maxHeight;
      // The picture keeps its shape; the cover box belongs to it, not the window.
      final shape = engine?.aspect ?? 16 / 9, vw = math.min(w, h * shape), vh = vw / shape, vx = (w - vw) / 2, vy = (h - vh) / 2;
      final up = (show || menu != _Menu.none) && !adjust && !trim && !off && _slide == null && !_fast, upSmall = up && menu == _Menu.none;
      final pad = small ? math.max(MediaQuery.paddingOf(context).left, w < 700 ? 20.0 : 56.0) : 40.0;
      final cover = Rect.fromLTWH(vx + vw * (50 - box.w / 2) / 100, vy + vh * (100 - box.y - box.h) / 100, vw * box.w / 100, vh * box.h / 100);
      return MouseRegion(
        cursor: up || adjust || trim || off ? MouseCursor.defer : SystemMouseCursors.none,
        onHover: (e) {
          if (e.kind != PointerDeviceKind.mouse || _hidAt != null && (e.position - _hidAt!).distance < 24) return;
          _hidAt = null;
          poke();
        },
        child: ClipRect(
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                child: isTv
                    ? GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        excludeFromSemantics: true,
                        onTap: () {
                          keys.requestFocus();
                          menu != _Menu.none ? act(() => menu = _Menu.none) : toggle();
                        },
                        child: Center(child: SizedBox(width: vw, height: vh, child: _picture)),
                      )
                    : _touch(w, Center(child: SizedBox(width: vw, height: vh, child: _picture))),
              ),
              if (box.on) Positioned.fromRect(rect: cover, child: IgnorePointer(child: ColoredBox(color: Color.fromRGBO(0, 0, 0, (adjust && !dimmed ? .5 : 1) * box.dark / 100)))),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: small ? h * .5 : 170,
                child: _fade(_fast || (small ? upSmall : up), const Scrim([(0, Color(0xb8000000)), (1, Color(0x00000000))], down: true)),
              ),
              Positioned(left: 0, right: 0, bottom: 0, height: small ? h * .6 : 320, child: _fade(_slide != null || trim || (small ? upSmall : up), const Scrim([(0, Color(0xe0000000)), (.12, Color(0xe0000000)), (.5, Color(0x80000000)), (1, Color(0x00000000))]))),
              if (!off && engine!.buffering && !(small && upSmall)) Center(child: SizedBox.square(dimension: 44, child: CircularProgressIndicator(strokeWidth: 3, color: white, semanticsLabel: tr('Loading')))),
              if (!off) ..._flying(small ? 17 : 26, faint: upSmall),
              if (!off) ..._cues(small, w),
              if (!off) _subtitles(small, up, h, cover),
              if (off) failed || !finding && which == null && !_anew ? _fail(small) : _ask(small),
              Positioned(left: pad, right: pad, top: small ? 16 : 30, child: _fade(off || (small ? upSmall : up), _top(small))),
              if (!off) ...[
                if (small)
                  Positioned.fill(
                    child: Align(
                      alignment: const Alignment(0, -.12),
                      child: _fade(upSmall, Row(mainAxisSize: MainAxisSize.min, spacing: w < 500 ? 24 : 44, children: [_jump('b10', 60, 38), _play(76, 36), _jump('f10', 60, 38)])),
                    ),
                  ),
                // The space between the buttons, from the timeline down.
                if (!small)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 150,
                    child: _fade(
                      up,
                      GestureDetector(
                        key: const Key('bar'),
                        behavior: HitTestBehavior.opaque,
                        excludeFromSemantics: true,
                        onTapUp: (d) {
                          keys.requestFocus();
                          if (menu != _Menu.none) return act(() => menu = _Menu.none);
                          // A finger here most likely just missed a button.
                          if (d.kind != PointerDeviceKind.mouse) return poke();
                          _hide?.cancel();
                          _hidAt = d.globalPosition;
                          hide();
                        },
                      ),
                    ),
                  ),
                Positioned(left: pad, right: pad, bottom: small ? 14 : 32, child: _fade(small ? upSmall : up, small ? _bottomSmall(w) : _bottom(w))),
                Positioned(left: pad, right: pad, bottom: small ? 58 : 106, child: _slideLine(small ? 14 : 15)),
                Positioned(right: pad, bottom: small ? 104 : 172, child: _introSlot(up && menu == _Menu.none)),
                if (nextUp && !adjust && !trim && _slide == null) Positioned(right: pad, top: small ? 16 : null, bottom: small ? null : 172, child: _nextCard(small)),
              ],
              _menus(small, w, h),
              _noteBar(small ? 74 : 112),
              if (adjust) ..._adjuster(small, cover, vw, vh),
              if (trim && !off) ..._trimmer(small, pad),
            ],
          ),
        ),
      );
    },
  );

  // Intro

  /// One place for all of it, so each takes over from the one before.
  Widget _introSlot(bool up) {
    final Widget child;
    if (adjust || trim || _slide != null) {
      child = const SizedBox();
    } else if (_marked) {
      child = _Marked(key: const ValueKey('marked'), onAdjust: inParty ? null : startTrim, onUndo: _unmark, onDone: _markedDone);
    } else if (intro) {
      child = Row(
        key: const ValueKey('skip'),
        mainAxisSize: MainAxisSize.min,
        children: [
          if (up && engine!.intro == null && !inParty) ...[Round('trim', 'Adjust intro', startTrim), const SizedBox(width: 10)],
          Btn('Skip intro', icon: 'skip', look: Look.white, onTap: () => seek(opening!.$2)),
        ],
      );
    } else if (up && _canMark) {
      child = Btn('Intro ends here', key: const ValueKey('mark'), icon: 'out', look: Look.glass, onTap: markIntro);
    } else {
      child = const SizedBox();
    }
    return AnimatedSwitcher(
      duration: ms(context, 250),
      switchInCurve: settle,
      layoutBuilder: (now, before) => Stack(alignment: Alignment.centerRight, children: [for (final x in before) IgnorePointer(child: ExcludeFocus(child: x)), ?now]),
      transitionBuilder: (child, a) => FadeTransition(opacity: a, child: ScaleTransition(scale: Tween(begin: .94, end: 1.0).animate(a), alignment: Alignment.centerRight, child: child)),
      child: child,
    );
  }

  List<Widget> _trimmer(bool small, double pad) => [
    // Nothing else reacts meanwhile.
    const Positioned.fill(child: ModalBarrier(dismissible: false)),
    Positioned(
      left: pad,
      right: pad,
      bottom: small ? 16 : 32,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    T('Adjust intro', z: small ? 19 : 24, w: 700, ls: -.02, lines: 1),
                    const SizedBox(height: 2),
                    const T('Used for every episode', z: 15, c: Color(0xffdcdde2), lines: 1),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Btn('Remove', px: 22, onTap: () => endTrim(drop: true)),
              const SizedBox(width: 10),
              Btn('Done', look: Look.white, px: 24, onTap: endTrim),
            ],
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, b) {
              // Room at both sides for a finger on the handles.
              const edge = 44.0, top = 26.0;
              final w = math.max(1.0, b.maxWidth - edge * 2), h = small ? 44.0 : 56.0;
              final x0 = edge + _cutFrom / _span * w, x1 = edge + _cutTo / _span * w;
              return SizedBox(
                height: top + h,
                child: Stack(
                  children: [
                    Positioned(left: edge - 22, right: edge - 22, top: top + 3, bottom: 3, child: DecoratedBox(decoration: BoxDecoration(color: wash(.2), borderRadius: BorderRadius.circular(10)))),
                    Positioned(
                      left: x0,
                      width: math.max(0, x1 - x0),
                      top: top,
                      bottom: 0,
                      child: DecoratedBox(decoration: BoxDecoration(color: wash(.3), border: const Border.symmetric(horizontal: BorderSide(color: white, width: 3)))),
                    ),
                    Positioned(left: x0 - edge, width: edge, top: 0, bottom: 0, child: _handle(false, top, w)),
                    Positioned(left: x1, width: edge, top: 0, bottom: 0, child: _handle(true, top, w)),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    ),
  ];

  Widget _handle(bool end, double top, double w) {
    final at = end ? _cutTo : _cutFrom, side = end ? Alignment.centerLeft : Alignment.centerRight;
    const r = Radius.circular(11);
    return Semantics(
      slider: true,
      label: tr(end ? 'Intro ends' : 'Intro starts'),
      value: clock(at),
      increasedValue: clock(at + 1),
      decreasedValue: clock(at - 1),
      onIncrease: () => _cut(end, at + 1),
      onDecrease: () => _cut(end, at - 1),
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeLeftRight,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: () => _cut(end, at),
          onHorizontalDragStart: (_) => _raw = at,
          onHorizontalDragUpdate: (d) => _cut(end, _raw += d.delta.dx / w * _span),
          child: Column(
            children: [
              SizedBox(height: top, child: Align(alignment: side, child: ExcludeSemantics(child: _time(clock(at), 44, a: end ? TextAlign.left : TextAlign.right)))),
              Expanded(
                child: Align(
                  alignment: side,
                  child: Container(
                    width: 22,
                    height: double.infinity,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: white, borderRadius: end ? const BorderRadius.horizontal(right: r) : const BorderRadius.horizontal(left: r)),
                    // The one the arrow keys move has the darker grip.
                    child: Container(width: 3, height: 20, decoration: BoxDecoration(color: ink.withValues(alpha: end == _atEnd ? .9 : .35), borderRadius: BorderRadius.circular(2))),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // Buttons

  Widget _icon(String i, String label, VoidCallback on, {double s = 48, double z = 26, double k = 1.8, Color? fill}) => Tooltip(
    message: label,
    excludeFromSemantics: true,
    child: Tap(
      r: s / 2,
      label: label,
      onTap: on,
      child: Container(width: s, height: s, alignment: Alignment.center, decoration: BoxDecoration(shape: BoxShape.circle, color: fill ?? wash(0)), child: Ic(i, size: z, stroke: k)),
    ),
  );

  Widget _jump(String i, double s, double z) => _icon(i, i == 'b10' ? 'Back 10 seconds' : 'Forward 10 seconds', () => seek(t + (i == 'b10' ? -10 : 10)), s: s, z: z, k: 1.7);

  Widget _play(double s, double z) => Tap(
    main: true,
    r: s / 2,
    label: playing ? 'Pause' : 'Play',
    onTap: toggle,
    child: Container(width: s, height: s, alignment: Alignment.center, decoration: const BoxDecoration(shape: BoxShape.circle, color: white), child: Ic(playing ? 'pause' : 'play', size: z, color: ink)),
  );

  Widget _label(String i, String t, _Menu m, {bool words = true, bool icon = true}) => Tap(
    r: 22,
    label: t,
    on: menu == m,
    onTap: () => open(m),
    child: AnimatedContainer(
      duration: ms(context, 150),
      height: 44,
      padding: EdgeInsets.fromLTRB(icon ? 12 : 14, 0, !icon ? 14 : words ? 15 : 12, 0),
      decoration: BoxDecoration(color: wash(menu == m ? .26 : 0), borderRadius: BorderRadius.circular(22)),
      child: Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: [if (icon) Ic(i, size: 22), if (words) T(t, w: 600)]),
    ),
  );

  Widget _top(bool small) => Row(
    children: [
      Round('back', tx('Back to ${title.name}', '返回《${title.name}》'), () => isTv ? Navigator.pop(context) : Navigator.maybePop(context), s: small ? 44 : 48),
      SizedBox(width: small ? 12 : 16),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            T(title.name, raw: true, z: small ? 16 : 20, w: 700, ls: -.015, lines: 1),
            const SizedBox(height: 2),
            T(ep == 0 ? title.caption : epLine(widget.k, ep), z: small ? 14 : 15, c: const Color(0xffdcdde2), lines: 1),
          ],
        ),
      ),
      if (!off) ...[
        Round('people', 'Watch together', party, s: small ? 44 : 48),
        if (ep > 0) ...[const SizedBox(width: 10), Round('eps', 'Episodes', () => open(_Menu.eps), s: small ? 44 : 48)],
      ],
    ],
  );

  Widget _time(String s, double w, {TextAlign? a, double z = 15}) => SizedBox(
    width: w,
    child: Text(s, textAlign: a, maxLines: 1, softWrap: false, overflow: TextOverflow.visible, style: ts(z, w: 600).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
  );

  Widget _scrub({bool preview = false, double z = 15}) {
    final wide = dur >= 3600 ? 66.0 : 50.0;
    return Row(
      children: [
        _time(clock(t), wide, z: z),
        Expanded(child: _Scrubber(t / dur, (p) => seek(p * dur), label: 'Position', time: (p) => clock(p * dur), ahead: engine == null ? 0 : engine!.ahead / dur, preview: preview, step: 10 / math.max(10, dur))),
        _time('-${clock(dur - t)}', wide + 8, a: TextAlign.right, z: z),
      ],
    );
  }

  Widget _bottom(double w) => Column(
    children: [
      _scrub(preview: true),
      const SizedBox(height: 10),
      SizedBox(
        height: 64,
        child: Row(
          spacing: 4,
          children: [
            _play(60, 28),
            const SizedBox(width: 4),
            _jump('b10', 52, 30),
            _jump('f10', 52, 30),
            // TVs have their own volume buttons.
            if (w > 520 && !isTv) _icon(mute || vol == 0 ? 'mute' : 'vol', mute ? 'Unmute' : 'Mute', () => act(() => mute = !mute)),
            if (w > 860 && !isTv)
              SizedBox(
                width: 96,
                child: _Line(mute ? 0 : vol / 100, (p) => act(() {
                  vol = p * 100;
                  mute = false;
                }), label: 'Volume'),
              ),
            const Spacer(),
            _label('cc', 'Subtitles', _Menu.subs, words: w > 740),
            _label('tune', 'Quality', _Menu.tune, words: w > 740),
            _label('src', 'Sources', _Menu.src, words: w > 740),
            if (_fills) _icon('full', full ? 'Leave full screen' : 'Full screen', fullScreen, z: 24),
          ],
        ),
      ),
    ],
  );

  Widget _bottomSmall(double w) => Column(
    children: [
      _scrub(z: 14),
      FittedBox(fit: BoxFit.scaleDown, child: Row(spacing: w < 440 ? 0 : 12, children: [_label('cc', 'Subtitles', _Menu.subs, icon: w >= 440), _label('tune', 'Quality', _Menu.tune, icon: w >= 440), _label('src', 'Sources', _Menu.src, icon: w >= 440), if (_fills) _icon('full', full ? 'Leave full screen' : 'Full screen', fullScreen, s: 44, z: 22)])),
    ],
  );

  // Subtitles

  Widget _subtitles(bool small, bool up, double h, Rect cover, {bool low = false}) {
    final words = _words;
    if (words.isEmpty) return const SizedBox();
    final z = (low ? 14 : small ? 19 : 28) * subSizes[app.subSize]! / zoom, inBox = box.on && !up;
    return AnimatedPositioned(
      duration: ms(context, 250),
      curve: settle,
      left: 0,
      right: 0,
      bottom: low ? 46 : inBox ? h - cover.center.dy : up ? (small ? 98 : 176) : (small ? 26 : 64),
      child: IgnorePointer(
        child: AnimatedSlide(
          duration: ms(context, 250),
          curve: settle,
          offset: Offset(0, inBox ? .5 : 0),
          child: Center(
            // A swipe's time needs their place.
            child: AnimatedOpacity(opacity: _slide == null ? 1 : 0, duration: ms(context, 150), child: Container(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 6),
              decoration: BoxDecoration(color: Color.fromRGBO(0, 0, 0, app.subShade ? .72 : 0), borderRadius: BorderRadius.circular(10)),
              child: Text(words, textAlign: TextAlign.center, style: subStyle(z)),
            )),
          ),
        ),
      ),
    );
  }

  List<Widget> _adjuster(bool small, Rect r, double vw, double vh) => [
    // Nothing else reacts while the box is being placed.
    const Positioned.fill(child: ModalBarrier(dismissible: false)),
    Positioned.fromRect(
      rect: r,
      child: Semantics(
        label: tr('Cover box. Arrow keys move it. Shift and arrow keys resize it.'),
        child: MouseRegion(
          cursor: SystemMouseCursors.grab,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanUpdate: (d) => moveBox(y: box.y - d.delta.dy / vh * 100),
            child: DecoratedBox(decoration: BoxDecoration(borderRadius: BorderRadius.circular(4), border: Border.all(color: white, width: 2))),
          ),
        ),
      ),
    ),
    Positioned(
      left: r.right - 22,
      top: r.top - 22,
      child: Semantics(
        label: tr('Resize the box'),
        child: MouseRegion(
          cursor: SystemMouseCursors.resizeUpRightDownLeft,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanUpdate: (d) => moveBox(w: box.w + d.delta.dx / vw * 200, h: box.h - d.delta.dy / vh * 100),
            child: SizedBox.square(
              dimension: 44,
              child: Center(child: Container(width: 20, height: 20, decoration: const BoxDecoration(color: white, shape: BoxShape.circle, boxShadow: [BoxShadow(color: Color(0x99000000), blurRadius: 6)]))),
            ),
          ),
        ),
      ),
    ),
    Positioned(
      left: 12,
      right: 12,
      top: small ? 16 : 30,
      child: Center(
        child: Glass(
          r: 30,
          heavy: true,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 8, 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (vw > 560) ...[const Flexible(child: T('Drag the box over the old subtitles', w: 600)), SizedBox(width: small ? 18 : 26)],
                const T('Darkness', w: 600),
                const SizedBox(width: 12),
                SizedBox(
                  width: small ? 90 : 120,
                  child: _Line(box.dark / 100, (p) => app.update(() {
                    box.dark = math.max(20, p * 100);
                    dimmed = true;
                  }), label: 'Darkness of the box'),
                ),
                const SizedBox(width: 14),
                Btn('Done', look: Look.white, h: 44, px: 24, onTap: endAdjust),
              ],
            ),
          ),
        ),
      ),
    ),
  ];

  // Menus

  Widget _head2(String t, [double top = 0]) => Padding(padding: EdgeInsets.only(top: top, bottom: 8, left: 12), child: T(t, z: 14, w: 600, c: grey));

  Widget _seg(List<String> l, String v, ValueChanged<String> on) => Seg(l, v, (x) => app.update(() => on(x)), fill: true, r: 11, fs: 14, h: 40);

  /// Tells two of the same language apart, or marks the show's own.
  String? _soundNote(Track x) {
    final id = tongueOf(x), title = x.title.trim();
    final twins = _sounds.where((y) => tongueOf(y) == id).length > 1;
    if (title.isNotEmpty && (twins || id.isEmpty) && (zh || !RegExp('[\u4e00-\u9fff]').hasMatch(title))) return title;
    return homeTongues(titleOf(widget.k)).contains(id) ? 'Original' : null;
  }

  /// The title of a subtitle, when it says more than its language.
  String? _titleOf(Track x) {
    final title = x.title.trim(), i = _own.indexOf(x);
    return title.isEmpty || title == writtenName(x, i) || !zh && RegExp('[\u4e00-\u9fff]').hasMatch(title) ? null : title;
  }

  static const _line = Divider(height: 1, thickness: 1, indent: 12, endIndent: 12, color: Color(0x1fffffff));

  /// One choice in a menu, with a tick at the end when it's on.
  Widget _choice(String name, String? sub, bool on, VoidCallback onTap) => Tap(
    r: 14,
    on: on,
    label: [tr(name), if (sub != null) tr(sub)].join(', '),
    onTap: onTap,
    child: Container(
      constraints: const BoxConstraints(minHeight: 56),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                T(name, z: 17, w: 600, ls: -.01, lines: 1, c: on ? white : const Color(0xffdcdde2)),
                if (sub != null) ...[const SizedBox(height: 2), T(sub, z: 14, c: grey, lines: 1)],
              ],
            ),
          ),
          if (on) const SizedBox(width: 36, child: Align(alignment: Alignment.centerRight, child: Ic('check', size: 24, stroke: 2.4))),
        ],
      ),
    ),
  );

  Widget _subsMenu(bool small) {
    // The close button of the small one sits in the corner.
    final corner = EdgeInsets.only(right: small ? 44 : 0, bottom: 8);
    if (_styling) {
      return Column(
        key: const ValueKey('style'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: corner,
            child: Tap(
              r: 14,
              label: tx('Back to subtitles', '返回字幕'),
              onTap: () => setState(() => _styling = false),
              child: Container(height: 48, padding: const EdgeInsets.only(left: 6, right: 14), child: Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: [const Ic('back', size: 22, stroke: 2.2), Flexible(child: h2('Style and timing', small ? 20 : 22))])),
            ),
          ),
          ..._styleRows(),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(padding: corner, child: Seg(const ['Subtitles', 'Audio'], _audioTab ? 'Audio' : 'Subtitles', (v) => setState(() => _audioTab = v == 'Audio'), fill: true, r: 11, fs: 15, h: 40)),
        for (final (i, x) in (_audioTab ? _soundRows() : _subRows()).indexed) ...[if (i > 0) _line, x],
      ],
    );
  }

  /// Only what can be heard in this video.
  List<Widget> _soundRows() => [
    for (final (i, x) in _sounds.indexed)
      // On its own and without a name, a number says nothing.
      _choice(_sounds.length == 1 && tongueOf(x).isEmpty ? 'Original audio' : soundName(x, i), _soundNote(x), x.id == _heard?.id, () => _hear(x).ignore()),
    if (_sounds.isEmpty) engine == null || engine!.pictures.isEmpty ? _quiet('Loading') : _choice('Original audio', null, true, () {}),
  ];

  Widget _quiet(String t) => Container(height: 56, alignment: Alignment.centerLeft, padding: const EdgeInsets.symmetric(horizontal: 12), child: Semantics(liveRegion: true, child: T(t, z: 15, c: grey)));

  /// Only what can be shown with this video.
  List<Widget> _subRows() {
    final en = _subIn('en'), cn = _subIn('zh'), now = _showing, own = _own;
    final looking = _net.values.any((x) => x.looking), failed = [for (final MapEntry(:key, value: x) in _net.entries) if (x.failed && _subIn(key) == null) key];
    void usual(String v) {
      _hand = null;
      app.update(() => app.sub = v);
      _sync();
    }

    bool on(Track x) => now.length == 1 && now.first.id == x.id;
    final all = [
      for (final (i, x) in own.indexed)
        _choice(writtenName(x, i), _titleOf(x) ?? 'In this video', on(x), () {
          if (on(x)) return;
          // The best of a language is kept for every video, another one only for this show.
          if (x.id == en?.id) return usual('English');
          if (x.id == cn?.id) return usual('简体中文');
          setState(() => _hand = x);
          _sync();
        }),
      for (final (v, x) in [('English', en), ('简体中文', cn)])
        if (x != null && !own.contains(x)) _choice(v, 'Found online', on(x), () => on(x) ? null : usual(v)),
      if (en != null && cn != null && en.id != cn.id) _choice('English and Chinese', 'Shown together', now.length == 2, () => usual('Both')),
    ];
    return [
      if (all.isNotEmpty) _choice('Off', null, now.isEmpty, () => usual('Off')),
      ...all,
      if (engine == null || engine!.pictures.isEmpty)
        _quiet('Loading')
      else if (looking)
        _quiet(all.isEmpty ? 'Looking for subtitles…' : 'Looking for more…')
      else if (failed.isNotEmpty)
        _choice('Try again', 'Can’t look online right now', false, () {
          for (final x in failed) {
            _online(x).ignore();
          }
          setState(() {});
        })
      else if (all.isEmpty)
        _quiet('No subtitles for this video'),
      if (app.danmu) _danmuRow(),
      Tap(
        r: 14,
        label: 'Style and timing',
        onTap: () => setState(() => _styling = true),
        child: const Padding(
          padding: EdgeInsets.symmetric(horizontal: 12),
          child: SizedBox(height: 56, child: Row(children: [Expanded(child: T('Style and timing', z: 16, w: 600, c: Color(0xffdcdde2))), Ic('next', size: 20, stroke: 2.2)])),
        ),
      ),
    ];
  }

  List<Widget> _styleRows() => [
    _head2('Subtitle size'),
    _seg(subSizes.keys.toList(), app.subSize, (v) => app.subSize = v),
    const SizedBox(height: 16),
    Row(
      children: [
        const Expanded(child: T('Timing', w: 600)),
        _icon('minus', 'Show subtitles earlier', () => setState(() => offset -= .5), s: 44, z: 20, k: 2.2, fill: wash(.1)),
        SizedBox(width: 106, child: Semantics(liveRegion: true, child: T(offset == 0 ? 'In sync' : tx('${offset.abs()}s ${offset > 0 ? 'later' : 'earlier'}', '${offset > 0 ? '延后' : '提前'} ${offset.abs()} 秒'), z: 14, w: 600, a: TextAlign.center))),
        _icon('plus', 'Show subtitles later', () => setState(() => offset += .5), s: 44, z: 20, k: 2.2, fill: wash(.1)),
      ],
    ),
    // Only for those from the internet, which can be made for another cut of the video.
    for (final (lang, name) in const [('en', 'English'), ('zh', '简体中文')])
      if (_net[lang] case final x? when !x.looking && x.next != null && _showing.any((y) => y.title == x.title))
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: SizedBox(width: double.infinity, child: Btn(tx('Wrong timing? Try other $name subtitles', '时间不对？换一个$name字幕'), h: 44, onTap: () => setState(() => _online(lang).ignore()))),
        ),
    const SizedBox(height: 12),
    Row(
      children: [
        const Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [T('Cover built-in subtitles', w: 600), SizedBox(height: 2), T('Adds a black box, remembered for this show', z: 13, c: grey)]),
        ),
        const SizedBox(width: 14),
        Switcher('Cover built-in subtitles', box.on, (v) => app.update(() => box.on = v)),
      ],
    ),
    if (box.on) Padding(padding: const EdgeInsets.only(top: 10), child: SizedBox(width: double.infinity, child: Btn('Move or resize the box', h: 44, onTap: startAdjust))),
    if (app.danmu) ...[
      _head2('Danmu size', 20),
      _seg(danmuSizes.keys.toList(), app.danmuSize, (v) => app.danmuSize = v),
      _head2('Danmu opacity', 16),
      _seg(danmuOpacities.keys.toList(), app.danmuOpacity, (v) => app.danmuOpacity = v),
    ],
  ];

  Widget _tuneMenu() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _head2('Quality'),
      if ((engine?.pictures.length ?? 0) > 1)
        _seg(const ['Auto', '4K', '1080p', '720p'], app.quality, (v) => app.quality = v)
      else
        Padding(padding: const EdgeInsets.only(left: 12, bottom: 4), child: T(engine == null || engine!.height == 0 ? 'Loading' : tx('${engine!.height}p, the only one in this video', '${engine!.height}p，此视频只有这一种'), w: 600)),
      _head2('Speed', 18),
      _seg(const ['0.75x', '1x', '1.25x', '1.5x', '2x'], app.speed, (v) => app.speed = v),
    ],
  );

  /// What a source is called, and where it is.
  (String, String) _source(String v) {
    if (v.startsWith('blob:')) return ('File on this device', 'On this device');
    final u = Uri.tryParse(v), web = v.startsWith('http');
    if (v.startsWith('magnet:')) return (u?.queryParameters['dn'] ?? 'Torrent', 'Torrent');
    var name = (web ? v.split('?').first : v).split(RegExp(r'[\\/]')).last;
    try {
      if (web) name = Uri.decodeComponent(name);
    } catch (_) {} // Not a proper address, so it is shown as it is.
    return (name.isEmpty ? u?.host ?? v : name, v == app.dl.ready(widget.k, ep)?.path ? 'Downloaded' : web ? u?.host ?? '' : isTorrent(v) ? 'Torrent' : 'On this device');
  }

  Widget _srcMenu(bool small) {
    final now = video, own = app.sourcesFor(widget.k, ep), dl = app.dl.ready(widget.k, ep)?.path;
    final torrents = {for (final x in _torrentChoices) x.src: x};
    final vod = now != null && now == _vodNow ? now : _vodChoice;
    final currentTorrent = _auto && now != null && now != vod && !torrents.containsKey(now);
    final all = {
      if (currentTorrent) now,
      ...torrents.keys.take(currentTorrent ? 2 : 3),
      ?vod,
      ?dl,
      if (now != null && !own.contains(now)) now,
      ...own,
    }.toList();
    final edit = _tidying && own.any((v) => v != now);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The close button of the small one sits in the corner.
        Padding(
          padding: EdgeInsets.only(left: 12, right: small ? 44 : 0, bottom: 8),
          child: SizedBox(
            height: 40,
            child: Row(
              children: [
                Expanded(child: h2('Sources', small ? 20 : 22)),
                if (own.any((v) => v != now))
                  Tap(
                    r: 20,
                    label: edit ? 'Done' : 'Edit',
                    onTap: () => setState(() => _tidying = !edit),
                    child: Container(height: 40, alignment: Alignment.center, padding: const EdgeInsets.symmetric(horizontal: 12), child: T(edit ? 'Done' : 'Edit', z: 15, w: 600, c: const Color(0xffdcdde2))),
                  ),
              ],
            ),
          ),
        ),
        for (final (i, v) in all.indexed) ...[
          if (i > 0) _line,
          _srcRow(v, v == now, edit, own.contains(v), torrent: torrents[v], vod: v == vod),
        ],
        if (_choiceRequest != null)
          const Padding(padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10), child: T('Finding sources…', z: 14, c: grey)),
        _line,
        Tap(
          r: 14,
          label: 'Add a file or link',
          onTap: _addSource,
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 12),
            child: SizedBox(height: 56, child: Row(children: [Expanded(child: T('Add a file or link', z: 16, w: 600, c: Color(0xffdcdde2))), SizedBox(width: 24, child: Center(child: Ic('plus', size: 20, stroke: 2.2, color: Color(0xffdcdde2))))])),
          ),
        ),
      ],
    );
  }

  Widget _srcRow(String v, bool on, bool edit, bool mine, {TorrentSource? torrent, bool vod = false}) {
    final (file, place) = _source(v);
    final (name, marks) = vod ? ('Chinese VOD', <String>[]) : versionOf(torrent != null && torrent.name.isNotEmpty ? torrent.name : file, title.name);
    final provider = vod ? '' : torrent != null && torrent.provider.isNotEmpty ? torrent.provider : place;
    final h = engine?.height ?? 0;
    // The one playing is known for sure.
    final quality = torrent?.quality ?? '';
    final all = [
      if (const {'4K', '1080p', '720p', '480p'}.contains(quality) && !marks.contains(quality)) quality,
      ...marks,
      if (quality.isEmpty && marks.isEmpty && on && h > 0) h > 1400 ? '4K' : '${h}p',
    ];
    return Row(
      children: [
        Expanded(
          child: Tap(
            r: 14,
            on: on,
            label: [tr(name), ...all, if (on) tr('Playing now') else if (provider.isNotEmpty) tr(provider)].join(', '),
            onTap: edit ? null : () => _swapTo(v, torrent: torrent, vod: vod, mine: mine),
            child: Container(
              constraints: const BoxConstraints(minHeight: 72),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        T(name, z: 17, w: 600, ls: -.01, lines: 1, c: on ? white : const Color(0xffdcdde2)),
                        // Its full name, to be sure before it goes.
                        if (edit && mine) ...[
                          const SizedBox(height: 5),
                          T(file, z: 13, c: grey, lines: 2, h: 1.35),
                        ] else if (all.isNotEmpty || on || provider.isNotEmpty) ...[
                          const SizedBox(height: 5),
                          Row(
                            children: [
                              for (final m in all)
                                Container(
                                  margin: const EdgeInsets.only(right: 6),
                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                  decoration: BoxDecoration(border: Border.all(color: wash(.34)), borderRadius: BorderRadius.circular(4)),
                                  child: T(m, z: 11, w: 700, ls: .02, c: const Color(0xffdcdde2)),
                                ),
                              if (on || provider.isNotEmpty) Flexible(child: T(on ? 'Playing now' : provider, z: 14, c: grey, lines: 1)),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (on) const SizedBox(width: 36, child: Align(alignment: Alignment.centerRight, child: Ic('check', size: 24, stroke: 2.4))),
                ],
              ),
            ),
          ),
        ),
        if (edit && mine && !on) Padding(padding: const EdgeInsets.only(right: 12), child: _icon('minus', tx('Remove $file', '移除 $file'), () => app.dropSource(widget.k, ep, v), s: 44, z: 18, k: 2.6, fill: wash(.14))),
      ],
    );
  }

  Widget _epsMenu(bool small) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(padding: const EdgeInsets.fromLTRB(8, 6, 8, 12), child: Row(children: [Expanded(child: h2('Episodes', 20)), if (!small) T('${episodes(eps.length)}   ', z: 14, c: grey)])),
      Expanded(
        child: ListView.builder(
          padding: EdgeInsets.zero,
          controller: ScrollController(initialScrollOffset: math.max(0, (at - 1) * 88.0)),
          itemExtent: 88,
          itemCount: eps.length,
          itemBuilder: (_, i) {
            final e = eps[i], on = e.n == ep, w = app.watched(widget.k, e.n), p = on ? _pct : w?.p;
            return Tap(
              r: 14,
              on: on,
              label: tx('Episode ${e.inSeason}, ${e.name}', '第 ${e.inSeason} 集，${e.name}'),
              onTap: () => on ? act(() => menu = _Menu.none) : go(e.n),
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(color: wash(on ? .12 : 0), borderRadius: BorderRadius.circular(14)),
                child: Row(
                  children: [
                    frame(Stack(fit: StackFit.expand, children: [Art(widget.k, still: e.still), if (p != null) Positioned(left: 7, right: 7, bottom: 6, child: bar(p))]), 70, w: 124, r: 9),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [T('${e.inSeason}. ${e.name}', w: 600, h: 1.3, lines: 2), const SizedBox(height: 3), T(on ? 'Playing now' : e.minutes > 0 ? mins(e.minutes) : '', z: 14, c: grey)],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    ],
  );

  Widget _menus(bool small, double w, double h) {
    final list = menu == _Menu.eps;
    final body = switch (menu) { _Menu.subs => _subsMenu(small), _Menu.tune => _tuneMenu(), _Menu.src => _srcMenu(small), _Menu.eps => _epsMenu(small), _ => null };
    final pad = list ? 14.0 : small ? 18.0 : 20.0;
    final inner = body == null
        ? null
        : Glass(
            r: 26,
            heavy: true,
            child: list ? Padding(padding: EdgeInsets.all(pad), child: body) : SingleChildScrollView(padding: EdgeInsets.all(pad), child: body),
          );
    final Widget panel;
    if (inner == null) {
      panel = const SizedBox(key: ValueKey(_Menu.none));
    } else if (small) {
      panel = Align(
        key: ValueKey(menu),
        alignment: Alignment.centerRight,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: SizedBox(
            width: math.min(396, w - 24),
            height: double.infinity,
            child: Trap(child: Stack(fit: StackFit.expand, children: [inner, Positioned(right: 10, top: 10, child: _icon('x', 'Close', () => act(() => menu = _Menu.none), s: 44, z: 20, k: 2.2, fill: const Color(0xf246464e)))])),
          ),
        ),
      );
    } else {
      panel = Align(
        key: ValueKey(menu),
        alignment: list ? Alignment.topRight : Alignment.bottomRight,
        child: Padding(
          padding: EdgeInsets.fromLTRB(40, 90, 40, list ? 40 : 158),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 440, maxHeight: 640),
            child: Trap(child: inner),
          ),
        ),
      );
    }
    return Positioned.fill(
      child: AnimatedSwitcher(
        duration: ms(context, 220),
        reverseDuration: ms(context, 140),
        switchInCurve: settle,
        layoutBuilder: (now, old) => Stack(fit: StackFit.expand, children: [for (final o in old) IgnorePointer(child: o), ?now]),
        transitionBuilder: (c, a) => FadeTransition(
          opacity: a,
          child: ScaleTransition(scale: Tween(begin: .96, end: 1.0).animate(a), alignment: list ? Alignment.topRight : Alignment.bottomRight, child: c),
        ),
        child: panel,
      ),
    );
  }

  // Cards and notices

  Widget _noteBar(double top) => Positioned(
    left: 12,
    right: 12,
    top: top,
    child: IgnorePointer(
      child: AnimatedOpacity(
        opacity: note.isEmpty ? 0 : 1,
        duration: ms(context, 200),
        child: Center(
          child: note.isEmpty ? const SizedBox(height: 45) : Semantics(liveRegion: true, child: Glass(heavy: true, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 13), child: T(note, w: 600)))),
        ),
      ),
    ),
  );

  Widget _nextCard(bool small) {
    final e = after!;
    return SizedBox(
      width: small ? 290 : 340,
      child: Glass(
        r: 22,
        heavy: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(height: small ? 100 : 180, child: Art(widget.k, still: e.still)),
            Padding(
              padding: small ? const EdgeInsets.fromLTRB(14, 11, 14, 14) : const EdgeInsets.fromLTRB(18, 16, 18, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  T(tx('Next episode in ${math.max(0, (leaveAt - t).ceil())}s', '${math.max(0, (leaveAt - t).ceil())} 秒后播放下一集'), z: 14, c: grey),
                  const SizedBox(height: 3),
                  T('${e.inSeason}. ${e.name}', z: small ? 16 : 18, w: 700, ls: -.01, lines: 1),
                  SizedBox(height: small ? 10 : 14),
                  Row(spacing: 8, children: [Expanded(child: Btn('Play now', look: Look.white, h: 44, px: 8, onTap: () => go(e.n))), Expanded(child: Btn('Watch credits', h: 44, px: 8, onTap: () => act(() => next = false)))]),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Shown while a torrent's video is looked up.
  Widget get _finding => Over(children: [
    SizedBox.square(dimension: 44, child: CircularProgressIndicator(strokeWidth: 3, color: white, semanticsLabel: tr('Loading'))),
    const SizedBox(height: 20),
    T(searching ? 'Choosing the best source' : kIsWeb || app.torrents == 'TorBox' ? 'Asking TorBox for this video' : 'Looking for people sharing this', z: 16, a: TextAlign.center),
    const SizedBox(height: 20),
    Btn('Cancel', onTap: () => isTv ? Navigator.pop(context) : Navigator.maybePop(context)),
  ]);

  Widget _ask(bool small) => Positioned.fill(
    child: finding
        ? _finding
        : which != null
        ? WhichFile(ep, which!, small: small, (x) {
            app.parts[(widget.k, ep)] = x;
            act(_load);
          })
        : ChooseVideo(ep, small: small, use),
  );

  Widget _fail(bool small) => Positioned.fill(
    child: LayoutBuilder(
      builder: (context, box) {
        // Beside the penguin, or above it on an upright phone.
        final w = box.maxWidth, h = box.maxHeight, tall = w < 700 && h > w, side = small ? 20.0 : 48.0;
        final bird = tall ? math.min(h * .5, w * 1.04) : math.min(h * .76, w * .5), wide = bird * 1180 / 1194;
        final a = tall ? TextAlign.center : TextAlign.start;
        return DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(tall ? 0 : -.48, 1),
              radius: 1.1,
              colors: const [Color(0xff3a0710), Color(0xff17050a), Color(0xff050609)],
              stops: const [0, .5, 1],
            ),
          ),
          child: Stack(
            children: [
              Positioned(left: w * (tall ? .5 : .27) - wide / 2, bottom: 0, width: wide, height: bird, child: const Penguin()),
              Positioned(
                left: tall ? side : w * .51,
                right: side,
                top: small ? 66 : 0,
                bottom: tall ? bird : 0,
                child: Align(
                  alignment: tall ? Alignment.center : Alignment.centerLeft,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 560),
                      child: Semantics(
                        liveRegion: true,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: tall ? CrossAxisAlignment.center : CrossAxisAlignment.start,
                          children: [
                            T('This ${ep == 0 ? 'movie' : 'episode'} won’t play right now', z: small ? 24 : 36, w: 700, ls: -.025, h: 1.15, a: a),
                            const SizedBox(height: 12),
                            T(trouble.isNotEmpty ? tr(trouble) : engine == null ? tr('HYFLIX couldn’t find a video for this. Try again later, or add your own in Sources.') : engine?.needsApp ?? false ? tr('This browser can’t play this kind of video. The HYFLIX app can.') : tx('Check that the file or link still works, and that you’re online. Your place at ${clock(t)} is kept.', '请检查文件或链接是否有效，以及网络是否正常。你的进度 ${clock(t)} 已保留。'), z: small ? 15 : 16, c: const Color(0xffd9dae0), h: 1.5, a: a),
                            SizedBox(height: small ? 18 : 24),
                            Wrap(spacing: 12, runSpacing: 12, alignment: tall ? WrapAlignment.center : WrapAlignment.start, children: [Btn('Try again', look: Look.white, px: 28, onTap: retry), Btn('Sources', onTap: () => open(_Menu.src))]),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    ),
  );

  // Watch party

  Widget _uprightParty(Size s) {
    final top = math.max(MediaQuery.paddingOf(context).top, 12.0), h = s.width * 9 / 16;
    final cover = Rect.fromLTWH(s.width * (50 - box.w / 2) / 100, h * (100 - box.y - box.h) / 100, s.width * box.w / 100, h * box.h / 100);
    final all = ColoredBox(
      color: const Color(0xff141519),
      child: Column(
        children: [
          Container(
            color: const Color(0xff000000),
            padding: EdgeInsets.only(top: top),
            height: top + h,
            child: Stack(
              fit: StackFit.expand,
              children: [
                _picture,
                _touch(s.width, const Scrim([(0, Color(0xbf000000)), (.6, Color(0x1a000000)), (1, Color(0x73000000))])),
                ..._flying(14),
                ..._cues(true, s.width),
                if (box.on) Positioned.fromRect(rect: cover, child: IgnorePointer(child: ColoredBox(color: Color.fromRGBO(0, 0, 0, box.dark / 100)))),
                // Above the time bar, which always shows here.
                _subtitles(true, true, h, cover, low: true),
                if (engine!.buffering) Center(child: SizedBox.square(dimension: 72, child: CircularProgressIndicator(strokeWidth: 3, color: white, semanticsLabel: tr('Loading')))),
                Positioned(left: 12, top: 10, child: Round('back', tx('Back to ${title.name}', '返回《${title.name}》'), () => Navigator.maybePop(context), s: 44)),
                Positioned(
                  right: 12,
                  top: 10,
                  child: Row(
                    spacing: 8,
                    children: [
                      Round('cc', 'Subtitles', () => open(_Menu.subs), s: 44),
                      Round('tune', 'Quality', () => open(_Menu.tune), s: 44),
                      Round('src', 'Sources', () => open(_Menu.src), s: 44),
                      if (ep > 0) Round('eps', 'Episodes', () => open(_Menu.eps), s: 44),
                    ],
                  ),
                ),
                if (_slide == null) Center(child: Row(mainAxisSize: MainAxisSize.min, spacing: 26, children: [_jump('b10', 52, 32), _play(60, 28), _jump('f10', 52, 32)])),
                Positioned(left: 16, right: 16, bottom: 6, child: _fade(_slide == null, _scrub(z: 13))),
                Positioned(left: 16, right: 16, bottom: 6, child: _slideLine(13)),
                _noteBar(8),
              ],
            ),
          ),
          Expanded(child: _chat(18)),
        ],
      ),
    );
    return Stack(fit: StackFit.expand, children: [all, SafeArea(child: Stack(fit: StackFit.expand, children: [_menus(true, s.width, s.height)]))]);
  }

  void post() {
    final m = msg.text.trim();
    if (m.isEmpty) return;
    msg.clear();
    room.say(m);
  }

  Widget _chat(double pad) {
    final p = app.party!, who = here;
    Widget small(String t, VoidCallback on, [Look look = Look.grey]) => Btn(t, h: 44, look: look, onTap: on);
    Widget sub(String t) => Padding(padding: const EdgeInsets.only(top: 4), child: T(t, c: const Color(0xffc9cad1), h: 1.45));
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(pad, pad, pad, 14),
          child: SizedBox(
            width: double.infinity,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: switch (head) {
                _Head.normal => [
                  Row(
                    spacing: 8,
                    children: [
                      Expanded(child: h2('Watch party', 20)),
                      small('Invite', () => setState(() => head = _Head.invite)),
                      p.host ? small('End', () => setState(() => head = _Head.end)) : small('Leave', leaveParty),
                    ],
                  ),
                  sub(who.isEmpty ? 'Just you so far' : andList(['You', ...who])),
                ],
                _Head.invite => [
                  h2('Invite someone', 20),
                  sub('They can join now and catch up to you.'),
                  Padding(padding: const EdgeInsets.only(top: 12, bottom: 14), child: Semantics(label: p.code.split('').join(' '), excludeSemantics: true, child: T(spaced(p.code), raw: true, z: 30, w: 700, ls: .05, h: 1.2))),
                  Row(
                    spacing: 8,
                    children: [
                      _CopyBtn(key: const ValueKey('copy')),
                      small('Done', () => setState(() => head = _Head.normal)),
                    ],
                  ),
                ],
                _Head.end => [
                  h2('End the party?', 20),
                  sub(tx('${who.isEmpty ? 'The code stops working.' : 'It stops for ${andList(who)} too.'} Everyone’s place is saved.', '${who.isEmpty ? '邀请码将失效。' : '${andList(who)}也会停止观看。'}所有人的进度都会保存。')),
                  const SizedBox(height: 14),
                  Row(spacing: 8, children: [small('End party', leaveParty, Look.white), small('Keep watching', () => setState(() => head = _Head.normal))]),
                ],
              },
            ),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            reverse: true,
            padding: EdgeInsets.symmetric(horizontal: pad),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 14,
              children: [
                if (who.isEmpty) const T('Friends appear here as they join.', z: 14, c: grey, a: TextAlign.center),
                for (final x in p.said)
                  if (x.who.isEmpty)
                    T(x.text, raw: true, z: 13, c: grey, a: TextAlign.center)
                  else if (!x.me)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 10,
                      children: [
                        ExcludeSemantics(child: Container(width: 34, height: 34, alignment: Alignment.center, decoration: BoxDecoration(color: tintOf(x.who), shape: BoxShape.circle), child: T(initial(x.who), raw: true, z: 14, w: 600))),
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [T(x.who, raw: true, z: 13, w: 600, c: grey), const SizedBox(height: 3), T(x.text, raw: true, z: 16, h: 1.4)])),
                      ],
                    )
                  else
                  Align(
                    alignment: Alignment.centerRight,
                    child: FractionallySizedBox(
                      widthFactor: .8,
                      alignment: Alignment.centerRight,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Container(padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 9), decoration: BoxDecoration(color: white, borderRadius: BorderRadius.circular(18)), child: T(x.text, raw: true, z: 16, c: ink, h: 1.35)),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(pad, 16, pad, pad),
          child: Field(
            null,
            name: 'Message the party',
            hint: 'Message',
            ctrl: msg,
            h: 48,
            r: 24,
            fs: 16,
            tint: wash(.1),
            // The next message can be typed straight away.
            stay: true,
            onSubmit: (_) => post(),
            trail: Padding(padding: const EdgeInsets.all(2), child: Round('send', 'Send', post, look: Look.white, s: 44)),
          ),
        ),
      ],
    );
  }
}

class _CopyBtn extends StatefulWidget {
  const _CopyBtn({super.key});
  @override
  State<_CopyBtn> createState() => _CopyBtnState();
}

class _CopyBtnState extends State<_CopyBtn> {
  bool done = false;
  @override
  Widget build(BuildContext context) => Btn(
    done ? 'Copied' : 'Copy invite',
    look: Look.white,
    h: 44,
    onTap: () {
      copyInvite();
      setState(() => done = true);
    },
  );
}

/// Says the intro was saved, and leaves by itself after three seconds.
class _Marked extends StatefulWidget {
  const _Marked({super.key, required this.onAdjust, required this.onUndo, required this.onDone});
  final VoidCallback? onAdjust;
  final VoidCallback onUndo, onDone;
  @override
  State<_Marked> createState() => _MarkedState();
}

class _MarkedState extends State<_Marked> with SingleTickerProviderStateMixin {
  // The time to read it stays the same with less motion.
  late final _left = AnimationController(vsync: this, duration: const Duration(seconds: 3), animationBehavior: AnimationBehavior.preserve)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed && mounted) widget.onDone();
    });
  bool _over = false, _in = false;

  /// Waits while someone is about to press something in it.
  void _run() => _over || _in || MediaQuery.accessibleNavigationOf(context) ? _left.stop() : _left.forward();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _run();
  }

  @override
  void dispose() {
    _left.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) {
      _over = true;
      _run();
    },
    onExit: (_) {
      _over = false;
      _run();
    },
    child: Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (x) {
        _in = x;
        _run();
      },
      child: Glass(
        r: 26,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 6, 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ExcludeSemantics(
                child: SizedBox.square(
                  dimension: 26,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Positioned.fill(
                        child: AnimatedBuilder(
                          animation: _left,
                          builder: (_, _) => CircularProgressIndicator(value: 1 - _left.value, strokeWidth: 2, color: white, backgroundColor: wash(.25)),
                        ),
                      ),
                      const Ic('tick', size: 16, stroke: 2.2),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Semantics(liveRegion: true, child: const T('Saved for this show', w: 600)),
              const SizedBox(width: 8),
              if (widget.onAdjust != null) Btn('Adjust', look: Look.bare, h: 44, px: 14, onTap: widget.onAdjust),
              Btn('Undo', look: Look.bare, h: 44, px: 14, onTap: widget.onUndo),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Position bar. Follows the finger exactly, and previews under the mouse.
class _Scrubber extends StatefulWidget {
  const _Scrubber(this.p, this.onSeek, {required this.label, required this.time, this.ahead = 0, this.preview = false, this.step = .02});
  final double p, ahead;
  final ValueChanged<double> onSeek;
  final String label;
  final String Function(double) time;

  /// How far one press on a TV remote goes.
  final double step;

  /// Shows the time under the mouse.
  final bool preview;
  @override
  State<_Scrubber> createState() => _ScrubberState();
}

class _ScrubberState extends State<_Scrubber> {
  double? hover, drag;
  final node = Reach();

  @override
  void initState() {
    super.initState();
    node.addListener(() => mounted ? setState(() {}) : null);
  }

  @override
  void dispose() {
    node.dispose();
    super.dispose();
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    final right = e.logicalKey == LogicalKeyboardKey.arrowRight;
    if (e is KeyUpEvent || !right && e.logicalKey != LogicalKeyboardKey.arrowLeft) return KeyEventResult.ignored;
    widget.onSeek((widget.p + (right ? widget.step : -widget.step)).clamp(0, 1));
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, b) {
      final w = b.maxWidth, p = (drag ?? widget.p).clamp(0.0, 1.0), peek = drag ?? hover;
      double of(double x) => (x / w).clamp(0.0, 1.0);
      void end() {
        if (drag != null) widget.onSeek(drag!);
        setState(() => drag = null);
      }

      return Semantics(
        slider: true,
        label: tr(widget.label, context),
        value: widget.time(p),
        increasedValue: widget.time(math.min(1, p + .02)),
        decreasedValue: widget.time(math.max(0, p - .02)),
        onIncrease: () => widget.onSeek(math.min(1, p + .02)),
        onDecrease: () => widget.onSeek(math.max(0, p - .02)),
        child: Focus(focusNode: node, canRequestFocus: isTv, skipTraversal: !isTv, onKeyEvent: _key, child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onHover: (e) => setState(() => hover = of(e.localPosition.dx)),
          onExit: (_) => setState(() => hover = null),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) => widget.onSeek(of(d.localPosition.dx)),
            onHorizontalDragStart: (d) => setState(() => drag = of(d.localPosition.dx)),
            onHorizontalDragUpdate: (d) => setState(() => drag = of(d.localPosition.dx)),
            onHorizontalDragEnd: (_) => end(),
            onHorizontalDragCancel: end,
            child: SizedBox(
              height: 44,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.centerLeft,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: SizedBox(
                      height: 6,
                      width: w,
                      child: Stack(children: [Positioned.fill(child: ColoredBox(color: wash(.26))), SizedBox(width: w * widget.ahead.clamp(p, 1.0), height: 6, child: ColoredBox(color: wash(.3))), SizedBox(width: w * p, height: 6, child: const ColoredBox(color: red))]),
                    ),
                  ),
                  Positioned(left: w * p - 8, child: AnimatedScale(scale: node.hasPrimaryFocus ? 1.7 : 1, duration: ms(context, 150), child: Container(width: 16, height: 16, decoration: const BoxDecoration(color: white, shape: BoxShape.circle, boxShadow: [BoxShadow(color: Color(0x80000000), blurRadius: 5, offset: Offset(0, 1))])))),
                  if (widget.preview && peek != null)
                    Positioned(
                      left: (w * peek - 96).clamp(0, math.max(0, w - 192)),
                      bottom: 40,
                      width: 192,
                      child: IgnorePointer(
                        child: Text(widget.time(peek), textAlign: TextAlign.center, style: ts(15, w: 600, sh: const [Shadow(blurRadius: 4, offset: Offset(0, 1))])),
                      ),
                    ),
                ],
              ),
            ),
          ),
        )),
      );
    },
  );
}

/// Thin line for volume and darkness.
class _Line extends StatelessWidget {
  const _Line(this.p, this.onSet, {required this.label});
  final double p;
  final ValueChanged<double> onSet;
  final String label;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, b) {
      void put(double x) => onSet((x / b.maxWidth).clamp(0.0, 1.0));
      return Semantics(
        slider: true,
        label: tr(label, context),
        value: '${(p * 100).round()}%',
        increasedValue: '${(math.min(1, p + .1) * 100).round()}%',
        decreasedValue: '${(math.max(0, p - .1) * 100).round()}%',
        onIncrease: () => onSet(math.min(1, p + .1)),
        onDecrease: () => onSet(math.max(0, p - .1)),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => put(d.localPosition.dx),
            onHorizontalDragUpdate: (d) => put(d.localPosition.dx),
            child: SizedBox(
              height: 44,
              child: Center(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: SizedBox(
                    height: 4,
                    child: Stack(children: [Positioned.fill(child: ColoredBox(color: wash(.3))), Positioned.fill(child: Align(alignment: Alignment.centerLeft, child: FractionallySizedBox(widthFactor: p.clamp(0, 1), child: const ColoredBox(color: white, child: SizedBox.expand()))))]),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
