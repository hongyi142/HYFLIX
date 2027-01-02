/// The app's own window and files, see browser.dart for the same in a browser.
library;

import 'dart:io';
import 'package:media_kit/media_kit.dart';
import 'package:path_provider/path_provider.dart';
import 'package:window_manager/window_manager.dart';

/// Whether anything can leave full screen without the app being told.
void releaseBrowserVideo(Player player) {}
int? browserMemoryMiB() => null;

const canFill = true, fillsVideoOnly = false;
Future<void> fillScreen(bool on) => windowManager.setFullScreen(on);

/// Only iPhone browsers need them, see browser.dart.
void captions(String text) {}

/// Only browsers leave full screen by themselves.
void Function() onLeftFull(void Function() f) => () {};

/// Only in browsers, see browser.dart.
void Function() onStreamLost(void Function() f) => () {};
void onRedraw(void Function() f) {}

Future<String> _path(String name) async => '${(await getApplicationSupportDirectory()).path}/$name';

/// Small texts kept on this device.
class Note {
  Note._(this._file);
  final File _file;
  static Future<Note> of(String name) async => Note._(File(await _path(name)));

  Future<String?> read() async => await _file.exists() ? _file.readAsString() : null;

  /// Swapped in whole, so a crash halfway can't damage it.
  void write(String text) {
    try {
      _file.parent.createSync(recursive: true);
      File('${_file.path}.new')
        ..writeAsStringSync(text)
        ..renameSync(_file.path);
    } on FileSystemException {
      // Tried again with the next change.
    }
  }

  void delete() {
    try {
      _file.deleteSync();
    } on FileSystemException {
      // Nothing was written yet.
    }
  }
}

/// The app opens MKV by itself.
class RepackSession {
  void cancel() {}
}

Future<({String at, String tracks, void Function(String) hear, void Function() close})?> repack(RepackSession session, String src, double from, void Function(int, double, double, bool, String) line) async => null;

Future<void> setMpv(Player p, String k, String v) => (p.platform as NativePlayer).setProperty(k, v);
Future<String> getMpv(Player p, String k) => (p.platform as NativePlayer).getProperty(k);
Future<void> tellMpv(Player p, List<String> x) => (p.platform as NativePlayer).command(x);
