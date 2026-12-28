import 'dart:math' as math;
import 'package:flutter/material.dart' hide Title;
import '../data.dart';
import '../load.dart';
import '../remote.dart';
import '../state.dart';
import '../ui.dart';
import 'home.dart';

class Browse extends StatefulWidget {
  const Browse(this.type, {super.key});

  /// Movies, Shows or Anime.
  final String type;
  @override
  State<Browse> createState() => _BrowseState();
}

class _BrowseState extends State<Browse> {
  String genre = 'All', region = 'All', year = 'All', sort = 'Popular';
  int? day;
  final scroll = ScrollController();

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  bool get filtered => genre != 'All' || region != 'All' || year != 'All';

  void clear() => setState(() => genre = region = year = 'All');

  /// A chip or a shelf's title opens everything like it.
  void pick(String v) {
    if (scroll.hasClients) scroll.jumpTo(0);
    setState(() {
      genre = regionFor[v] == null ? v : 'All';
      region = regionFor[v] ?? 'All';
      year = 'All';
    });
  }

  bool _chosen(String v) => v == 'All' ? !filtered : regionFor[v] == null ? genre == v : region == regionFor[v];

  /// Choices that run under whatever stands to their right.
  Widget _fade(Widget chips) => Expanded(
    child: ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (r) => const LinearGradient(colors: [white, white, Color(0x00ffffff)], stops: [0, .94, 1]).createShader(r),
      child: ClipRect(child: chips),
    ),
  );

  Widget _sorts(Fit f, {double h = 44}) => Seg(const ['Popular', 'Newest', 'Top rated'], sort, (v) => setState(() => sort = v), h: h, px: f.phone ? 13 : 18);

  /// The simple filters, with the sorting beside them where there is room.
  Widget _simple(Fit f) {
    final chips = Chips(chipsOf[widget.type]!, _chosen, pick, pad: EdgeInsets.symmetric(horizontal: f.x));
    if (f.phone) return chips;
    // One height, so nothing moves when the sorting appears.
    return SizedBox(
      height: 52,
      child: Row(children: [_fade(chips), if (filtered) Padding(padding: EdgeInsets.only(right: f.x), child: _sorts(f))]),
    );
  }

  /// One line of choices, with [end] at its right. White marks the one that is on.
  Widget _row(Fit f, String label, List<String> items, String v, ValueChanged<String> on, String all, [Widget? end]) {
    final first = f.desk ? 'All' : all;
    final chips = Chips([first, ...items], (x) => x == (v == 'All' ? first : v), (x) => setState(() => on(x == first ? 'All' : x)), solid: true, gap: 2, h: f.desk ? 40 : 44, px: 15, pad: EdgeInsets.only(left: f.desk ? 0 : f.x, right: f.x));
    if (!f.desk) return Padding(padding: const EdgeInsets.only(bottom: 2), child: end == null ? chips : Row(children: [_fade(chips), Padding(padding: EdgeInsets.only(right: f.x), child: end)]));
    return SizedBox(
      height: 46,
      child: Row(
        children: [
          SizedBox(width: 76, child: T(label, c: mute)),
          _fade(chips),
          ?end,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Live(
    (context) {
      final f = Fit(context), title = f.desk ? widget.type : 'Browse', adv = app.advancedFilters, name = MediaQuery.textScalerOf(context).scale(f.pick(30, 38, 36)) * 1.08;
      // Turned off in Settings: nothing may stay on that the simple row can't show.
      if (!adv && !chipsOf[widget.type]!.any((v) => _chosen(v) && (v == 'All' || year == 'All' && (genre == 'All' || region == 'All')))) genre = region = year = 'All';
      return Stack(
        fit: StackFit.expand,
        children: [
          SingleChildScrollView(
            controller: scroll,
            padding: EdgeInsets.only(top: f.desk ? 104 : f.top + 8, bottom: f.desk ? 72 : 110 + f.pads.bottom),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (f.desk)
                  Padding(padding: EdgeInsets.symmetric(horizontal: f.x), child: h1(title, 38))
                else
                  // [_types] goes in the space under the title.
                  Container(height: name + 66, alignment: Alignment.topLeft, padding: EdgeInsets.symmetric(horizontal: f.x), child: h1(title, f.pick(30, 38, 36))),
                Padding(
                  padding: adv ? EdgeInsets.fromLTRB(f.desk ? f.x : 0, f.desk ? 14 : 10, f.desk ? f.x : 0, f.desk && !filtered ? 12 : 4) : EdgeInsets.only(top: f.desk ? 16 : 12, bottom: 2),
                  child: !adv ? _simple(f) : Column(
                    children: [
                      _row(f, 'Genre', genresOf[widget.type]!, genre, (v) => genre = v, 'All genres'),
                      _row(f, 'Region', regionsOf[widget.type]!, region, (v) => region = v, 'All regions'),
                      _row(f, 'Year', years, year, (v) => year = v, 'Any year', filtered && !f.phone ? _sorts(f, h: 36) : null),
                    ],
                  ),
                ),
                if (filtered) _grid(f) else Load({'page': 'browse', 'type': widget.type}, (_, d) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _shelves(f, d))),
              ],
            ),
          ),
          if (f.desk) Align(alignment: Alignment.topCenter, child: SizedBox(height: 104, child: Scrim([(0, bg), (.55, bg), (1, shade(0))], down: true))) else _types(f, name + 14),
        ],
      );
    },
  );

  /// Movies, Shows and Anime. Scrolls up with the title, [under] it, then stays at the top.
  /// Outside the scrolling, so it can be tapped while the page still moves.
  Widget _types(Fit f, double under) => AnimatedBuilder(
    animation: Listenable.merge([scroll, app]),
    builder: (context, _) {
      final off = scroll.hasClients ? scroll.offset : 0.0, top = f.top + 8 + math.max(0.0, under - off), stuck = ((off - under) / 12).clamp(0.0, 1.0);
      return Stack(
        children: [
          Positioned(left: 0, right: 0, top: 0, height: f.top + 14 + 70 * stuck, child: IgnorePointer(child: Scrim([(0, bg), (stuck > 0 ? .9 : .55, bg), (1, shade(0))], down: true))),
          Positioned(
            left: f.x,
            right: f.x,
            top: top,
            // The page it leaves shows the new choice too, while it fades.
            child: Seg(const ['Movies', 'Shows', 'Anime'], switch (app.section) { Section.movies => 'Movies', Section.shows => 'Shows', Section.anime => 'Anime', _ => widget.type }, (v) => app.go(v == 'Movies' ? Section.movies : v == 'Shows' ? Section.shows : Section.anime), fill: true),
          ),
        ],
      );
    },
  );

  List<Widget> _shelves(Fit f, Json d) {
    final pw = f.pick(128.0, 184.0, 164.0), ph = f.pick(190.0, 272.0, 242.0), ww = f.pick(220.0, 300.0, 270.0), wh = f.pick(124.0, 169.0, 152.0), fs = f.phone ? 14.0 : 15.0, mt = f.pick(26.0, 40.0, 36.0);
    final movies = widget.type == 'Movies', fresh = titlesIn(d['fresh']);
    // One wide picture each; a card with only a poster would look cropped.
    final lead = titlesIn(d['featured']);
    List<(Title, Spot)> on(int i) => [
      for (final t in fresh)
        for (final s in [t.last, t.next].nonNulls)
          if (daysTo(s.date) == i) (t, s),
    ];
    String label(int i) => i == 0 ? 'Today' : tx(dayOf(DateTime.now().add(Duration(days: i))).padRight(3).substring(0, 3), dayOf(DateTime.now().add(Duration(days: i))));
    // Opens on the first day with something new.
    final pickd = day ?? [for (var i = 0; i < 7; i++) i].where((i) => on(i).isNotEmpty).firstOrNull ?? 0;
    final names = ['Today', 'Tomorrow', for (var i = 2; i < 7; i++) label(i)];
    final days = Seg(names, names[pickd], (v) => setState(() => day = names.indexOf(v)), px: f.phone ? 13 : 18);
    final week = on(pickd).isEmpty
        ? [SizedBox(height: wh + 50, child: const Center(child: T('No new episodes on this day.', z: 16, c: mute)))]
        : [for (final (t, s) in on(pickd)) Wide(t.k, spotName(t, s), w: ww, h: wh)];
    return [
      _Featured(lead),
      if (movies) Shelf('New Movies', mt: f.pick(22, 30), [for (final t in fresh) Wide(t.k, facts([t.caption, t.length]), w: ww, h: wh)]),
      if (widget.type == 'Shows') Shelf('New Episodes', mt: f.pick(22, 30), [for (final t in fresh) Wide(t.k, newest(t), w: ww, h: wh)]),
      if (widget.type == 'Anime')
        if (f.desk)
          Shelf('New This Week', mt: 30, week, extra: days, arrows: false)
        else ...[
          Padding(padding: EdgeInsets.fromLTRB(f.x, mt, f.x, 10), child: h2('New This Week', f.pick(20, 24))),
          SingleChildScrollView(scrollDirection: Axis.horizontal, clipBehavior: Clip.none, padding: EdgeInsets.symmetric(horizontal: f.x), child: days),
          SingleChildScrollView(scrollDirection: Axis.horizontal, clipBehavior: Clip.none, padding: EdgeInsets.fromLTRB(f.x, 14, f.x, 6), child: Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 12, children: week)),
        ],
      Shelf('Top ${widget.type} This Week', mt: mt, [for (final (i, t) in titlesIn(d['top']).indexed) Poster(t, w: pw, h: ph, fs: fs, rank: i + 1, cap: t.caption)]),
      for (final s in d['shelves'])
        Shelf(s['name'], mt: mt, onTitle: () => pick(s['name']), [
          for (final t in titlesIn(s['items'])) Poster(t, w: pw, h: ph, fs: fs, cap: facts([t.when, t.caption])),
        ]),
    ];
  }

  Widget _grid(Fit f) {
    return Results(
      // Variety shows are a type of their own on the server.
      {'type': genre == 'Variety' ? genre : widget.type, 'genre': genre == 'Variety' ? 'All' : genre, 'region': region, 'year': year, 'sort': sort},
      none: Padding(
        padding: EdgeInsets.fromLTRB(f.x, 90, f.x, 60),
        child: Column(
          children: [
            T('Nothing matches these filters', z: f.phone ? 22 : 28, w: 700, ls: -.015, a: TextAlign.center),
            const SizedBox(height: 12),
            const T('Remove one to see more titles.', z: 17, c: mute, a: TextAlign.center),
            const SizedBox(height: 22),
            Btn('Clear filters', onTap: clear),
          ],
        ),
      ),
      pad: EdgeInsets.symmetric(horizontal: f.x),
      head: (n) {
        final noun = widget.type == 'Anime' ? 'anime' : '${widget.type.toLowerCase().substring(0, widget.type.length - 1)}${n == 1 ? '' : 's'}';
        // Small and close to the grid it counts.
        final count = Row(mainAxisAlignment: MainAxisAlignment.end, spacing: 14, children: [if (app.advancedFilters) Btn('Clear filters', look: Look.bare, h: f.desk ? 30 : 44, px: 6, onTap: clear), T(tx('${many(n)} $noun', '${many(n)} 部${tr(widget.type)}'), z: 14, c: mute)]);
        return Padding(
          padding: EdgeInsets.fromLTRB(f.x, f.pick(12, 4), f.x, f.pick(10, 8)),
          child: f.phone ? Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [_sorts(f), count]) : count,
        );
      },
      grid: (l) => Padding(
        padding: EdgeInsets.symmetric(horizontal: f.x),
        child: Cells(
          target: f.pick(168, 252, 200),
          gap: f.pick(14, 24, 20),
          rowGap: f.pick(22, 32),
          items: l.length,
          cell: (i, w) => Poster(l[i], w: w, h: w * 1.49, fs: f.phone ? 15 : 16, cap: sort == 'Top rated' ? tx('Rated ${l[i].rating.toStringAsFixed(1)}', '评分 ${l[i].rating.toStringAsFixed(1)}') : facts([l[i].when, l[i].caption])),
        ),
      ),
    );
  }
}

/// Big cards, one at a time.
class _Featured extends StatefulWidget {
  const _Featured(this.items);
  final List<Title> items;
  @override
  State<_Featured> createState() => _FeaturedState();
}

class _FeaturedState extends State<_Featured> {
  PageController? c;
  double? frac;
  int page = 0;

  @override
  void dispose() {
    c?.dispose();
    super.dispose();
  }

  void move(int d) {
    final to = (page + d).clamp(0, widget.items.length - 1);
    still(context) ? c!.jumpToPage(to) : c!.animateToPage(to, duration: const Duration(milliseconds: 500), curve: settle);
  }

  @override
  Widget build(BuildContext context) {
    final f = Fit(context), gap = f.phone ? 12.0 : 20.0, h = f.phone ? 400.0 : 440.0, card = f.w - f.x * 2 - (f.phone ? 16 : 0);
    // Pages line up with the page margin; the next one peeks in at the edge.
    final fr = (card + gap) / (f.w - f.x);
    if (fr != frac) {
      frac = fr;
      final old = c;
      c = PageController(viewportFraction: fr, initialPage: page);
      if (old != null) WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
    return Padding(
      padding: EdgeInsets.only(top: f.phone ? 18 : 20, bottom: 6),
      child: SizedBox(
        height: h,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Padding(
              padding: EdgeInsets.only(left: f.x),
              child: PageView(
                key: ValueKey(frac),
                controller: c,
                padEnds: false,
                clipBehavior: Clip.none,
                onPageChanged: (i) => setState(() => page = i),
                children: [
                  for (final (i, t) in widget.items.indexed)
                    Focus(
                      canRequestFocus: false,
                      skipTraversal: true,
                      // Pages don't come into view by themselves for a TV remote.
                      onFocusChange: (v) => v && isTv ? c!.animateToPage(i, duration: ms(context, 350), curve: settle) : null,
                      child: Padding(padding: EdgeInsets.only(right: gap), child: _card(f, t)),
                    ),
                ],
              ),
            ),
            if (f.desk && !isTv && page > 0) Positioned(left: 68, child: Round('back', 'Previous', () => move(-1), s: 52)),
            if (f.desk && !isTv && page < widget.items.length - 1) Positioned(right: 68, child: Round('next', 'Next', () => move(1), s: 52)),
          ],
        ),
      ),
    );
  }

  Widget _card(Fit f, Title t) {
    final k = t.k, p = f.phone, d = t.last?.date;
    final tag = t.isMovie ? 'New movie' : d == null || daysTo(d) <= -7 ? 'Popular this week' : tx('New episode ${dayOf(d)}', '${dayOf(d)}更新');
    const base = Color(0xff101116);
    final play = Btn('Play', icon: 'play', look: Look.white, px: 27, onTap: () => playTitle(context, k));
    return Tap(
      r: p ? 22 : 26,
      label: '${tr(tag)}: ${t.name}',
      onTap: () => openTitle(context, k),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(p ? 22 : 26),
        child: ColoredBox(
          color: base,
          child: Stack(
            fit: StackFit.expand,
            children: [
              p ? Positioned(left: 0, right: 0, top: 0, height: 296, child: Art(k, big: true)) : Art(k, big: true),
              p ? Scrim([(0, base), (.26, base), (.4, base.withValues(alpha: .8)), (.62, base.withValues(alpha: 0))]) : const Scrim([(0, Color(0xe605060a)), (.36, Color(0xb305060a)), (.68, Color(0x0005060a))], across: true),
              Positioned(
                left: p ? 20 : 40,
                right: p ? 20 : null,
                bottom: p ? 20 : 38,
                width: p ? null : 500,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    T(tag, z: p ? 14 : 15, w: 600, c: soft),
                    const SizedBox(height: 6),
                    nameOf(t, p ? 27 : 42),
                    SizedBox(height: p ? 8 : 12),
                    T(facts([t.orig, t.caption, t.when, t.length]), z: p ? 14 : 16, w: 600, c: const Color(0xffececf0), lines: 2),
                    if (!p) Padding(padding: const EdgeInsets.only(top: 8), child: T(t.blurb, z: 17, w: 400, c: const Color(0xffe0e1e6), h: 1.5, lines: 3)),
                    SizedBox(height: p ? 16 : 22),
                    Row(spacing: 10, children: [if (p) Expanded(child: play) else play, listRound(k)]),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
