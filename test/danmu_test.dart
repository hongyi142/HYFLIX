import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyflix/danmu.dart';
import 'package:hyflix/engine.dart';

class _Paused extends ChangeNotifier implements Engine {
  @override
  double t = 5;
  @override
  bool playing = false, buffering = false, ended = false;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  testWidgets('letters that arrive while paused are drawn', (t) async {
    await t.pumpWidget(Directionality(textDirection: TextDirection.ltr, child: Danmu(_Paused(), const [Flyer(4, 0xffffff, '好')], z: 20, opacity: 1)));
    CustomPainter? painter() => t.widget<CustomPaint>(find.descendant(of: find.byType(Danmu), matching: find.byType(CustomPaint))).painter;
    final before = painter();
    await t.binding.handleSystemMessage(<String, dynamic>{'type': 'fontsChange'});
    await t.pump();
    expect(painter(), isNot(same(before)));
  });

  test('comments never touch or catch up within a row, and crowds are thinned', () {
    final all = [for (var i = 0; i < 400; i++) Flyer(i * .15, 0xffffff, '好' * (1 + i * 7 % 23))];
    const w = 900.0, z = 20.0;
    double left(Flyer x, double t) => w - (w + wide(x.text, z)) * (t - x.at) / crossing;
    final out = rows(all, w, z, 5);
    expect(out.length, inInclusiveRange(20, 399));
    for (var r = 0; r < 5; r++) {
      final row = [for (final (x, i) in out) if (i == r) x];
      for (var i = 1; i < row.length; i++) {
        final a = row[i - 1], b = row[i];
        for (var t = b.at; t < a.at + crossing; t += .1) {
          expect(left(b, t), greaterThanOrEqualTo(left(a, t) + wide(a.text, z) - .01));
        }
      }
    }
  });
}
