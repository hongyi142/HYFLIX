import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart' hide Track;
import 'package:media_kit_video/media_kit_video.dart';
import 'ui.dart' show isDesktopOs;

/// A subtitle, sound or picture track inside a video.
class Track {
  const Track(this.id, {this.lang = '', this.title = '', this.height = 0});
  final String id, lang, title;
  final int height;
}

/// Plays one video. The player screen makes a new one for each video.
abstract class Engine extends ChangeNotifier {
  /// Seconds. [dur] is 0 until the video has loaded, [ahead] is how far it has downloaded.
  double t = 0, dur = 0, ahead = 0, aspect = 16 / 9;
  int height = 0;
  bool playing = true, buffering = true, ended = false, failed = false;

  /// What the first and second subtitle say now.
  List<String> lines = const ['', ''];
  List<Track> subs = const [], audios = const [], pictures = const [];

  /// Known only when the video has named chapters.
  (double, double)? intro;
  double? credits;

  /// [from] is where to start, 0 to 100. [slow] waits longer for the first picture.
  void open(String src, double from, {bool slow = false});
  void play();
  void pause();
  void seek(double to);
  void speed(double x);
  void volume(double x);
  void delaySubs(double seconds);
  void pickSubs(Track? first, Track? second);
  void pickAudio(Track? x);
  void pickPicture(Track? x);
  Widget view();
}

/// Swapped out in tests.
Engine Function() newEngine = _Mpv.new;

bool _names(Track s, String codes, String words) => RegExp('^($codes)([-_]|\$)', caseSensitive: false).hasMatch(s.lang) || RegExp('$words|(^|[ ._\\-\\[(])($codes)([ ._\\-\\])]|\$)', caseSensitive: false).hasMatch(s.title);
bool isEnglish(Track s) => _names(s, 'en|eng', 'english|英文|英语');
bool isChinese(Track s) => _names(s, 'zh|chi|zho|chs|cht|cmn|yue|sc|tc', 'chinese|中文|中字|简|繁|国语|普通话');

/// The best subtitle for a language: full before forced, Simplified before Traditional.
/// A lone track that names no language is taken for whichever was asked.
Track? subFor(List<Track> all, bool Function(Track) speaks) {
  int marks(Track s) => (RegExp('forced|sign|song|comment|sdh', caseSensitive: false).hasMatch(s.title) ? 2 : 0) + (RegExp('繁|tradit|cht|hant|[-_]tw|[-_]hk', caseSensitive: false).hasMatch('${s.title} ${s.lang}') ? 1 : 0);
  final hits = all.where(speaks).toList()..sort((a, b) => marks(a) - marks(b));
  if (hits.isNotEmpty) return hits.first;
  return all.length == 1 && !isEnglish(all[0]) && !isChinese(all[0]) && ['', 'und'].contains(all[0].lang) ? all[0] : null;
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

class _Mpv extends Engine {
  _Mpv() {
    final s = _p.stream;
    _on = [
      s.position.listen((x) {
        // After a seek, places from before it can still arrive.
        final at = x.inMilliseconds / 1000, to = _to;
        if (to != null && (at - to).abs() > 3 && _since.elapsedMilliseconds < 4000) return;
        _to = null;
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
        List<Track> real(List l) => [for (final a in l) if (a.id != 'auto' && a.id != 'no') Track(a.id, lang: a.language ?? '', title: a.title ?? '', height: a is VideoTrack ? a.h ?? 0 : 0)];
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
      s.error.listen((_) => dur == 0 ? _fail() : null),
    ];
  }

  final _p = Player(configuration: PlayerConfiguration(title: 'HYFLIX', bufferSize: (isDesktopOs ? 128 : 48) * 1024 * 1024));
  late final _screen = VideoController(_p);
  late final List<StreamSubscription> _on;
  final _since = Stopwatch();
  double? _to;
  bool _gone = false;
  bool _slow = false;
  late final Timer _late = Timer(Duration(seconds: _slow ? 180 : 45), () => dur == 0 ? _fail() : null);

  void _set(VoidCallback f) {
    f();
    if (!_gone) notifyListeners();
  }

  void _fail() => _set(() => failed = true);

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
    if (!_gone) await (_p.platform as NativePlayer).setProperty(k, v);
  }

  Future<void> _marks() async {
    try {
      final (i, c) = marksIn(jsonDecode(await (_p.platform as NativePlayer).getProperty('chapter-list')) as List, dur);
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
        await _prop('start', '${from.clamp(0, 99).toStringAsFixed(3)}%');
        if (!_gone) await _p.open(Media(src));
      } catch (_) {
        _fail();
      }
    }();
  }

  @override
  void play() => _p.play().ignore();
  @override
  void pause() => _p.pause().ignore();
  @override
  void seek(double to) {
    _set(() {
      _to = t = to;
      ended = false;
    });
    _since
      ..reset()
      ..start();
    _p.seek(Duration(milliseconds: (to * 1000).round())).ignore();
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
  void pickAudio(Track? x) => _p.setAudioTrack(x == null ? AudioTrack.auto() : AudioTrack(x.id, null, null)).ignore();
  @override
  void pickPicture(Track? x) => _p.setVideoTrack(x == null ? VideoTrack.auto() : VideoTrack(x.id, null, null)).ignore();

  @override
  Widget view() => Video(controller: _screen, controls: NoVideoControls, fill: const Color(0xff000000), subtitleViewConfiguration: const SubtitleViewConfiguration(visible: false));

  @override
  void dispose() {
    _gone = true;
    _late.cancel();
    for (final x in _on) {
      x.cancel();
    }
    _p.dispose().ignore();
    super.dispose();
  }
}
