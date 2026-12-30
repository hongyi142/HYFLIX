import 'package:flutter/material.dart' hide Title;
import 'api.dart';
import 'data.dart';
import 'penguin.dart';
import 'ui.dart';

/// Shows [done] once the server has answered [q], and says so when it can't.
class Load extends StatefulWidget {
  const Load(this.q, this.done, {super.key, this.wait = const Waiting(), this.keep = false, this.fail});
  final Query q;
  final Widget Function(BuildContext, Json) done;
  final Widget wait;

  /// Dresses the message for pages that have no way out of their own.
  final Widget Function(Widget)? fail;

  /// Leaves the last answer up while the next one is on its way.
  final bool keep;
  @override
  State<Load> createState() => _LoadState();
}

class _LoadState extends State<Load> {
  Json? last;
  bool failed = false;
  int turn = 0;

  @override
  void initState() {
    super.initState();
    if (api.old(widget.q)) go();
  }

  @override
  void didUpdateWidget(Load was) {
    super.didUpdateWidget(was);
    if (was.q.toString() != widget.q.toString()) {
      turn++;
      failed = false;
      if (!widget.keep) last = null;
    }
    // Also covers a new language and answers that have gone stale.
    if ((!failed || api.peek(widget.q) != null) && api.old(widget.q)) go();
  }

  void go() {
    final mine = ++turn;
    failed = false;
    // Answers reach the whole app, so never during a build.
    Future.microtask(() => api.get(widget.q)).then((_) => mine == turn && mounted ? setState(() {}) : null, onError: (_) => mine == turn && mounted ? setState(() => failed = true) : null);
  }

  @override
  Widget build(BuildContext context) {
    final d = api.peek(widget.q);
    if (d != null) return widget.done(context, last = d);
    if (failed) {
      final o = Offline(() => setState(go));
      return widget.fail?.call(o) ?? o;
    }
    return widget.keep && last != null ? widget.done(context, last!) : widget.wait;
  }
}

class Offline extends StatelessWidget {
  const Offline(this.retry, {super.key});
  final VoidCallback retry;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(24, 110, 24, 60),
      child: Semantics(
        liveRegion: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Looks out of a round window, so it never ends in mid-air.
            Container(
              width: 190,
              height: 190,
              clipBehavior: Clip.antiAlias,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xff520812), Color(0xff1a060b)]),
              ),
              alignment: Alignment.bottomCenter,
              child: const SizedBox(height: 168, child: Penguin()),
            ),
            const SizedBox(height: 22),
            T('Can’t load titles', z: Fit(context).phone ? 22 : 28, w: 700, ls: -.015, a: TextAlign.center),
            const SizedBox(height: 12),
            const T('Check your internet connection, then try again.', z: 17, c: mute, a: TextAlign.center),
            const SizedBox(height: 24),
            Btn('Try again', icon: 'redo', look: Look.white, onTap: retry),
          ],
        ),
      ),
    ),
  );
}

/// Grey shapes where the page will be. Fades in, so quick answers never flash it.
class Waiting extends StatelessWidget {
  const Waiting({super.key, this.hero = true});

  /// Off inside pages that already have their own picture and margins.
  final bool hero;

  @override
  Widget build(BuildContext context) {
    final f = Fit(context);
    Widget box(double w, double h) => Container(width: w, height: h, decoration: BoxDecoration(color: wash(.06), borderRadius: BorderRadius.circular(14)));
    return Semantics(
      label: tr('Loading'),
      child: TweenAnimationBuilder(
        tween: Tween(begin: 0.0, end: 1.0),
        duration: const Duration(milliseconds: 900),
        curve: const Interval(.3, 1),
        builder: (_, v, child) => Opacity(opacity: v, child: child),
        child: Padding(
          padding: EdgeInsets.fromLTRB(hero ? f.x : 0, 20, 0, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (hero) Padding(padding: EdgeInsets.only(right: f.x, bottom: 36), child: box(double.infinity, f.phone ? 400 : 440)),
              for (var i = 0; i < 2; i++) ...[
                box(180, 22),
                const SizedBox(height: 16),
                SingleChildScrollView(scrollDirection: Axis.horizontal, physics: const NeverScrollableScrollPhysics(), child: Row(spacing: 16, children: [for (var n = 0; n < 9; n++) box(f.pick(128, 184, 164), f.pick(190, 272, 242))])),
                const SizedBox(height: 36),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Every title that matches a filter. The next page loads as the end comes near,
/// so this belongs last on a page that scrolls.
class Results extends StatefulWidget {
  const Results(this.q, {super.key, required this.grid, this.head, this.none, this.pad = EdgeInsets.zero});
  final Query q;
  final Widget Function(List<Title>) grid;
  final Widget Function(int total)? head;
  final Widget? none;

  /// Margins while waiting, where the page has none.
  final EdgeInsets pad;
  @override
  State<Results> createState() => _ResultsState();
}

class _ResultsState extends State<Results> {
  int pages = 1;
  bool busy = false, failed = false, left = false;
  ScrollPosition? at;

  /// shortcut: every poster stays in memory, so after 500 titles a button asks first. Lift it when grids only build what shows.
  static const most = 25;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    at?.removeListener(near);
    at = Scrollable.maybeOf(context)?.position?..addListener(near);
  }

  @override
  void dispose() {
    at?.removeListener(near);
    super.dispose();
  }

  /// Fetches ahead by one screen, so scrolling rarely has to wait.
  void near() {
    if (!left || busy || failed || pages >= most) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final p = at;
      if (!mounted || !left || busy || failed || pages >= most || p == null || !p.hasContentDimensions) return;
      if (p.extentAfter < p.viewportDimension) more();
    });
  }

  Query page(int n) => {'page': 'list', ...widget.q, 'n': '$n'};

  @override
  void didUpdateWidget(Results was) {
    super.didUpdateWidget(was);
    if (was.q.toString() != widget.q.toString()) {
      pages = 1;
      busy = failed = false;
    }
  }

  Future<void> more() async {
    final q = widget.q;
    setState(() {
      busy = true;
      failed = false;
    });
    var ok = true;
    await api.get(page(pages + 1)).then<void>((_) {}, onError: (_) {
      ok = false;
    });
    if (!mounted || q.toString() != widget.q.toString()) return;
    setState(() {
      busy = false;
      ok ? pages++ : failed = true;
    });
  }

  @override
  Widget build(BuildContext context) => Load(page(1), keep: true, wait: Padding(padding: widget.pad, child: const Waiting(hero: false)), (context, d) {
    final seen = <String>{}, all = [d, for (var i = 2; i <= pages; i++) ?api.peek(page(i))];
    final l = [for (final p in all) ...titlesIn(p['items'])].where((t) => seen.add(t.k)).toList();
    left = all.last['more'] == true && l.isNotEmpty;
    // A tall window may have room for another page already.
    near();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.head != null) widget.head!(l.isEmpty ? 0 : d['total']),
        if (l.isEmpty) widget.none ?? const SizedBox() else widget.grid(l),
        if (left)
          Padding(
            padding: const EdgeInsets.only(top: 32),
            child: SizedBox(
              height: 48,
              child: Center(
                child: failed || pages >= most && !busy
                    ? Btn(failed ? 'Couldn’t load more. Try again' : 'Show more', onTap: more)
                    : busy
                    ? SizedBox.square(dimension: 30, child: CircularProgressIndicator(strokeWidth: 3, color: white, semanticsLabel: tr('Loading')))
                    : null,
              ),
            ),
          ),
      ],
    );
  });
}

/// 33114 as "33,114".
String many(int n) => '$n'.replaceAllMapped(RegExp(r'(?<=\d)(?=(\d{3})+$)'), (_) => ',');
