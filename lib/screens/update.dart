import 'dart:async';
import 'package:flutter/material.dart' hide Step;
import '../remote.dart';
import '../state.dart';
import '../ui.dart';
import '../update.dart';
import 'auth.dart' show PosterWall;

bool _open = false;
Timer? _wait;

/// Opens the window once nothing else is going on: never over a video, a party or typing.
void showUpdate() {
  if (_open) return;
  _wait?.cancel();
  final n = nav.currentState;
  if (n == null || !app.signedIn || app.party != null || n.canPop() || typing()) {
    _wait = Timer(const Duration(seconds: 2), showUpdate);
    return;
  }
  final c = n.context, full = _full(c), phone = Fit(c).phone;
  _open = true;
  showGeneralDialog<void>(
    context: c,
    barrierDismissible: !full,
    barrierLabel: tr('Not now'),
    barrierColor: shade(.65),
    transitionDuration: ms(c, 420),
    pageBuilder: (_, _, _) => UpdateWindow(full: full),
    transitionBuilder: (_, a, _, child) {
      final e = CurvedAnimation(parent: a, curve: settle, reverseCurve: Curves.easeIn);
      if (full && phone) return SlideTransition(position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(e), child: child);
      return FadeTransition(opacity: e, child: ScaleTransition(scale: Tween(begin: full ? 1.03 : .94, end: 1.0).animate(e), child: child));
    },
  ).whenComplete(() {
    _open = false;
    updater.later().ignore();
  });
}

/// Phones and TVs get the whole screen, computers and tablets a window.
bool _full(BuildContext c) => isTv || !isDesktopOs && MediaQuery.sizeOf(c).shortestSide < 600;

class UpdateWindow extends StatefulWidget {
  const UpdateWindow({super.key, required this.full});
  final bool full;
  @override
  State<UpdateWindow> createState() => _UpdateWindowState();
}

class _UpdateWindowState extends State<UpdateWindow> with SingleTickerProviderStateMixin {
  late final drift = AnimationController(vsync: this, duration: const Duration(seconds: 70), value: .5);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    route = ModalRoute.of(context);
    still(context) ? drift.stop() : drift.repeat(reverse: true);
  }

  @override
  void dispose() {
    drift.dispose();
    FocusManager.instance.removeListener(keep);
    quietSpot.dispose();
    super.dispose();
  }

  /// Where the remote goes once a download starts, so pressing OK twice doesn't cancel it.
  final quietSpot = Reach();

  ModalRoute<Object?>? route;

  @override
  void initState() {
    super.initState();
    if (isTv) FocusManager.instance.addListener(keep);
  }

  /// Coming back to the app gives the remote to whatever had it before, which can be the page behind.
  void keep() {
    final scope = quietSpot.enclosingScope;
    if (FocusManager.instance.primaryFocus is Reach && scope != null && !scope.hasFocus && route?.isCurrent == true) scope.requestFocus();
  }

  void download() {
    updater.download();
    if (isTv) quietSpot.requestFocus();
  }

  static String mb(int n) => '${(n / 1e6).round()}';

  @override
  Widget build(BuildContext context) {
    final f = Fit(context), full = widget.full, mid = !full || f.phone;
    final ground = full ? bg : const Color(0xff0b0c10);
    Color fog(double a) => ground.withValues(alpha: a);
    return ListenableBuilder(
      listenable: updater,
      builder: (context, _) {
        final u = updater, s = u.step, r = u.to!, v = r.version.replaceFirst(RegExp(r'\.0$'), '');
        final (head, text) = switch (s) {
          Step.getting => (tx('Getting HYFLIX $v', '正在下载 HYFLIX $v'), 'Keep browsing. It downloads in the background.'),
          Step.paused => ('Download paused', u.trouble),
          Step.ready || Step.closing => (
            'Ready when you are',
            u.trouble.isNotEmpty
                ? u.trouble
                : switch (Theme.of(context).platform) {
                    TargetPlatform.windows => 'HYFLIX closes, updates and opens again.',
                    TargetPlatform.macOS => 'HYFLIX closes. Then drag the new one into Applications.',
                    _ => 'Android asks you to confirm. You stay signed in.',
                  },
          ),
          _ => (tx('HYFLIX $v is here', 'HYFLIX $v 来了'), zh && r.cn.isNotEmpty ? r.cn : !zh && r.en.isNotEmpty ? r.en : 'The newest version, with fixes and improvements.'),
        };
        final h = isTv ? 62.0 : 54.0, a = mid ? TextAlign.center : TextAlign.start;
        final z = !full ? 40.0 : f.phone ? 37.0 : f.size.height < 500 ? 44.0 : 64.0;

        Widget label(String t, {Color c = ink}) => T(t, z: isTv ? 20 : 17, w: 600, c: c, lines: 1);
        Widget white_(String key, Widget child, VoidCallback? go) => Tap(
          key: ValueKey(key),
          main: true,
          label: key,
          onTap: go,
          r: h / 2,
          child: Container(height: h, padding: const EdgeInsets.symmetric(horizontal: 34), alignment: mid ? Alignment.center : null, decoration: BoxDecoration(color: white, borderRadius: BorderRadius.circular(h / 2)), child: Center(widthFactor: mid ? null : 1, child: child)),
        );

        final main = switch (s) {
          Step.getting => Semantics(
            label: tx('${mb(u.got)} of ${mb(r.size)} MB', '${mb(u.got)} / ${mb(r.size)} MB'),
            child: SizedBox(
              height: h,
              width: mid ? null : 340,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(h / 2),
                child: ColoredBox(
                  color: wash(.22),
                  child: Stack(
                    children: [
                      Positioned.fill(child: FractionallySizedBox(alignment: Alignment.centerLeft, widthFactor: (u.got / r.size).clamp(0, 1), child: const ColoredBox(color: Color(0xffe5303a)))),
                      Center(child: ExcludeSemantics(child: label(tx('${mb(u.got)} of ${mb(r.size)} MB', '${mb(u.got)} / ${mb(r.size)} MB'), c: white))),
                      Positioned(right: 5, top: 0, bottom: 0, child: Center(child: Tap(label: 'Cancel download', r: 22, onTap: u.cancel, child: const SizedBox.square(dimension: 44, child: Center(child: Ic('x', size: 20)))))),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Step.paused => white_('Carry on', label('Carry on'), download),
          Step.ready || Step.closing => () {
            final t = switch (Theme.of(context).platform) { TargetPlatform.windows => 'Restart now', TargetPlatform.macOS => 'Open', _ => 'Install' };
            return white_(t, label(t), s == Step.closing ? null : u.install);
          }(),
          _ => white_('Download', Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: [label('Download'), T('${mb(r.size)} MB', raw: true, z: isTv ? 18 : 15, c: ink.withValues(alpha: .6))]), download),
        };

        final no = switch (s) { Step.getting => 'Hide', Step.ready || Step.closing => 'Remind me later', _ => 'Not now' };
        final quiet = Tap(
          key: const ValueKey('no'),
          main: s == Step.getting,
          focus: isTv ? quietSpot : null,
          label: no,
          r: h / 2,
          onTap: () => Navigator.of(context).pop(),
          child: Container(
            height: mid ? 46 : h,
            padding: const EdgeInsets.symmetric(horizontal: 28),
            decoration: mid ? null : BoxDecoration(color: wash(.16), borderRadius: BorderRadius.circular(h / 2)),
            child: Center(widthFactor: mid ? null : 1, child: T(no, z: isTv ? 19 : 16, w: 600, c: mid ? wash(.77) : white, lines: 1)),
          ),
        );

        final words = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: mid ? CrossAxisAlignment.stretch : CrossAxisAlignment.start,
          children: [
            Align(alignment: mid ? Alignment.center : Alignment.centerLeft, child: logo(full ? 30 : 26)),
            SizedBox(height: full ? 18 : 14),
            Semantics(header: true, child: T(head, z: z, w: 800, ls: -.032, h: 1.06, a: a)),
            const SizedBox(height: 12),
            // Room for two lines, so nothing moves from step to step.
            ConstrainedBox(
              constraints: BoxConstraints(minHeight: isTv ? 66 : 50),
              child: Align(
                alignment: mid ? Alignment.center : Alignment.topLeft,
                heightFactor: 1,
                child: Semantics(liveRegion: true, child: ConstrainedBox(constraints: BoxConstraints(maxWidth: mid ? 400 : 560), child: T(text, z: isTv ? 23 : full && !f.phone ? 20 : 16.5, c: wash(.8), h: 1.4, a: a))),
              ),
            ),
            const SizedBox(height: 22),
            if (mid) ...[main, const SizedBox(height: 4), quiet] else Row(mainAxisSize: MainAxisSize.min, spacing: isTv ? 20 : 12, children: [main, quiet]),
          ],
        );

        final lit = switch (s) { Step.getting => .45 + .55 * u.got / r.size, Step.paused => .3, _ => 1.0 };
        final page = ColoredBox(
          color: ground,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ExcludeSemantics(child: AnimatedOpacity(opacity: lit, duration: ms(context, 400), child: RepaintBoundary(child: PosterWall(tile: !full ? 112 : f.phone ? 118 : 176, drift: drift)))),
              if (!mid) Scrim([(.2, ground), (.48, fog(.92)), (.85, fog(.12))], across: true),
              Scrim(mid ? [(full ? .36 : .43, ground), (.55, fog(.78)), (.86, fog(0))] : [(.04, ground), (.5, fog(0))]),
              Positioned(
                left: !full ? 44 : f.phone ? 26 : 56,
                right: !full ? 44 : f.phone ? 26 : null,
                top: mid ? null : 0,
                bottom: !full ? 20 : f.phone ? 20 + f.pads.bottom : 0,
                child: mid ? words : Center(child: words),
              ),
            ],
          ),
        );

        return Semantics(
          scopesRoute: true,
          namesRoute: true,
          explicitChildNodes: true,
          label: tr(head),
          child: Material(
            type: MaterialType.transparency,
            child: Trap(
              child: full
                  ? page
                  : Center(
                      child: Container(
                        width: 500,
                        height: 560,
                        margin: const EdgeInsets.all(16),
                        clipBehavior: Clip.antiAlias,
                        foregroundDecoration: BoxDecoration(borderRadius: BorderRadius.circular(32), border: Border.all(color: wash(.14))),
                        decoration: BoxDecoration(borderRadius: BorderRadius.circular(32), boxShadow: const [BoxShadow(color: Color(0xcc000000), blurRadius: 90, offset: Offset(0, 36))]),
                        child: page,
                      ),
                    ),
            ),
          ),
        );
      },
    );
  }
}
