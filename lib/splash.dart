import 'dart:async';
import 'package:flutter/material.dart';
import 'api.dart';
import 'state.dart';
import 'ui.dart';

/// The logo while the app starts. Stays up until Home has its titles, so the
/// first thing anyone sees is a finished page.
class Splash extends StatefulWidget {
  const Splash(this.start, {super.key, required this.child});

  /// What must finish before [child] can be shown at all.
  final Future<void> start;
  final Widget child;
  @override
  State<Splash> createState() => _SplashState();
}

class _SplashState extends State<Splash> with TickerProviderStateMixin {
  late final intro = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
  late final exit = AnimationController(vsync: this, duration: const Duration(milliseconds: 450))..addStatusListener((s) => s == AnimationStatus.completed ? setState(() => gone = true) : null);
  final shown = Completer<void>();
  bool started = false, gone = false, slow = false, asked = false;
  Timer? wait;

  @override
  void initState() {
    super.initState();
    wait = Timer(const Duration(milliseconds: 2500), () => setState(() => slow = true));
    open();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (asked) return;
    asked = true;
    // The logo moves only once it can be drawn.
    precacheImage(const AssetImage('assets/logo.png'), context).whenComplete(() async {
      if (!mounted) return;
      if (still(context)) {
        intro.value = 1;
        await Future<void>.delayed(const Duration(milliseconds: 600));
      } else {
        await intro.forward().orCancel.catchError((_) {});
      }
      shown.complete();
    });
  }

  Future<void> open() async {
    try {
      await widget.start;
    } catch (e, s) {
      FlutterError.reportError(FlutterErrorDetails(exception: e, stack: s));
    }
    if (!mounted) return;
    setState(() => started = true);
    if (app.signedIn) {
      // Home explains a lost connection itself, so never hold it back for long.
      try {
        await api.get(const {'page': 'home'}).timeout(const Duration(seconds: 6));
      } catch (_) {}
    }
    await shown.future;
    if (mounted) exit.forward();
  }

  @override
  void dispose() {
    wait?.cancel();
    intro.dispose();
    exit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      started ? widget.child : const SizedBox(),
      if (!gone)
        // Lets clicks through from the moment it starts to leave.
        AnimatedBuilder(
          animation: Listenable.merge([intro, exit]),
          builder: (context, _) {
            final h = Fit(context).pick(58.0, 84.0, 74.0), quiet = still(context);
            // The mark arrives first, then slides aside as the name comes out from behind it.
            final mark = Curves.easeOut.transform((intro.value / .35).clamp(0, 1)), name = settle.transform(((intro.value - .3) / .6).clamp(0, 1)), out = Curves.easeOut.transform(exit.value);
            return IgnorePointer(
              ignoring: exit.value > 0,
              child: Opacity(
                opacity: 1 - out,
                child: ColoredBox(
                  color: bg,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Opacity(
                        opacity: mark,
                        child: Transform.scale(
                          scale: quiet ? 1 : 1.12 - .12 * mark + .1 * out,
                          child: ClipRect(child: Align(alignment: Alignment.centerLeft, widthFactor: .29 + .71 * name, heightFactor: 1, child: logo(h))),
                        ),
                      ),
                      Align(
                        alignment: const Alignment(0, .5),
                        child: AnimatedOpacity(
                          opacity: slow ? 1 : 0,
                          duration: const Duration(milliseconds: 300),
                          child: slow ? SizedBox.square(dimension: 28, child: CircularProgressIndicator(strokeWidth: 3, color: wash(.7), semanticsLabel: tr('Loading'))) : null,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
    ],
  );
}
