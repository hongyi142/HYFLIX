import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyflix/fetch.dart';
import 'package:hyflix/state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a download asked for again from another link starts clean, also after waiting its turn', () async {
    final root = await Directory.systemTemp.createTemp('hyflix-test');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => root.path);
    final real = fetch, busy = Completer<String>(), seen = Completer<bool>();
    final dl = Downloads();
    addTearDown(() async {
      dl.close();
      fetch = real;
      await root.delete(recursive: true);
    });
    fetch = (d, dir, _, _) async {
      if (d.k == 'm1') return busy.future;
      seen.complete(await File('${dir.path}/video.part').exists());
      return Completer<String>().future;
    };
    await dl.load('someone');
    await dl.moveTo(root.path);
    dl.add('m1', 0, 'https://a/first.mp4');
    dl.add('m2', 0, 'https://a/old.mp4');
    final part = File('${dl.dirOf(dl.of('m2', 0)!).path}/video.part');
    await part.create(recursive: true);
    dl.remove([dl.of('m2', 0)!]);
    dl.add('m2', 0, 'https://a/new.mp4');
    // Past the ten seconds, while it still waits behind the first one.
    await Future<void>.delayed(const Duration(milliseconds: 10500));
    dl.remove([dl.of('m1', 0)!]);
    busy.completeError('stopped');
    expect(await seen.future, isFalse);
  });

  test('settings from a newer version are sent back, and leave with the person', () {
    final app = AppState();
    app.restore({'set': {...app.keep()['set']!, 'speed': '2x', 'fromTheFuture': true}});
    expect(app.keep()['set'], containsPair('fromTheFuture', true));
    expect(app.keep()['set'], containsPair('speed', '2x'));
    app.signOut();
    expect(app.keep()['set'], isNot(contains('fromTheFuture')));
  });
}
