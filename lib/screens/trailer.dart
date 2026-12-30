import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart' hide Title;
import 'package:url_launcher/url_launcher.dart';
import '../data.dart';
import '../remote.dart';
import '../ui.dart';
import '../web/trailer_device.dart' if (dart.library.js_interop) '../web/trailer_browser.dart';

Future<void> _youTube(Title t) => launchUrl(Uri.https('www.youtube.com', '/watch', {'v': t.trailer}), mode: LaunchMode.externalApplication);

class TrailerButton extends StatelessWidget {
  const TrailerButton(this.t, {super.key, this.small = false});
  final Title t;
  final bool small;
  @override
  Widget build(BuildContext context) => Btn('Trailer', icon: 'trailer', look: small ? Look.grey : Look.glass, fs: small ? 14 : null, px: small ? 8 : null, onTap: () => isTv ? _youTube(t).ignore() : openTrailer(context, t));
}

/// The page dims and the title's picture grows out of [button] into a screen, where the trailer starts.
void openTrailer(BuildContext button, Title t) {
  final box = button.findRenderObject() as RenderBox, home = Navigator.of(button, rootNavigator: true).context.findRenderObject();
  final from = box.localToGlobal(Offset.zero, ancestor: home) & box.size;
  showGeneralDialog<void>(
    context: button,
    barrierDismissible: true,
    barrierLabel: tr('Close trailer'),
    barrierColor: shade(.92),
    transitionDuration: ms(button, 460),
    transitionBuilder: (_, _, _, child) => child,
    pageBuilder: (_, a, _) => _Theatre(t, from, a),
  );
}

class _Theatre extends StatefulWidget {
  const _Theatre(this.t, this.from, this.a);
  final Title t;
  final Rect from;
  final Animation<double> a;
  @override
  State<_Theatre> createState() => _TheatreState();
}

class _TheatreState extends State<_Theatre> {
  late final _grow = CurvedAnimation(parent: widget.a, curve: settle, reverseCurve: settle.flipped);
  bool _shown = false, _failed = false;
  Timer? _wait;

  @override
  void initState() {
    super.initState();
    // Nothing at all, as where YouTube can't be reached.
    _wait = Timer(const Duration(seconds: 15), () => _hear('failed'));
  }

  @override
  void dispose() {
    _wait?.cancel();
    _grow.dispose();
    super.dispose();
  }

  void _hear(String x) {
    if (!mounted || _failed || ModalRoute.of(context)?.isActive != true) return;
    switch (x) {
      case 'ready':
        // Some browsers wait for a press on YouTube's own button.
        _wait?.cancel();
        _wait = Timer(const Duration(seconds: 2), () => _hear('playing'));
      case 'playing' when !_shown:
        _wait?.cancel();
        setState(() => _shown = true);
      case 'ended':
        Navigator.pop(context);
      case 'failed':
        _wait?.cancel();
        setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final f = Fit(context), s = f.size, low = s.height < 500, t = widget.t;
    // A phone on its side has no room above, so the button goes beside.
    final head = low ? 0.0 : 72.0;
    final w = [f.phone && !low ? s.width : low ? s.width - 136 : s.width * .8, (s.height - (low ? 24 : head * 2 + 48)) * 16 / 9, 1360.0].reduce(math.min);
    final to = Rect.fromCenter(center: Offset(s.width / 2, s.height / 2 + head / 4), width: w, height: w * 9 / 16);
    final edge = f.phone && !low ? f.x : to.left;
    return Trap(
      child: AnimatedBuilder(
        animation: widget.a,
        builder: (_, _) {
          final v = _grow.value, open = widget.a.isCompleted, r = f.phone && !low ? 24 * (1 - v) : 24 - 8 * v;
          return Stack(
            children: [
              Positioned.fromRect(
                rect: Rect.lerp(widget.from, to, v)!,
                child: Opacity(
                  opacity: (v * 4).clamp(0, 1),
                  child: DecoratedBox(
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(r), boxShadow: [BoxShadow(color: shade(.6 * v), blurRadius: 60, offset: const Offset(0, 24))]),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(r),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (open && !_failed) TrailerView('v=${t.trailer}&hl=${zh ? 'zh' : 'en'}', _hear),
                          // Gone once it plays, as nothing may lie over YouTube's player.
                          if (!open || !_shown || _failed) IgnorePointer(child: Art(t.k, big: true)),
                          if (open && !_shown && !_failed) const IgnorePointer(child: _Waiting()),
                          if (_failed)
                            ColoredBox(
                              color: shade(.72),
                              child: Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Padding(padding: EdgeInsets.symmetric(horizontal: 20), child: T('This trailer can’t play here', z: 18, w: 600, a: TextAlign.center)),
                                    const SizedBox(height: 16),
                                    Btn('Open YouTube', look: Look.white, onTap: () => _youTube(t).ignore()),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: low ? null : edge,
                right: low ? 12 + f.pads.right : s.width - (f.phone ? s.width - f.x : to.right),
                top: low ? 12 : to.top - head,
                child: Opacity(
                  opacity: ((v - .6) / .4).clamp(0, 1),
                  child: Row(
                    children: [
                      if (!low)
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              T(t.name, raw: true, z: f.phone ? 18 : 22, w: 700, ls: -.015, h: 1.2, lines: 1),
                              const SizedBox(height: 2),
                              T(facts([tr('Trailer'), t.when]), raw: true, z: 14, c: mute),
                            ],
                          ),
                        ),
                      const SizedBox(width: 16),
                      Round('x', 'Close trailer', () => Navigator.maybePop(context), look: Look.grey, s: 44),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Only for a slow start, so a quick one doesn't flash.
class _Waiting extends StatelessWidget {
  const _Waiting();
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 1200),
    curve: const Interval(.6, 1),
    builder: (_, v, child) => Opacity(opacity: v, child: child),
    child: ColoredBox(color: shade(.35), child: const Center(child: SizedBox(width: 34, height: 34, child: CircularProgressIndicator(strokeWidth: 3, color: white)))),
  );
}
