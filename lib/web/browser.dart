/// What device.dart does, in a browser.
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'package:media_kit/media_kit.dart';
import 'package:web/web.dart';

/// iPhones only let a video itself fill the screen, not a page.
bool get canFill => document.fullscreenEnabled;
Future<void> fillScreen(bool on) async {
  try {
    if (on) {
      await document.documentElement!.requestFullscreen().toDart;
    } else if (document.fullscreenElement != null) {
      await document.exitFullscreen().toDart;
    }
  } catch (_) {} // The browser said no, and nothing changes.
}

/// Calls [f] when the person leaves full screen with the browser's own Esc. Returns how to stop.
void Function() onLeftFull(void Function() f) {
  final on = ((Event _) => document.fullscreenElement == null ? f() : null).toJS;
  document.addEventListener('fullscreenchange', on);
  return () => document.removeEventListener('fullscreenchange', on);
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

/// An address for an MKV this browser couldn't open, see web/mkv.js. Empty when it can't play what is
/// inside either, null when the video isn't an MKV.
Future<String?> repack(String src) async {
  final m = await importModule('${document.baseURI}mkv.js'.toJS).toDart;
  return (await m.callMethod<JSPromise<JSString?>>('repack'.toJS, src.toJS).toDart)?.toDart;
}

Future<void> setMpv(Player p, String k, String v) async {}
Future<String> getMpv(Player p, String k) async => '[]';
Future<void> tellMpv(Player p, List<String> x) async {}
