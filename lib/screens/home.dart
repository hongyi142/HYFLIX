import 'dart:async';
import 'package:flutter/material.dart' hide Title;
import '../api.dart';
import '../data.dart';
import '../load.dart';
import '../shell.dart';
import '../remote.dart';
import '../state.dart';
import '../ui.dart';
import 'party.dart';

/// "九盏灯 | Historical drama, 2026, 40 episodes"
Widget metaLine(String orig, String rest, {double z = 17, bool centre = false}) => Text.rich(
  TextSpan(
    children: [
      if (orig.isNotEmpty) ...[TextSpan(text: orig), TextSpan(text: '   |   ', style: TextStyle(color: wash(.55)))],
      TextSpan(text: rest),
    ],
  ),
  style: ts(z, w: 600, c: const Color(0xffececf0)),
  textAlign: centre ? TextAlign.center : null,
);

String factsOf(Title t) => facts([t.caption, t.when, t.length]);

Btn listBtn(String k, {Look look = Look.glass}) => Btn('My List', icon: app.saved(k) ? 'check' : 'plus', look: look, on: app.saved(k), onTap: () => app.toggleSaved(k));
Widget listRound(String k, {Look look = Look.glass, double s = 48}) => Round(app.saved(k) ? 'check' : 'plus', app.saved(k) ? 'Remove from My List' : 'Add to My List', () => app.toggleSaved(k), look: look, s: s);

class Home extends StatelessWidget {
  const Home({super.key});

  @override
  Widget build(BuildContext context) => Live(
    (context) {
      final f = Fit(context), all = app.continuing, going = all.where((w) => titleOf(w.k).full).toList(), fresh = going.isEmpty;
      // Popular titles stand in only when there really is nothing to continue.
      final hold = fresh && all.isNotEmpty && api.waiting;
      return Stack(
        fit: StackFit.expand,
        children: [
          SingleChildScrollView(
            child: Load(const {'page': 'home'}, wait: Padding(padding: EdgeInsets.only(top: f.desk ? 80 : f.top + 56), child: const Waiting()), (context, d) {
              if (hold) return Padding(padding: EdgeInsets.only(top: f.desk ? 80 : f.top + 56), child: const Waiting());
              final lead = fresh ? [for (final t in titlesIn(d['popular'])) t.k] : going.map((w) => w.k).take(8).toList();
              return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (f.desk)
                  _DeskHero(lead, fresh: fresh)
                else ...[
                  _TouchHero(lead.first),
                  if (going.length > 1)
                    Shelf('Continue Watching', mt: f.pick(22, 26), [
                      for (final w in going.skip(1)) Wide(w.k, w.ep == 0 ? leftOf(w) : facts([epShort(w.k, w.ep), leftOf(w)]), w: f.pick(210, 250), h: f.pick(118, 141), progress: w.p > 0 ? w.p : null),
                    ]),
                ],
                ..._rows(context, f, fresh ? null : titleOf(going.first.k), d),
                SizedBox(height: f.desk ? 64 : 112 + f.pads.bottom),
              ],
            );
            }),
          ),
          Align(alignment: Alignment.topCenter, child: SizedBox(height: f.desk ? 128 : 112, child: Scrim([(0, shade(.8)), (1, shade(0))], down: true))),
          if (!f.desk)
            Positioned(
              left: f.x,
              right: f.x,
              top: f.top + 8,
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [logo(f.pick(24, 28)), const Me(s: 44)]),
            ),
        ],
      );
    },
  );

  /// [last] is what was watched most recently, if anything.
  List<Widget> _rows(BuildContext context, Fit f, Title? last, Json d) {
    final pw = f.pick(128.0, 184.0, 164.0), ph = f.pick(190.0, 272.0, 242.0), ww = f.pick(220.0, 300.0, 270.0), wh = f.pick(124.0, 169.0, 152.0), fs = f.phone ? 14.0 : 15.0;
    Poster post(Title t, [int? rank]) => Poster(t, w: pw, h: ph, fs: fs, rank: rank, cap: f.phone ? null : t.caption);
    final banner = d['banner'] == null ? null : titleOf(d['banner']['k']), more = last?.similar ?? const [];
    return [
      Shelf('Top 10 This Week', mt: f.pick(22, 26), [for (final (i, t) in titlesIn(d['top']).indexed) post(t, i + 1)]),
      for (final s in d['shelves'])
        if (titlesIn(s['items']).isNotEmpty) Shelf(s['name'], [for (final t in titlesIn(s['items'])) post(t)]),
      // An add-on that can't answer leaves no gap.
      if (app.bangumi)
        Load(const {'page': 'bangumi'}, wait: const SizedBox(), fail: (_) => const SizedBox(), (context, d) {
          final l = titlesIn(d['items']);
          return l.isEmpty ? const SizedBox() : Shelf('New Chinese Animation', [for (final t in l) post(t)]);
        }),
      if (last == null)
        Shelf('New Movies', onTitle: () => goTo(context, Section.movies), [for (final t in titlesIn(d['movies'])) post(t)])
      else
        Shelf('New Episodes', onTitle: () => goTo(context, Section.shows), [for (final t in titlesIn(d['episodes'])) Wide(t.k, newest(t), w: ww, h: wh)]),
      if (banner != null) _Banner(f, banner),
      if (more.isNotEmpty) Shelf(tx('More Like ${last!.name}', '与《${last.name}》类似'), [for (final t in more) post(t)]),
    ];
  }
}

/// Artwork fills the window and follows the card under the mouse.
class _DeskHero extends StatefulWidget {
  const _DeskHero(this.keys, {required this.fresh});
  final List<String> keys;
  final bool fresh;
  @override
  State<_DeskHero> createState() => _DeskHeroState();
}

class _DeskHeroState extends State<_DeskHero> {
  String? cur;
  Timer? _t;

  /// The TV remote is in the row of cards.
  bool inRow = false;

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  /// A short pause, so crossing the row doesn't flicker through every title.
  void hover(String k, bool on) {
    _t?.cancel();
    if (on) _t = Timer(const Duration(milliseconds: 140), () => mounted ? setState(() => cur = k) : null);
  }

  @override
  Widget build(BuildContext context) {
    final f = Fit(context), k = widget.keys.contains(cur) ? cur! : widget.keys.first, t = titleOf(k), narrow = f.w < 1200;
    return SizedBox(
      height: (f.size.height - 54).clamp(640.0, 1100.0),
      child: Stack(
        fit: StackFit.expand,
        children: [
          for (final x in widget.keys) Positioned(key: ValueKey(x), left: 0, right: 0, top: 0, bottom: 2, child: AnimatedOpacity(opacity: x == k ? 1 : 0, duration: ms(context, 450), child: Art(x, pos: Alignment.center, big: true))),
          const Scrim([(0, Color(0xd605060a)), (.36, Color(0x8005060a)), (.62, Color(0x0005060a))], across: true),
          Scrim([(.0, bg), (.03, bg), (.27, shade(.74)), (.54, shade(0))]),
          Positioned(
            left: 48,
            bottom: 256,
            width: 640,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                nameOf(t, narrow ? 52 : 62),
                const SizedBox(height: 12),
                metaLine(t.orig, factsOf(t)),
                const SizedBox(height: 10),
                ConstrainedBox(constraints: const BoxConstraints(maxWidth: 540, minHeight: 54), child: T(t.blurb, z: 18, w: 400, c: soft, h: 1.5, lines: 3)),
                const SizedBox(height: 24),
                Row(
                  spacing: 12,
                  children: [
                    Btn(resumeLabel(k), icon: 'play', look: Look.white, px: 27, onTap: () => playTitle(context, k)),
                    listBtn(k),
                    if (widget.fresh) Btn('Details', look: Look.glass, onTap: () => openTitle(context, k)) else Btn('Watch together', icon: 'people', look: Look.glass, onTap: () => hostParty(context, k)),
                  ],
                ),
              ],
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(padding: const EdgeInsets.symmetric(horizontal: 48), child: h2(widget.fresh ? 'Popular Right Now' : 'Continue Watching', 20)),
                Focus(
                  canRequestFocus: false,
                  skipTraversal: true,
                  onFocusChange: (v) => setState(() => inRow = v),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    clipBehavior: Clip.none,
                    padding: const EdgeInsets.fromLTRB(48, 14, 48, 8),
                    child: Row(spacing: 16, children: [for (final x in widget.keys) _card(x, x == k)]),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _card(String k, bool on) {
    final w = app.resume(k), note = w == null ? titleOf(k).caption : facts([if (w.ep > 0) epShort(k, w.ep), leftOf(w)]);
    return SizedBox(
      width: 252,
      child: Tap(
        r: 14,
        ringH: 0,
        label: '${titleOf(k).name}, $note',
        onHover: (v) => hover(k, v),
        onTap: () => openTitle(context, k),
        child: Column(
          children: [
            AnimatedContainer(
              duration: ms(context, 150),
              foregroundDecoration: BoxDecoration(borderRadius: BorderRadius.circular(17), border: Border.all(width: 3, color: wash(!on ? 0 : isTv && !inRow ? .3 : 1), strokeAlign: BorderSide.strokeAlignOutside)),
              child: frame(Stack(fit: StackFit.expand, children: [Art(k), if (w != null && w.p > 0) ...progressOver(w.p)]), 142, w: 252),
            ),
            const SizedBox(height: 10),
            Row(children: [Expanded(child: T(titleOf(k).name, raw: true, z: 14, w: 600, lines: 1)), const SizedBox(width: 8), T(note, z: 14, c: mute)]),
          ],
        ),
      ),
    );
  }
}

class _TouchHero extends StatelessWidget {
  const _TouchHero(this.k);
  final String k;

  @override
  Widget build(BuildContext context) {
    final f = Fit(context), t = titleOf(k), phone = f.phone;
    final go = Btn(resumeLabel(k), icon: 'play', look: Look.white, px: 27, onTap: () => playTitle(context, k));
    return SizedBox(
      height: f.pick(510.0, 660.0).clamp(300.0, f.size.height * (phone ? .75 : .85)),
      child: Tap(
        r: 0,
        label: tx('Open ${t.name}', '打开 ${t.name}'),
        onTap: () => openTitle(context, k),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned(left: 0, right: 0, top: 0, bottom: 2, child: Art(k, big: true)),
            Scrim([(0, bg), (.02, bg), (.3, shade(.76)), (.6, shade(0))]),
            Positioned(
              left: f.x,
              right: f.x,
              bottom: phone ? 6 : 10,
              child: phone
                  ? Column(
                      children: [
                        nameOf(t, 38, a: TextAlign.center),
                        const SizedBox(height: 9),
                        metaLine(t.orig, t.caption, z: 15, centre: true),
                        const SizedBox(height: 16),
                        Row(spacing: 10, children: [Expanded(child: go), listRound(k)]),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        nameOf(t, 54),
                        const SizedBox(height: 12),
                        metaLine(t.orig, factsOf(t)),
                        const SizedBox(height: 10),
                        ConstrainedBox(constraints: const BoxConstraints(maxWidth: 520), child: T(t.blurb, z: 17, w: 400, c: soft, h: 1.5, lines: 3)),
                        const SizedBox(height: 20),
                        Row(spacing: 12, children: [go, listBtn(k), Btn('Watch together', icon: 'people', look: Look.glass, onTap: () => hostParty(context, k))]),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "New and trending": one title, given room.
class _Banner extends StatelessWidget {
  const _Banner(this.f, this.t);
  final Fit f;
  final Title t;

  @override
  Widget build(BuildContext context) {
    const c = Color(0xff16171c), clear = Color(0x0016171c);
    final k = t.k, p = f.phone, play = Btn('Play', icon: 'play', look: Look.white, onTap: () => playTitle(context, k));
    return Padding(
      padding: EdgeInsets.fromLTRB(f.x, p ? 32 : 48, f.x, 0),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(p ? 20 : 24),
        child: Container(
          height: p ? 330 : 300,
          color: c,
          child: Stack(
            children: [
              if (p)
                Positioned(left: 0, right: 0, top: 0, height: 230, child: Art(k))
              else
                Align(alignment: Alignment.centerRight, child: FractionallySizedBox(widthFactor: .66, heightFactor: 1, child: Art(k, big: true))),
              p ? const Scrim([(0, c), (.36, c), (.72, clear)]) : const Scrim([(0, c), (.35, c), (.68, clear)], across: true),
              Positioned(
                left: p ? 18 : 36,
                right: p ? 18 : null,
                bottom: p ? 18 : 0,
                top: p ? null : 0,
                width: p ? null : 470,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    T('New and trending', z: p ? 14 : 15, w: 600, c: mute),
                    const SizedBox(height: 6),
                    nameOf(t, p ? 28 : 38),
                    const SizedBox(height: 8),
                    T(p ? facts([t.orig, t.caption, t.length]) : t.blurb, z: p ? 14 : 16, w: 400, c: soft, h: 1.5, lines: p ? 2 : 3),
                    SizedBox(height: p ? 14 : 20),
                    Row(spacing: 10, children: [if (p) Expanded(child: play) else play, if (p) listRound(k, look: Look.grey) else listBtn(k, look: Look.grey)]),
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
