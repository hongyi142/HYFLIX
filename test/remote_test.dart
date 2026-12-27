import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyflix/remote.dart';

void main() {
  const search = Rect.fromLTWH(840, 16, 40, 40), box = Rect.fromLTWH(150, 90, 650, 40), left = Rect.fromLTWH(40, 210, 280, 220), right = Rect.fromLTWH(640, 210, 280, 220);

  test('the nearest row wins, even when it is not right below', () => expect(nextRow(search, [right, left, box], down: true), 2));
  test('within a row, what is most in line wins', () {
    expect(nextRow(const Rect.fromLTWH(700, 90, 60, 40), [left, right], down: true), 1);
    expect(nextRow(const Rect.fromLTWH(660, 500, 200, 100), [left, right, box], down: false), 1);
  });
  test('below something wide, a row starts at its left', () => expect(nextRow(box, [right, left], down: true), 1));
  test('to the side, the same row wins', () {
    expect(nextBeside(left, [box, search, right], right: true), 2);
    expect(nextBeside(right, [box, search, left], right: false), 2);
    expect(nextBeside(box, [left, right], right: true, any: false), null);
  });
  test('nothing further on', () => expect(nextRow(box, [search], down: true), null));
}
