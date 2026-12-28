import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'screens/browse.dart';
import 'screens/home.dart';
import 'screens/library.dart';
import 'screens/party.dart';
import 'screens/search.dart';
import 'screens/settings.dart';
import 'remote.dart';
import 'state.dart';
import 'ui.dart';

/// Opens a main section from anywhere, closing whatever is on top.
void goTo(BuildContext context, Section s) {
  Navigator.of(context).popUntil((r) => r.isFirst);
  app.go(s);
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  /// Sections are built on first visit, then keep their place.
  final seen = <Section>{};

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app,
    builder: (context, _) {
      final f = Fit(context), s = app.section;
      if (seen.isEmpty) seen.add(s);
      // The button lights up first. Building a new page can take a moment on a phone.
      if (!seen.contains(s)) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? setState(() => seen.add(s)) : null);
      return CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): () => app.stepBack[app.section]?.call()},
        child: PopScope(
        // Android's back button returns to Home before leaving the app.
        canPop: s == Section.home,
        onPopInvokedWithResult: (did, _) {
          if (!did && !(app.stepBack[app.section]?.call() ?? false)) app.go(Section.home);
        },
        child: Screen(
          esc: false,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Stack(
                fit: StackFit.expand,
                children: [
                  for (final x in Section.values)
                    _Page(on: x == s, side: (x.index - s.index).sign, child: !seen.contains(x)
                        ? const SizedBox()
                        : TickerMode(
                            // A new language starts each section over. Settings is where it changes, so that one stays.
                            key: x == Section.settings ? null : ValueKey(zh),
                            enabled: x == s,
                            child: switch (x) {
                              Section.home => const Home(),
                              Section.movies => const Browse('Movies', key: ValueKey('Movies')),
                              Section.shows => const Browse('Shows', key: ValueKey('Shows')),
                              Section.anime => const Browse('Anime', key: ValueKey('Anime')),
                              Section.library => const Library(),
                              Section.search => const Search(),
                              Section.party => const PartyHub(),
                              Section.settings => const Settings(),
                            },
                          )),
                ],
              ),
              if (f.desk) const TopNav() else if (s != Section.settings && !app.hideTabs) const TabNav(),
              if (app.party != null) PartyPill(bottom: f.desk ? 28 : 96 + f.pads.bottom),
            ],
          ),
        ),
      ));
    },
  );
}

/// A section that slides a little and fades as it comes and goes: from the right
/// when it sits further right in the menu, from the left otherwise. A change
/// halfway carries on from where the page is.
class _Page extends StatefulWidget {
  const _Page({required this.on, required this.side, required this.child});
  final bool on;

  /// Where it waits when it isn't showing: -1 left, 1 right.
  final int side;
  final Widget child;
  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> with SingleTickerProviderStateMixin {
  late final move = AnimationController(vsync: this, value: 1);
  late double o0 = goal, x0 = 0, x1 = 0;

  /// Its own, so sections don't share one.
  final glide = Glide();

  double get goal => widget.on ? 1 : 0;
  double get o => o0 + (goal - o0) * Curves.easeOut.transform(move.value);
  double get x => x0 + (x1 - x0) * settle.transform(move.value);

  @override
  void didUpdateWidget(_Page was) {
    super.didUpdateWidget(was);
    if (was.on == widget.on) return;
    final far = still(context) ? 0.0 : Fit(context).pick(36.0, 64.0);
    final t = move.value;
    final o1 = was.on ? 1.0 : 0.0, now = o0 + (o1 - o0) * Curves.easeOut.transform(t), at = x;
    o0 = now;
    // Out of sight it can start from whichever side it is needed.
    x0 = now == 0 ? was.side * far : at;
    x1 = widget.on ? 0 : widget.side * far;
    // The old page clears out quickly, so the two never read as a muddle.
    move
      ..duration = Duration(milliseconds: widget.on ? 380 : 160)
      ..forward(from: 0);
  }

  @override
  void dispose() {
    move.dispose();
    glide.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: !widget.on,
    child: ExcludeFocus(excluding: !widget.on, child: AnimatedBuilder(
      animation: move,
      builder: (_, child) => Offstage(
        offstage: !widget.on && o == 0,
        child: Opacity(opacity: o, child: Transform.translate(offset: Offset(x, 0), child: child)),
      ),
      child: RepaintBoundary(child: PrimaryScrollController(controller: glide, child: widget.child)),
    )),
  );
}

const _menu = [('Home', Section.home), ('Movies', Section.movies), ('Shows', Section.shows), ('Anime', Section.anime), ('Library', Section.library)];

/// A row whose highlight slides to the chosen item, in step with the pages.
class _Glide extends StatefulWidget {
  const _Glide({required this.on, required this.r, required this.color, required this.children, this.fill = false});

  /// The chosen item, or -1 when the page isn't in this row.
  final int on;
  final double r;
  final Color color;
  final List<Widget> children;

  /// Shares the width evenly.
  final bool fill;
  @override
  State<_Glide> createState() => _GlideState();
}

class _GlideState extends State<_Glide> {
  late final keys = [for (final _ in widget.children) GlobalKey()];
  Rect? at;
  int was = -1;
  bool slide = false;

  /// Items are as wide as their words, so the place is read after layout.
  void measure() {
    if (!mounted) return;
    final on = widget.on;
    if (on < 0) {
      was = on;
      return;
    }
    final box = keys[on].currentContext!.findRenderObject()! as RenderBox;
    final to = box.localToGlobal(Offset.zero, ancestor: context.findRenderObject()) & box.size;
    if (to != at) {
      setState(() {
        // Only a new choice slides. Coming back from elsewhere or a resized window just puts it there.
        slide = was >= 0 && was != on;
        at = to;
      });
    }
    was = on;
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) => measure());
    return Stack(
      children: [
        if (at case final a?)
          AnimatedPositioned(
            left: a.left,
            top: a.top,
            width: a.width,
            height: a.height,
            duration: slide ? ms(context, 380) : Duration.zero,
            curve: settle,
            child: AnimatedOpacity(
              opacity: widget.on < 0 ? 0 : 1,
              duration: ms(context, 180),
              child: DecoratedBox(decoration: BoxDecoration(color: widget.color, borderRadius: BorderRadius.circular(widget.r))),
            ),
          ),
        Row(
          mainAxisSize: widget.fill ? MainAxisSize.max : MainAxisSize.min,
          children: [
            for (final (i, c) in widget.children.indexed)
              if (widget.fill) Expanded(child: KeyedSubtree(key: keys[i], child: c)) else KeyedSubtree(key: keys[i], child: c),
          ],
        ),
      ],
    );
  }
}

class TopNav extends StatelessWidget {
  const TopNav({super.key, this.section});

  /// Highlighted item when shown over a page that isn't a main section.
  final Section? section;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app,
    builder: (context, _) {
      final on = section ?? app.section;
      return Align(
        alignment: Alignment.topCenter,
        child: Low(child: SizedBox(
          height: 92,
          width: double.infinity,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned(left: 48, child: Tap(label: 'HYFLIX home', r: 8, onTap: () => goTo(context, Section.home), child: Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: logo(36)))),
              Glass(
                r: 26,
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: _Glide(
                    on: _menu.indexWhere((m) => m.$2 == on),
                    r: 22,
                    color: wash(.2),
                    children: [
                      for (final (n, s) in _menu)
                        Tap(
                          label: n,
                          on: on == s,
                          onTap: () => goTo(context, s),
                          child: Container(height: 44, alignment: Alignment.center, padding: const EdgeInsets.symmetric(horizontal: 20), child: T(n, w: 600)),
                        ),
                    ],
                  ),
                ),
              ),
              Positioned(
                right: 48,
                child: Row(
                  spacing: 10,
                  children: [
                    Round('people', 'Watch together', () => goTo(context, Section.party), look: on == Section.party ? Look.white : Look.glass),
                    Round('search', 'Search', () => goTo(context, Section.search), look: on == Section.search ? Look.white : Look.glass),
                    const Me(),
                  ],
                ),
              ),
            ],
          ),
        )),
      );
    },
  );
}

/// The round initial: straight to your account.
class Me extends StatelessWidget {
  const Me({super.key, this.s = 48});
  final double s;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: s,
    child: Btn(app.name[0].toUpperCase(), look: Look.red, h: s, px: 0, fs: 16, label: 'Your account and settings', onTap: () => goTo(context, Section.settings)),
  );
}

class TabNav extends StatelessWidget {
  const TabNav({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: app, builder: (context, _) => _bar(context));

  Widget _bar(BuildContext context) {
    final f = Fit(context), s = app.section;
    const tint = Color(0xc216161a);
    Widget tab(String n, String icon, bool on, Section to) => Tap(
      label: n,
      on: on,
      r: 27,
      onTap: () => app.go(to),
      child: SizedBox(
        width: double.infinity,
        height: 56,
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Ic(icon, size: 22), const SizedBox(height: 3), T(n, z: 11, w: 600, lines: 1)]),
      ),
    );
    final browse = s == Section.movies || s == Section.shows || s == Section.anime;
    return Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, f.pads.bottom > 0 ? f.pads.bottom : 18),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.1,
            child: Row(
              spacing: 10,
              children: [
                Expanded(
                  child: Glass(
                    r: 31,
                    tint: tint,
                    child: SizedBox(
                      height: 62,
                      child: Padding(
                        padding: const EdgeInsets.all(3),
                        child: _Glide(on: browse ? 1 : const [Section.home, null, Section.library, Section.party].indexOf(s), r: 27, color: wash(.18), fill: true, children: [tab('Home', 'home', s == Section.home, Section.home), tab('Browse', 'film', browse, browse ? s : Section.movies), tab('Library', 'lib', s == Section.library, Section.library), tab('Parties', 'people', s == Section.party, Section.party)]),
                      ),
                    ),
                  ),
                ),
                Round('search', 'Search', () => app.go(Section.search), look: s == Section.search ? Look.white : Look.glass, s: 62),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
