import 'package:flutter_test/flutter_test.dart';
import 'package:hyflix/playback_resources.dart';

void main() {
  test('selects device budgets with room for hardware reservations', () {
    PlaybackBudget pick(int? ram, {bool desktop = false, bool tv = false}) =>
        PlaybackBudget.select(ram, desktop: desktop, tv: tv);
    expect(pick(null, tv: true), PlaybackBudget.low);
    expect(pick(null), PlaybackBudget.standard);
    expect(pick(1800, tv: true), PlaybackBudget.low);
    expect(pick(3740, tv: true), PlaybackBudget.standard);
    expect(pick(4096, desktop: true), PlaybackBudget.low);
    expect(pick(7900, desktop: true), PlaybackBudget.standard);
    expect(pick(15900, desktop: true), PlaybackBudget.high);
    expect(pick(16384), PlaybackBudget.standard);
  });

  test('requires sustained stalls and resets after progress or seeking', () {
    final health = PlaybackHealth();
    for (final t in [5, 5, 5, 10, 10, 10]) {
      expect(health.sample(t.toDouble(), null, 0), isFalse);
    }
    expect(health.sample(10, null, 0), isTrue);
    health.reset();
    expect(health.sample(10, null, 0), isFalse);
  });

  test('only repeated heavy frame loss triggers recovery', () {
    final health = PlaybackHealth();
    expect(health.sample(0, 0, 24), isFalse);
    expect(health.sample(5, 90, 24), isFalse);
    expect(health.sample(10, 91, 24), isFalse);
    expect(health.sample(15, 180, 24), isFalse);
    expect(health.sample(20, 270, 24), isFalse);
    expect(health.sample(25, 360, 24), isTrue);
  });
}
