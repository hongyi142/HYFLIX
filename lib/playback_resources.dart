import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'web/device.dart' if (dart.library.js_interop) 'web/browser.dart';

enum PlaybackBudget {
  low(16, 4, 24, 20),
  standard(32, 8, 48, 50),
  high(96, 24, 96, 100);

  const PlaybackBudget(this.forward, this.backward, this.torrent, this.images);
  final int forward, backward, torrent, images;

  static PlaybackBudget select(int? mib, {required bool desktop, required bool tv}) {
    if (mib == null || mib <= 0) return tv ? low : standard;
    // Physical memory reported by Android excludes hardware reservations.
    if (mib < (desktop ? 6144 : 3500)) return low;
    if (desktop && mib >= 14336) return high;
    return standard;
  }
}

PlaybackBudget budget = PlaybackBudget.standard;

Future<void> configurePlayback({required bool desktop, required bool tv}) async {
  int? memory;
  try {
    memory = browserMemoryMiB();
    if (memory == null && !kIsWeb) {
      memory = await const MethodChannel('hyflix/device').invokeMethod<int>('memoryMiB');
    }
  } on PlatformException {
    // A device may restrict access to system information.
  } on MissingPluginException {
    // Use the platform fallback.
  }
  budget = PlaybackBudget.select(memory, desktop: desktop, tv: tv);
  PaintingBinding.instance.imageCache.maximumSizeBytes = budget.images << 20;
}

/// Require sustained trouble with buffered media. Pauses, seeks and network
/// starvation break the sequence. A single slow render never triggers recovery.
class PlaybackHealth {
  double? _previous;
  int _stalls = 0, _heavyDrops = 0;
  int? _drops;

  void reset() {
    _previous = null;
    _drops = null;
    _stalls = _heavyDrops = 0;
  }

  bool sample(double position, int? dropped, double fps, {int? frames}) {
    final previous = _previous;
    final lastDrops = _drops;
    _previous = position;
    _drops = dropped;
    final delta = position - (previous ?? position);
    _stalls = previous != null && delta.abs() < .1 ? _stalls + 1 : 0;
    final expected = frames ?? fps * delta;
    final severe = delta > 0 && delta < 12 && expected >= 10 &&
        dropped != null && lastDrops != null && dropped - lastDrops > expected * .5;
    _heavyDrops = severe ? _heavyDrops + 1 : 0;
    return _stalls >= 3 || _heavyDrops >= 3;
  }
}
