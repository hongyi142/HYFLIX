import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart' hide Track;
import 'package:media_kit_video/media_kit_video.dart';
import 'cues.dart';
import 'remote.dart' show isTv;
import 'sound.dart';
import 'playback_resources.dart';
import 'web/device.dart' if (dart.library.js_interop) 'web/browser.dart';

/// A subtitle, sound or picture track inside a video.
class Track {
  const Track(this.id, {this.lang = '', this.title = '', this.height = 0, this.main = false});
  final String id, lang, title;
  final int height;

  /// The file asks for this one.
  final bool main;
}

/// Plays one video. The player screen makes a new one for each video.
abstract class Engine extends ChangeNotifier {
  /// Seconds. [dur] is 0 until the video has loaded, [ahead] is how far it has downloaded.
  double t = 0, dur = 0, ahead = 0, aspect = 16 / 9;
  /// An exact start time in seconds when switching between releases.
  double? startAt;
  int height = 0;
  bool playing = true, buffering = true, ended = false, failed = false;

  /// It failed because this browser can't play what is inside, not because of the link.
  bool needsApp = false;

  /// What the first and second subtitle say now.
  List<String> lines = const ['', ''];
  List<Track> subs = const [], audios = const [], pictures = const [];

  /// Known only when the video has named chapters.
  (double, double)? intro;
  double? credits;

  /// [from] is where to start, 0 to 100. [slow] waits longer for the first picture.
  VoidCallback? onDegraded;
  void open(String src, double from, {bool slow = false});
  void play();
  void pause();
  void seek(double to);
  void speed(double x);
  void volume(double x);
  void delaySubs(double seconds);
  void pickSubs(Track? first, Track? second);

  /// Adds a subtitle file to the video, in a browser its text. It turns up in [subs] under [title].
  Future<void> addSubs(String path, String lang, String title);
  void pickAudio(Track? x);
  void pickPicture(Track? x);
  Widget view();
}

/// Swapped out in tests.
Engine Function() newEngine = kIsWeb ? _Web.new : _Mpv.new;

bool isEnglish(Track s) => writtenIn(s) == 'en';
bool isChinese(Track s) => const ['zh', 'yue'].contains(writtenIn(s));

/// The best subtitle for a language: full before forced, Simplified before Traditional.
/// One that names no language is never taken for it: it can be chosen by hand.
Track? subFor(List<Track> all, bool Function(Track) speaks) {
  int marks(Track s) => (RegExp('forced|sign|song|comment|sdh', caseSensitive: false).hasMatch(s.title) ? 2 : 0) + (RegExp('繁|tradit|cht|hant|[-_]tw|[-_]hk', caseSensitive: false).hasMatch('${s.title} ${s.lang}') ? 1 : 0);
  final hits = all.where(speaks).toList()..sort((a, b) => marks(a) - marks(b));
  return hits.firstOrNull;
}

/// Finds the opening and the credits by their chapter names.
((double, double)?, double?) marksIn(List chapters, double dur) {
  (double, double)? intro;
  double? credits;
  for (final (i, c) in chapters.indexed) {
    final name = '${c['title'] ?? ''}'.trim(), at = (c['time'] as num).toDouble();
    final end = i + 1 < chapters.length ? (chapters[i + 1]['time'] as num).toDouble() : dur;
    if (intro == null && at < dur / 2 && RegExp(r'^(intro|opening|op)\b|片头', caseSensitive: false).hasMatch(name)) intro = (at, end);
    if (at > dur / 2 && RegExp(r'^(end )?credits\b|^(ending|outro|ed)\b|片尾', caseSensitive: false).hasMatch(name)) credits ??= at;
  }
  return (intro, credits);
}

// A replacement waits for media_kit to stop the previous player and detach its output.
Future<void>? pendingRelease;

class _Mpv extends Engine with WidgetsBindingObserver {
  _Mpv() {
    WidgetsBinding.instance.addObserver(this);
    if (budget == PlaybackBudget.low) PaintingBinding.instance.imageCache.clear();
    final s = _p.stream;
    _on = [
      s.position.listen((x) {
        // After a seek, places from before it can still arrive.
        final at = x.inMilliseconds / 1000, to = _to;
        if (to != null && (at - to).abs() > 3 && _since.elapsedMilliseconds < 4000) return;
        _to = null;
        _revive(at);
        // The clock shows whole seconds, so redraw only that often.
        final same = at.floor() == t.floor();
        t = at;
        if (!same) notifyListeners();
      }),
      s.duration.listen((x) {
        if (x == Duration.zero) return;
        dur = x.inMilliseconds / 1000;
        _late.cancel();
        _marks();
        notifyListeners();
      }),
      s.buffer.listen((x) => ahead = x.inMilliseconds / 1000),
      s.buffering.listen((x) => _set(() => buffering = x)),
      s.playing.listen((x) => _set(() => playing = x)),
      s.completed.listen((x) => _set(() {
        // Stopping well before the end means the connection dropped.
        x && t < dur - 15 ? failed = true : ended = x;
      })),
      s.subtitle.listen((x) => _set(() => lines = [...x])),
      s.width.listen((_) => _shape()),
      s.height.listen((_) => _shape()),
      s.tracks.listen((x) {
        List<Track> real(List l) => [for (final a in l) if (a.id != 'auto' && a.id != 'no') Track(a.id, lang: a.language ?? '', title: a.title ?? '', main: a.isDefault ?? false, height: a is VideoTrack ? a.h ?? 0 : 0)];
        final v = real([for (final a in x.video) if (a.albumart != true) a]);
        // The lists empty themselves at the end of a video.
        if (v.isEmpty) return;
        _set(() {
          subs = real(x.subtitle);
          audios = real(x.audio);
          pictures = v;
        });
      }),
      // Small faults are reported here too, so it only counts if nothing has loaded.
      // Outside a browser the video often still opens after one, such as while TorBox is fetching it.
      s.error.listen((e) {
        if (_waits(e)) return;
        if (dur > 0) {
          _errors++;
          return;
        }
        if (kIsWeb) return _fail();
        _doubt ??= Timer(const Duration(seconds: 8), () => dur == 0 ? _fail() : null);
      }),
    ];
  }

  final _p = Player(configuration: PlayerConfiguration(title: 'HYFLIX', bufferSize: budget.forward << 20));
  // Left alone, Android copies every picture through main memory, which TVs and projectors are too slow for.
  // Straight to the graphics chip first, then the copy, then without the video chip.
  late final _screen = VideoController(_p, configuration: VideoControllerConfiguration(hwdec: isTv ? 'mediacodec,mediacodec-copy' : null));
  late final List<StreamSubscription> _on;
  final _since = Stopwatch();
  double? _to, _failedAt;
  Timer? _doubt;
  bool _gone = false;
  bool _slow = false;
  late final Timer _late = Timer(Duration(seconds: _slow ? 180 : 45), () => dur == 0 ? _fail() : null);

  final _health = PlaybackHealth();
  Timer? _monitor;
  bool _sampling = false;
  int _errors = 0, _samples = 0;
  int? _totalFrames;
  String _decoder = '';

  @override
  void didHaveMemoryPressure() {
    PaintingBinding.instance.imageCache.clear();
    debugPrint('HYFLIX memory pressure at ${t.round()}s');
    if (!kIsWeb) {
      _prop('demuxer-max-back-bytes', '2097152').ignore();
    }
  }

  void _watch() {
    _monitor ??= Timer.periodic(const Duration(seconds: 5), (_) {
      if (_gone || _sampling) return;
      _sampling = true;
      _sample().whenComplete(() => _sampling = false).ignore();
    });
  }

  Future<void> _sample() async {
    if (!playing || ended || failed || dur <= 0 || _to != null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused) {
      _health.reset();
      return;
    }
    Future<String> read(String key) async => _gone ? '' : await getMpv(_p, key);
    final decoder = kIsWeb ? 'browser' : await read('hwdec-current');
    final codec = kIsWeb ? 'browser' : await read('video-codec');
    final drops = int.tryParse(await read('frame-drop-count'));
    final frames = kIsWeb ? int.tryParse(await read('total-frames')) : null;
    final previousFrames = _totalFrames;
    _totalFrames = frames;
    final fps = kIsWeb ? 0.0 : double.tryParse(await read('container-fps')) ?? 0;
    final frameDelta = frames != null && previousFrames != null ? frames - previousFrames : null;
    if (_gone || !playing || ended || failed || _to != null) return;
    final seconds = ahead - t;
    if (_samples++ % 6 == 0 || _decoder != decoder || _errors > 0) {
      debugPrint('HYFLIX ${budget.name} t=${t.round()}s ${height}p codec=$codec decoder=$decoder ahead=${seconds.round()}s drops=$drops errors=$_errors');
      _decoder = decoder;
      _errors = 0;
    }
    if (buffering || seconds < 3 || dur - t < 15 ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      _health.reset();
    } else if (_health.sample(t, drops, fps, frames: frameDelta)) {
      debugPrint('HYFLIX sustained playback degradation at ${t.round()}s');
      _health.reset();
      onDegraded?.call();
    }
  }

  void _set(VoidCallback f) {
    f();
    if (!_gone) notifyListeners();
  }

  /// Browsers may want a press before they play with sound. The video itself is fine then.
  bool _waits(String e) => kIsWeb && RegExp(r'play\(\)|not allowed|interact|abort', caseSensitive: false).hasMatch(e);

  void _fail() => _set(() => failed = true);

  /// A video that keeps moving after it was given up on does play. One last report can still follow a real stop.
  void _revive(double at) {
    if (!failed || !playing) return _failedAt = null;
    _failedAt ??= at;
    if (at - _failedAt! > 1) _set(() => failed = false);
  }

  void _shape() {
    final w = _p.state.width ?? 0, h = _p.state.height ?? 0;
    if (w > 0 && h > 0) {
      _set(() {
        aspect = w / h;
        height = h;
      });
    }
  }

  Future<void> _prop(String k, String v) async {
    if (!_gone) await setMpv(_p, k, v);
  }

  Future<void> _marks() async {
    try {
      final (i, c) = marksIn(jsonDecode(await getMpv(_p, 'chapter-list')) as List, dur);
      _set(() {
        intro = i;
        credits = c;
      });
    } catch (_) {} // No chapters, so nothing to skip.
  }

  @override
  void open(String src, double from, {bool slow = false}) {
    _slow = slow;
    _late;
    // The video view is only attached when [view] is drawn. Without one, as in
    // headless checks, waiting for a video controller would need a frame that
    // never comes and the 45 second limit would fail a good file.
    () async {
      try {
        // Slow servers get time to answer, and subtitle files next to a video are found.
        await _prop('network-timeout', slow ? '170' : '40');
        await _prop('sub-auto', 'fuzzy');
        if (!kIsWeb) {
          await _prop('cache-on-disk', 'no');
          await _prop('demuxer-max-back-bytes', '${budget.backward << 20}');
          if (budget == PlaybackBudget.low) await _prop('cache-secs', '20');
        }
        if (_gone) return;
        _watch();
        await _prop('start', startAt?.toStringAsFixed(3) ?? '${from.clamp(0, 99).toStringAsFixed(3)}%');
        if (!_gone) await _p.open(Media(src));
      } catch (_) {
        _fail();
      }
    }();
  }

  @override
  void play() => _p.play().ignore();
  @override
  void pause() {
    _health.reset();
    _p.pause().ignore();
  }
  @override
  void seek(double to) {
    _health.reset();
    _aim(to);
    _p.seek(Duration(milliseconds: (to * 1000).round())).ignore();
  }

  /// Shows the place asked for before the video is there.
  void _aim(double to) {
    _set(() {
      _to = t = to;
      ended = false;
    });
    _since
      ..reset()
      ..start();
  }

  @override
  void speed(double x) => _p.setRate(x).ignore();
  @override
  void volume(double x) => _p.setVolume(x).ignore();
  @override
  void delaySubs(double s) {
    _prop('sub-delay', '$s').ignore();
    _prop('secondary-sub-delay', '$s').ignore();
  }

  @override
  void pickSubs(Track? a, Track? b) {
    lines = const ['', ''];
    // One track can't be in both places, so the second is cleared first.
    () async {
      await _prop('secondary-sid', 'no');
      await _prop('sid', a?.id ?? 'no');
      if (b != null) await _prop('secondary-sid', b.id);
    }().ignore();
  }

  @override
  Future<void> addSubs(String path, String lang, String title) async {
    if (!_gone) await tellMpv(_p, ['sub-add', path, 'auto', title, lang]);
  }

  @override
  void pickAudio(Track? x) => _p.setAudioTrack(x == null ? AudioTrack.auto() : AudioTrack(x.id, null, null)).ignore();
  @override
  void pickPicture(Track? x) => _p.setVideoTrack(x == null ? VideoTrack.auto() : VideoTrack(x.id, null, null)).ignore();

  @override
  Widget view() => Video(controller: _screen, controls: NoVideoControls, fill: const Color(0xff000000), subtitleViewConfiguration: const SubtitleViewConfiguration(visible: false));

  @override
  void dispose() {
    _gone = true;
    WidgetsBinding.instance.removeObserver(this);
    onDegraded = null;
    _monitor?.cancel();
    _late.cancel();
    _doubt?.cancel();
    for (final x in _on) {
      x.cancel();
    }
    final release = _p.dispose().catchError((Object error) {
      debugPrint('HYFLIX player cleanup failed: ${error.runtimeType}');
    });
    final previous = pendingRelease;
    final barrier = pendingRelease = previous == null ? release : Future.wait([previous, release]).then<void>((_) {});
    barrier.whenComplete(() {
      if (identical(pendingRelease, barrier)) pendingRelease = null;
    });
    super.dispose();
  }
}

/// The browser's own player. It starts at 0 and knows nothing of subtitle files, so both are done here.
/// shortcut: only an MKV has its sounds and subtitles listed, hls.js picks the picture size. TorBox makes another stream for another sound.
class _Web extends _Mpv {
  _Web() {
    _on.add(_p.stream.duration.listen((x) {
      if (x == Duration.zero || pictures.isNotEmpty) return;
      final from = startAt?.clamp(0, dur).toDouble() ?? _from / 100 * dur;
      if (startAt != null || from > 1) seek(from);
      _set(() => pictures = [Track('1', height: height)]);
    }));
    _on.add(_p.stream.position.listen((_) => _say()));
    // A repackaged video can also stop halfway, when its pieces no longer arrive.
    _on.add(_p.stream.error.listen((e) => _repacked && dur > 0 && !_waits(e) ? super._fail() : null));
  }

  Timer? _last;

  /// Every jump starts a download. The first goes at once, and of quick ones after it only the last.
  @override
  void seek(double to) {
    final quick = _since.isRunning && _since.elapsedMilliseconds < 400;
    _last?.cancel();
    if (!quick) return super.seek(to);
    _aim(to);
    _last = Timer(const Duration(milliseconds: 300), () => super.seek(to));
  }

  void Function()? _unlisten;
  bool _repacked = false, _sealed = false;
  void Function(String)? _swap;
  void Function()? _close;
  Timer? _limit;

  @override
  void _fail() {
    needsApp = _sealed;
    super._fail();
  }

  /// Browsers don't say which sounds and subtitles an MKV has, and iPhones and iPads don't open one at all.
  final _session = RepackSession();

  Future<void> _repack(String src, VoidCallback plain) async {
    try {
      final x = await repack(_session, src, _from, _heardLine).timeout(const Duration(seconds: 40), onTimeout: () {
        _session.cancel();
        return null;
      });
      if (_gone) return x?.close();
      if (x == null || x.at.isEmpty) {
        _sealed = x != null;
        return plain();
      }
      final has = jsonDecode(x.tracks) as Map;
      List<Track> list(String k) => [for (final y in has[k] as List) Track('${y['id']}', lang: '${y['lang']}', title: '${y['title']}', main: y['main'] == true)];
      _swap = x.hear;
      _close = x.close;
      _repacked = true;
      audios = list('audios');
      subs = list('subs');
      _limit = Timer(const Duration(seconds: 60), () => dur == 0 ? _fail() : null);
      await _p.open(Media(x.at));
    } catch (_) {
      // Not readable from here, but the browser itself may open it.
      if (!_gone && !_repacked) plain();
    }
  }

  void _heardLine(int id, double from, double to, bool ass, String text) {
    if (_gone) return;
    final all = _files['$id'] ??= [], x = cueOf(from, to, text, ass: ass);
    // Going back brings the same lines again.
    if (x != null && !all.any((y) => y.from == x.from && y.text == x.text)) all.add(x);
  }

  @override
  void dispose() {
    _limit?.cancel();
    _last?.cancel();
    _unlisten?.call();
    _session.cancel();
    _close?.call();
    _files.clear();
    releaseBrowserVideo(_p);
    super.dispose();
  }

  double _from = 0, _delay = 0;
  final _files = <String, List<Cue>>{};
  List<String> _picked = const [];

  void _say() {
    String now(int i) => i < _picked.length ? cueAt(_files[_picked[i]] ?? const [], t - _delay) : '';
    final a = now(0), b = now(1);
    if (a != lines[0] || b != lines[1]) _set(() => lines = [a, b]);
  }

  @override
  void open(String src, double from, {bool slow = false}) {
    _watch();
    _from = from.clamp(0, 99);
    void plain() => super.open(src, from, slow: slow);
    if (!src.contains('m3u8')) return _repack(src, plain).ignore();
    _unlisten = onStreamLost(super._fail);
    plain();
  }

  @override
  void delaySubs(double s) {
    _delay = s;
    _say();
  }

  @override
  void pickSubs(Track? a, Track? b) {
    _picked = [?a?.id, ?b?.id];
    _say();
  }

  @override
  Future<void> addSubs(String path, String lang, String title) async {
    _files[title] = cuesIn(path);
    _set(() => subs = [...subs, Track(title, lang: lang, title: title)]);
  }

  /// Otherwise the browser's video takes every press meant for the player.
  @override
  Widget view() => IgnorePointer(child: super.view());

  @override
  void pickAudio(Track? x) => x == null ? null : _swap?.call(x.id);
  @override
  void pickPicture(Track? x) {}
}
