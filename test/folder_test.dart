import 'package:flutter_test/flutter_test.dart';
import 'package:hyflix/state.dart';

void main() {
  test('folders are kept with the account and follow My List', () {
    final x = AppState()..list = ['t1', 'm2', 't3'];
    final id = x.putFolder(null, 'Weekend', ['t3', 't1']);
    expect(x.inFolder(x.folder(id)!), ['t1', 't3']);
    x.toggleSaved('t1');
    expect(x.inFolder(x.folder(id)!), ['t3']);
    x.putFolder(id, 'Sunday', ['m2']);
    final y = AppState()..restore(x.keep());
    expect([for (final d in y.folders) (d.id, d.name, d.keys.join())], [(id, 'Sunday', 'm2')]);
    expect([for (final k in y.list) if (!y.inAnyFolder(k)) k], ['t3']);
    y.toggleSaved('t9');
    expect(y.toast.value!.file, 't9');
    y.addToFolder(y.folder(id)!, ['t9']);
    expect(y.inFolder(y.folder(id)!), ['t9', 'm2']);
    y.toast.value!.undo!();
    expect(y.inFolder(y.folder(id)!), ['m2']);
    y.dropFolder(id);
    expect(y.keep().keys.where((k) => k.startsWith('folder/')), isEmpty);
  });
}
