/// What device.dart does, in a browser.
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'package:media_kit/media_kit.dart';
import 'package:web/web.dart';

/// iPhones only let a video itself fill the screen, not a page. It then has the phone's own buttons.
int? browserMemoryMiB() {
  final gib = window.navigator.getProperty<JSNumber?>('deviceMemory'.toJS);
  return gib == null ? null : (gib.toDartDouble * 1024).round();
}

bool get canFill => document.fullscreenEnabled || fillsVideoOnly;
bool get fillsVideoOnly => !document.fullscreenEnabled && HTMLVideoElement().has('webkitEnterFullscreen');

void Function()? _left;
HTMLVideoElement? _filled;
TextTrack? _track;
VTTCue? _cue;

Future<void> fillScreen(bool on) async {
  try {
    if (!document.fullscreenEnabled) {
      on ? _fillVideo() : _filled?.callMethod<JSAny?>('webkitExitFullscreen'.toJS);
    } else if (on) {
      await document.documentElement!.requestFullscreen().toDart;
    } else if (document.fullscreenElement != null) {
      await document.exitFullscreen().toDart;
    }
  } catch (_) {
    _left?.call(); // The browser said no, and nothing changes.
  }
}

void _fillVideo() {
  final all = document.querySelectorAll('video'), v = all.item(all.length - 1) as HTMLVideoElement;
  v.callMethod<JSAny?>('webkitEnterFullscreen'.toJS);
  if (v != _filled) {
    _filled = v;
    _track = v.addTextTrack('subtitles', 'HYFLIX');
    _cue = null;
    v.addEventListener('webkitendfullscreen', ((Event _) {
      _track?.mode = 'disabled';
      _left?.call();
    }).toJS);
  }
  _track!.mode = 'showing';
}

/// The page's own subtitles are out of sight while an iPhone shows only the video, so it gets them too.
void captions(String text) {
  final v = _filled, track = _track;
  if (v == null || track == null || track.mode != 'showing') return;
  if (_cue case final old?) {
    if (old.text == text) return;
    track.removeCue(old);
    _cue = null;
  }
  if (text.isNotEmpty) track.addCue(_cue = VTTCue(v.currentTime, v.currentTime + 60, text));
}

/// Calls [f] when full screen ends without the app asking. Returns how to stop.
void Function() onLeftFull(void Function() f) {
  _left = f;
  final on = ((Event _) => document.fullscreenElement == null ? f() : null).toJS;
  document.addEventListener('fullscreenchange', on);
  return () {
    if (_left == f) _left = null;
    document.removeEventListener('fullscreenchange', on);
  };
}

/// Calls [f] when a stream has stopped and trying again didn't help, see index.html. Returns how to stop.
void Function() onStreamLost(void Function() f) => _on('hyflix-stream-lost', f);

/// Calls [f] when the browser took the app's picture away and it must be drawn again, see tool/heal.mjs.
void onRedraw(void Function() f) => _on('hyflix-redraw', f);

void Function() _on(String name, void Function() f) {
  final on = ((Event _) => f()).toJS;
  window.addEventListener(name, on);
  return () => window.removeEventListener(name, on);
}

class Note {
  Note._(this._name);
  final String _name;
  static Future<Note> of(String name) async => Note._(name);

  Future<String?> read() async => window.localStorage.getItem(_name);
  void write(String text) {
    try {
      window.localStorage.setItem(_name, text);
    } catch (_) {} // Full or switched off. The account still has it.
  }

  void delete() => window.localStorage.removeItem(_name);
}

/// An MKV made ready for this browser, see web/mkv.js. Null when the video isn't an MKV. [at] is where to open it,
/// empty when the browser can't play what is inside. [line] gets the track, start, end, whether it is ass, and the text.
class RepackSession {
  final controller = AbortController();
  void cancel() => controller.abort();
}

Future<({String at, String tracks, void Function(String) hear, void Function() close})?> repack(RepackSession session, String src, double from, void Function(int, double, double, bool, String) line) async {
  final m = await importModule('${document.baseURI}mkv.js'.toJS).toDart;
  void tell(JSNumber id, JSNumber a, JSNumber b, JSBoolean ass, JSString text) => line(id.toDartInt, a.toDartDouble, b.toDartDouble, ass.toDart, text.toDart);
  final x = await m.callMethodVarArgs<JSPromise<JSObject?>>('repack'.toJS, [src.toJS, from.toJS, tell.toJS, session.controller.signal]).toDart;
  if (x == null) return null;
  String text(String k) => x.getProperty<JSString?>(k.toJS)?.toDart ?? '';
  return (at: text('at'), tracks: text('tracks'), hear: (String id) => x.callMethod<JSAny?>('hear'.toJS, id.toJS), close: () => x.callMethod<JSAny?>('close'.toJS));
}

Future<void> setMpv(Player p, String k, String v) async {}
Future<String> getMpv(Player p, String k) async {
  if (k != 'frame-drop-count' && k != 'total-frames') return '[]';
  final video = await _videoOf(p);
  if (video == null || !video.has('getVideoPlaybackQuality')) return '';
  final quality = video.getVideoPlaybackQuality();
  return (k == 'total-frames' ? quality.totalVideoFrames : quality.droppedVideoFrames).toString();
}

Future<HTMLVideoElement?> _videoOf(Player player) async {
  final instances = window.getProperty<JSObject?>(r'$com.alexmercerind.media_kit.instances'.toJS);
  final handle = await player.handle;
  return instances?.getProperty<HTMLVideoElement?>(handle.toString().toJS);
}

void releaseBrowserVideo(Player player) {
  _releaseVideo(player).ignore();
}

Future<void> _releaseVideo(Player player) async {
  final video = await _videoOf(player);
  if (video == null) return;
  if (window.has('hyflixReleaseHls')) window.callMethod<JSAny?>('hyflixReleaseHls'.toJS, video);
  if (_filled != video) return;
  _filled = null;
  _track = null;
  _cue = null;
}
Future<void> tellMpv(Player p, List<String> x) async {}
