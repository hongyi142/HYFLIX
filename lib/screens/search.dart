import 'dart:async';
import 'package:flutter/material.dart' hide Title;
import '../api.dart';
import '../data.dart';
import '../load.dart';
import '../state.dart';
import '../ui.dart';

/// Search by name, or open a category. Filters are on the Browse pages.
class Search extends StatefulWidget {
  const Search({super.key});
  @override
  State<Search> createState() => _SearchState();
}

class _SearchState extends State<Search> {
  final q = TextEditingController();
  final scroll = ScrollController();
  Timer? _t;

  /// What the server is asked for: the box's text, once typing pauses.
  String asked = '';

  /// The category that is open, if any.
  String? open;

  @override
  void initState() {
    super.initState();
    q.addListener(typed);
    app.stepBack[Section.search] = () {
      if (open == null || q.text.isNotEmpty) return false;
      show(null);
      return true;
    };
  }

  void typed() {
    final s = q.text.trim();
    _t?.cancel();
    if (s == asked) return;
    if (s.isEmpty) return setState(() => asked = '');
    _t = Timer(const Duration(milliseconds: 350), () => setState(() => asked = s));
  }

  void show(String? c) {
    if (scroll.hasClients) scroll.jumpTo(0);
    setState(() => open = c);
  }

  /// Opening something from the results makes the search worth keeping.
  void keep() {
    final s = asked;
    if (s.isNotEmpty) app.recent = [s, ...app.recent.where((x) => x != s)].take(6).toList();
  }

  @override
  void dispose() {
    _t?.cancel();
    scroll.dispose();
    app.stepBack.remove(Section.search);
    q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([app, q]),
    builder: (context, _) {
      final f = Fit(context);
      return Stack(
        fit: StackFit.expand,
        children: [
          SingleChildScrollView(
            controller: scroll,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.only(top: f.desk ? 112 : f.top + 10, bottom: f.desk ? 60 : 110 + f.pads.bottom),
            child: _page(f),
          ),
          Align(alignment: Alignment.topCenter, child: SizedBox(height: f.desk ? 104 : f.top + 6, child: Scrim([(0, bg), (.55, bg), (1, shade(0))], down: true))),
        ],
      );
    },
  );

  Widget _page(Fit f) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: f.x),
          child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 820), child: searchField(q, h: f.desk ? 60 : 50))),
        ),
        if (q.text.trim().isEmpty && open != null) _category(f, open!) else if (asked.isEmpty) ..._idle(f) else _hits(f, (l) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _found(f, l))),
      ],
    );
  }

  /// Titles that match the text in the box.
  Widget _hits(Fit f, Widget Function(List<Title>) done) => Load({'page': 'search', 'q': asked}, keep: true, wait: Padding(padding: EdgeInsets.symmetric(horizontal: f.x), child: const Waiting(hero: false)), (_, d) {
    final l = titlesIn(d['items']).toList();
    return l.isEmpty ? _none(tx('No titles match “$asked”', '没有找到“$asked”'), 'Check the spelling, or try the original title.', f) : done(l);
  });

  /// A category's picture is its most popular title that no earlier one shows.
  Widget _face(int i) => Load({'page': 'list', 'genre': categories[i], 'n': '1'}, wait: const ColoredBox(color: Color(0xff1b1c22)), fail: (_) => const ColoredBox(color: Color(0xff1b1c22)), (_, _) {
    final used = <String>{};
    Title? mine;
    for (final c in categories.take(i + 1)) {
      mine = titlesIn(api.peek({'page': 'list', 'genre': c, 'n': '1'})?['items']).where((t) => t.wide.isNotEmpty && !used.contains(t.k)).firstOrNull;
      if (mine != null) used.add(mine.k);
    }
    return mine == null ? const ColoredBox(color: Color(0xff1b1c22)) : Art(mine.k);
  });

  Widget _category(Fit f, String c) => Padding(
    padding: EdgeInsets.fromLTRB(f.x, f.desk ? 32 : 18, f.x, 0),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        backTo('All categories', () => show(null)),
        const SizedBox(height: 10),
        h1(c, f.pick(28, 36, 34)),
        const SizedBox(height: 22),
        Results({'genre': c}, key: ValueKey(c), grid: (l) => _posters(f, l)),
      ],
    ),
  );

  List<Widget> _idle(Fit f) => [
    if (app.recent.isNotEmpty) Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Center(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(horizontal: f.x),
          child: Row(
            spacing: 8,
            children: [
              const T('Recent', c: mute),
              for (final r in app.recent)
                Tap(
                  onTap: () => q.text = r,
                  label: tx('Search $r', '搜索 $r'),
                  child: Container(height: 44, alignment: Alignment.center, padding: const EdgeInsets.symmetric(horizontal: 18), decoration: BoxDecoration(color: wash(.08), borderRadius: BorderRadius.circular(22)), child: T(r)),
                ),
            ],
          ),
        ),
      ),
    ),
    Padding(
      padding: EdgeInsets.fromLTRB(f.x, f.desk ? 40 : 22, f.x, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          h2('Browse', f.phone ? 22 : 24),
          SizedBox(height: f.phone ? 14 : 18),
          Cells(
            target: f.pick(170, 321, 240),
            gap: f.phone ? 12 : 20,
            rowGap: f.phone ? 12 : 20,
            items: categories.length,
            cell: (i, w) {
              final n = categories[i];
              return Tap(
                r: 16,
                lift: true,
                label: n,
                onTap: () => show(n),
                child: frame(
                  Stack(
                    fit: StackFit.expand,
                    children: [
                      _face(i),
                      const Scrim([(0, Color(0xd905060a)), (.7, Color(0x0005060a))]),
                      Positioned(left: 16, bottom: 13, child: T(n, z: f.phone ? 17 : 22, w: 700, ls: -.01)),
                    ],
                  ),
                  f.phone ? 118 : w * .78,
                  r: 16,
                ),
              );
            },
          ),
        ],
      ),
    ),
  ];

  List<Widget> _found(Fit f, List<Title> hit) {
    final top = hit.first, rest = hit.skip(1).take(4).toList();
    final p = !f.desk;
    final best = Tap(
      r: 22,
      label: tx('Top result: ${top.name}', '最佳匹配：${top.name}'),
      onTap: () {
        keep();
        openTitle(context, top.k);
      },
      child: frame(
        Stack(
          fit: StackFit.expand,
          children: [
            Art(top.k, big: true),
            const Scrim([(0, Color(0xeb05060a)), (.68, Color(0x0005060a))]),
            Positioned(
              left: p ? 18 : 28,
              right: p ? 16 : 28,
              bottom: p ? 16 : 26,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        nameOf(top, p ? 24 : 36),
                        SizedBox(height: p ? 5 : 8),
                        T(facts([if (!p) top.orig, top.kindName, top.when, top.caption]), z: p ? 14 : 16, w: p ? 500 : 600, c: soft),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  p ? Round('play', tx('Play ${top.name}', '播放 ${top.name}'), () => playTitle(context, top.k), look: Look.white) : Btn('Play', icon: 'play', look: Look.white, onTap: () => playTitle(context, top.k)),
                ],
              ),
            ),
          ],
        ),
        p ? 216 : 348,
        r: p ? 20 : 22,
      ),
    );
    final also = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (rest.isEmpty && !p) const Padding(padding: EdgeInsets.only(top: 8), child: T('No other titles match.', z: 16, c: mute)),
        for (final t in rest)
          Tap(
            r: 10,
            label: facts([t.name, t.kindName, t.when]),
            onTap: () {
              keep();
              openTitle(context, t.k);
            },
            child: SizedBox(
              height: p ? 80 : 87,
              child: Row(
                children: [
                  frame(Art(t.k), p ? 64 : 72, w: p ? 112 : 128, r: 10),
                  SizedBox(width: p ? 14 : 18),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        T(t.name, raw: true, z: p ? 16 : 17, w: 600, lines: 1),
                        const SizedBox(height: 4),
                        T(p ? facts([t.when, t.caption]) : facts([t.orig, t.kindName, t.when, t.caption]), z: p ? 13 : 14, c: mute, lines: 1),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
    return [
      Padding(
        padding: EdgeInsets.fromLTRB(f.x, p ? 22 : 36, f.x, 0),
        child: p
            ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [best, const SizedBox(height: 10), also])
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 7, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [h2('Top result'), const SizedBox(height: 14), best])),
                  const SizedBox(width: 32),
                  Expanded(flex: 5, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [h2('Also matching'), const SizedBox(height: 14), also])),
                ],
              ),
      ),
      if (hit.length > 5) Padding(
        padding: EdgeInsets.fromLTRB(f.x, p ? 18 : 38, f.x, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [h2('More results', p ? 20 : 22), const SizedBox(height: 14), _posters(f, hit.skip(5).toList())],
        ),
      ),
    ];
  }

  Widget _posters(Fit f, List<Title> l) => Cells(
    target: f.pick(108, 176, 150),
    min: 3,
    gap: f.pick(12, 24, 18),
    rowGap: f.phone ? 16 : 26,
    items: l.length,
    cell: (i, w) => Poster(l[i], w: w, h: w * 1.49, fs: f.phone ? 14 : 15, cap: f.phone ? null : facts([l[i].when, l[i].caption])),
  );

  Widget _none(String t, String s, Fit f) => Padding(
    padding: EdgeInsets.fromLTRB(f.x, 120, f.x, 0),
    child: Column(children: [T(t, z: f.phone ? 22 : 28, w: 700, ls: -.015, a: TextAlign.center), const SizedBox(height: 12), T(s, z: 17, c: mute, a: TextAlign.center)]),
  );
}
