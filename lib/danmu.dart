import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'api.dart';
import 'data.dart';
import 'engine.dart';
import 'ui.dart';

/// A comment that flies over the video.
class Flyer {
  const Flyer(this.at, this.colour, this.text);
  final double at;
  final int colour;
  final String text;
}

/// What people wrote about this episode, or an empty list.
Future<List<Flyer>> findDanmu(String k, int ep) async {
  final e = ep == 0 ? null : episodesOf(k).elementAtOrNull(ep - 1);
  if (ep > 0 && e == null) return const [];
  final d = await api.askDanmu({'k': k, if (e != null) ...{'season': '${e.season}', 'episode': '${e.inSeason}'}});
  return [for (final x in d['lines'] as List? ?? const []) Flyer((x[0] as num).toDouble(), x[1] as int, '${x[2]}')];
}

const danmuSizes = {'Small': .7, 'Medium': 1.0, 'Large': 1.3};
const danmuOpacities = {'25%': .25, '50%': .5, '75%': .75, '100%': 1.0};

/// Seconds a comment takes to cross the picture.
const crossing = 9.0;

/// About how wide [text] is. Measuring thousands of them would take too long.
double wide(String text, double z) => text.runes.fold(0.0, (n, c) => n + (c > 0x2e80 ? z : z * .56));

/// Gives each comment a row where it neither touches nor catches up with the one before. Those without room are left out.
List<(Flyer, int)> rows(List<Flyer> all, double width, double z, int count) {
  final last = List<(double, double)?>.filled(count, null), out = <(Flyer, int)>[];
  for (final x in all) {
    final w = wide(x.text, z);
    for (var i = 0; i < count; i++) {
      if (last[i] case (final at, final lw)) {
        final entered = at + crossing * (lw + z) / (width + lw), reaches = x.at + crossing * width / (width + w);
        if (x.at < entered || reaches < at + crossing) continue;
      }
      last[i] = (x.at, w);
      out.add((x, i));
      break;
    }
  }
  return out;
}

/// The comments of [lines], moving along with [engine].
class Danmu extends StatefulWidget {
  const Danmu(this.engine, this.lines, {super.key, required this.z, required this.opacity});
  final Engine engine;
  final List<Flyer> lines;
  final double z, opacity;
  @override
  State<Danmu> createState() => _DanmuState();
}

class _DanmuState extends State<Danmu> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  final _t = ValueNotifier(0.0);
  Duration _before = Duration.zero;
  _Paint? _paint;
  (List<Flyer>, double, double, double, int)? _for;

  @override
  void initState() {
    super.initState();
    PaintingBinding.instance.systemFonts.addListener(_letters);
    widget.engine.addListener(_follow);
    _follow();
  }

  @override
  void didUpdateWidget(Danmu old) {
    super.didUpdateWidget(old);
    if (old.engine == widget.engine) return;
    old.engine.removeListener(_follow);
    widget.engine.addListener(_follow);
    _follow();
  }

  /// A browser fetches Chinese letters when they are first needed, and draws boxes until then.
  void _letters() => setState(() => _for = null);

  void _follow() {
    final e = widget.engine, go = e.playing && !e.buffering && !e.ended;
    if ((e.t - _t.value).abs() > 1) _t.value = e.t;
    if (go == _ticker.isActive) return;
    _before = Duration.zero;
    go ? _ticker.start() : _ticker.stop();
  }

  /// The engine tells its place a few times a second, so the time between is filled in and gently corrected.
  void _tick(Duration now) {
    final step = (now - _before).inMicroseconds / 1e6, off = widget.engine.t - _t.value;
    _before = now;
    _t.value = off.abs() > 1 ? widget.engine.t : _t.value + step + off * step.clamp(0, 1);
  }

  @override
  void dispose() {
    PaintingBinding.instance.systemFonts.removeListener(_letters);
    widget.engine.removeListener(_follow);
    _ticker.dispose();
    _paint?.drop();
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: RepaintBoundary(
        child: LayoutBuilder(
          builder: (context, b) {
            final row = widget.z * 1.5, count = (b.maxHeight * .4 / row).floor().clamp(1, 12);
            // The player redraws every second, and none of this changes then.
            final now = (widget.lines, b.maxWidth, widget.z, widget.opacity, count);
            if (_for != now) {
              _paint?.drop();
              _paint = _Paint(_t, rows(widget.lines, b.maxWidth, widget.z, count), widget.z, row, widget.opacity);
              _for = now;
            }
            return CustomPaint(size: b.biggest, painter: _paint);
          },
        ),
      ),
    ),
  );
}

class _Paint extends CustomPainter {
  _Paint(this.t, this.all, this.z, this.row, this.opacity) : super(repaint: t);
  final ValueNotifier<double> t;
  final List<(Flyer, int)> all;
  final double z, row, opacity;
  final _drawn = <int, TextPainter>{};

  void drop() {
    for (final p in _drawn.values) {
      p.dispose();
    }
    _drawn.clear();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final now = t.value;
    var lo = 0, hi = all.length;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      all[mid].$1.at < now - crossing ? lo = mid + 1 : hi = mid;
    }
    _drawn.removeWhere((i, p) {
      final gone = i < lo || all[i].$1.at > now;
      if (gone) p.dispose();
      return gone;
    });
    for (var i = lo; i < all.length && all[i].$1.at <= now; i++) {
      final (x, lane) = all[i];
      final p = _drawn[i] ??= TextPainter(
        text: TextSpan(text: x.text, style: ts(z, w: 600, c: Color(0xff000000 | x.colour).withValues(alpha: opacity), sh: [Shadow(blurRadius: 2, offset: const Offset(0, 1), color: Color.fromRGBO(0, 0, 0, opacity * .9))])),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      final w = wide(x.text, z);
      p.paint(canvas, Offset(size.width - (size.width + w) * (now - x.at) / crossing, row * (lane + .4)));
    }
  }

  @override
  bool shouldRepaint(_Paint old) => old != this;
}
