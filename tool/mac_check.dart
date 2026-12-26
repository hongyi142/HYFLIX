// Started by the Mac build to prove the packaged app can load its torrent engine and its player. Not part of the app.
import 'dart:io';
import 'package:flutter/widgets.dart';
import 'package:libtorrent_flutter/libtorrent_flutter.dart';
import 'package:media_kit/media_kit.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await LibtorrentFlutter.init(fetchTrackers: false);
    stdout.writeln('torrent engine ok');
    MediaKit.ensureInitialized();
    await Player().stop();
    stdout.writeln('player ok');
    await stdout.flush();
    exit(0);
  } catch (e) {
    stdout.writeln('FAILED: $e');
    await stdout.flush();
    exit(1);
  }
}
