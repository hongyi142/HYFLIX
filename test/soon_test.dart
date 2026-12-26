import 'package:flutter_test/flutter_test.dart';
import 'package:hyflix/data.dart';

void main() {
  test('sorts what is coming by day', () {
    final now = DateTime(2026, 12, 27, 23);
    Map<String, dynamic> ep(int n, String date) => {'s': 1, 'n': n, 'date': date};
    learn([
      {'k': 't1', 'kind': 'show', 'soon': [ep(6, '2026-12-26'), ep(7, '2026-12-28'), ep(8, '2026-12-28'), ep(9, '2027-01-04')]},
      {'k': 't2', 'kind': 'show', 'last': ep(3, '2026-12-27'), 'next': ep(4, '2027-01-03')},
      {'k': 'm3', 'kind': 'movie'},
    ]);
    List<(String, int)> on(int day) => [for (final (t, l) in airingOn(['t1', 't2', 'm3'], day, now)) (t.k, l.length)];
    expect([on(0), on(1), on(2)], [[('t2', 1)], [('t1', 2)], []]);
    expect([nextUp(titleOf('t1'), now)?.n, nextUp(titleOf('t2'), now)?.n, nextUp(titleOf('m3'), now)], [7, 3, null]);
  });
}
