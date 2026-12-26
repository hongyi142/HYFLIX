import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart' hide Title;
import '../data.dart';
import '../load.dart';
import '../shell.dart';
import '../source.dart';
import '../state.dart';
import '../ui.dart';
import '../fetch.dart' show wrongWith;
import 'choose.dart';
import 'home.dart';
import 'party.dart';

class TitlePage extends StatefulWidget {
  const TitlePage(this.k, {super.key});
  final String k;
  @override
  State<TitlePage> createState() => _TitlePageState();
}

class _TitlePageState extends State<TitlePage> {
  Title get t => titleOf(widget.k);

  /// Episodes by season, or in tens. Long runs go in fifties.
  List<(String, List<Episode>)> get groups {
    final eps = episodesOf(widget.k), step = eps.length > 100 ? 50 : 10;
    return [
      if (t.seasons > 1)
        for (final s in {for (final e in eps) e.season}) (tx('Season $s', '第 $s 季'), eps.where((e) => e.season == s).toList())
      else
        for (var i = 0; i < eps.length; i += step) ('${i + 1}–${(i + step).clamp(0, eps.length)}', eps.sublist(i, (i + step).clamp(0, eps.length))),
    ];
  }

  String? _group;
  String get group => _group ?? (groups.where((g) => g.$2.any((e) => e.n == (app.resume(widget.k)?.ep ?? 1))).firstOrNull ?? groups.firstOrNull)?.$1 ?? '';
  set group(String v) => _group = v;
  List<Episode> get shown => groups.where((g) => g.$1 == group).firstOrNull?.$2 ?? const [];

  /// False for a series that is announced but not out.
  bool get out => t.isMovie || !t.full || episodesOf(widget.k).isNotEmpty;

  static const _soon = Padding(padding: EdgeInsets.symmetric(vertical: 20), child: T('No episodes are out yet.', z: 16, c: mute));

  /// The part under the picture needs the title's own page.
  Widget _load(Widget Function() done) => Load({'page': 'title', 'k': widget.k}, wait: const Waiting(hero: false), (_, _) => done());

  Future<void> download() async {
    final ep = t.isMovie ? 0 : (app.resume(widget.k)?.ep ?? 1), had = app.dl.of(widget.k, ep) != null;
    final what = ep == 0 ? t.name : '${t.name} ${epShort(widget.k, ep)}';
    void add(String src, [String? part]) {
      app.dl.add(widget.k, ep, src, part);
      app.say(tx('Downloading $what', '正在下载 $what'));
    }

    if (had) return app.say(tx('$what is already in Downloads', '$what 已在下载中'));
    final src = app.videoFor(widget.k, ep);
    // What is already chosen for playing, unless it's a file on this device.
    if (src != null && wrongWith(src) == null) return add(src, app.parts[(widget.k, ep)]);
    // Ask the built-in sources before asking the person for a link.
    app.say('Choosing the best source');
    final hit = await findSource(t, ep);
    if (!mounted) return;
    if (hit != null && wrongWith(hit.src) == null) {
      app.found[(widget.k, ep)] = hit.src;
      return add(hit.src, null);
    }
    app.toast.value = null;
    Navigator.of(context).push(pageRoute(ChooseDownload(widget.k, ep, add))).ignore();
  }

  @override
  Widget build(BuildContext context) => Screen(
    child: ListenableBuilder(
      listenable: Listenable.merge([app, app.dl]),
      builder: (context, _) {
        final f = Fit(context);
        return Stack(
          fit: StackFit.expand,
          children: [
            SingleChildScrollView(child: f.phone ? _phone(f) : _wide(f)),
            if (f.desk) ...[
              Align(alignment: Alignment.topCenter, child: SizedBox(height: 128, child: Scrim([(0, shade(.8)), (1, shade(0))], down: true))),
              TopNav(section: t.isMovie ? Section.movies : t.isAnime ? Section.anime : Section.shows),
            ] else
              Positioned(
                left: f.x,
                right: f.x,
                top: f.top + 6,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Round('back', 'Back', () => Navigator.pop(context)),
                  ],
                ),
              ),
            if (app.party != null) PartyPill(bottom: 28 + f.pads.bottom),
          ],
        );
      },
    ),
  );

  bool get _have => app.dl.of(widget.k, t.isMovie ? 0 : (app.resume(widget.k)?.ep ?? 1)) != null;

  String get _play {
    final w = app.resume(widget.k);
    return w != null && w.ep == 0 ? tx('Resume, ${leftOf(w)}', '继续播放，${leftOf(w)}') : resumeLabel(widget.k);
  }

  Widget _wide(Fit f) {
    final heroH = (f.size.height - 90).clamp(620.0, 1000.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: heroH,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Art(widget.k, pos: Alignment.center, big: true),
              const Scrim([(0, Color(0xcc05060a)), (.42, Color(0x5905060a)), (.64, Color(0x0005060a))], across: true),
              Scrim([(0, bg), (.01, bg), (.3, shade(.4)), (.55, shade(0))]),
              if (f.desk) Positioned(left: 48, top: 112, child: backTo('Back', () => Navigator.pop(context))),
              Positioned(
                left: f.x,
                bottom: 110,
                width: 620,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    nameOf(t, f.w < 1200 ? 52 : 62),
                    const SizedBox(height: 12),
                    metaLine(t.orig, factsOf(t)),
                    const SizedBox(height: 10),
                    ConstrainedBox(constraints: const BoxConstraints(maxWidth: 540), child: T(t.blurb, z: 18, w: 400, c: soft, h: 1.5, lines: 4)),
                    const SizedBox(height: 24),
                    Row(
                      spacing: 12,
                      children: [
                        if (out) Btn(_play, icon: 'play', look: Look.white, px: 29, onTap: () => playTitle(context, widget.k)),
                        listRound(widget.k),
                        if (out && !kIsWeb) Round(_have ? 'tick' : 'down', _have ? 'In Downloads' : 'Download', download),
                        if (out) Round('people', 'Watch together', () => hostParty(context, widget.k)),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Transform.translate(
          offset: const Offset(0, -48),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: f.x),
            child: _load(() => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Row(
                        spacing: 24,
                        children: [
                          h2(t.isMovie ? 'Cast' : 'Episodes', 26),
                          if (groups.length > 1)
                            Flexible(
                              child: SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(color: wash(.08), borderRadius: BorderRadius.circular(26)),
                                  child: Padding(
                                    padding: const EdgeInsets.all(4),
                                    child: Row(
                                      children: [
                                        for (final (g, _) in groups)
                                          Tap(
                                            label: t.seasons > 1 ? g : tx('Episodes $g', '第 $g 集'),
                                            on: g == group,
                                            onTap: () => setState(() => group = g),
                                            child: Container(height: 44, alignment: Alignment.center, padding: const EdgeInsets.symmetric(horizontal: 17), decoration: BoxDecoration(color: wash(g == group ? .22 : 0), borderRadius: BorderRadius.circular(22)), child: T(g, w: 600)),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                if (t.isMovie) _cast(f) else for (final e in shown) _row(e),
                if (!out) _soon,
                if (t.similar.isNotEmpty) ...[
                  const SizedBox(height: 40),
                  h2('More Like This', 26),
                  const SizedBox(height: 18),
                  Cells(target: 207, min: 3, items: t.similar.length, cell: (i, w) => Poster(t.similar[i], w: w, h: w * 1.5)),
                ],
                if (t.isMovie) ...[
                  Padding(padding: const EdgeInsets.only(top: 46, bottom: 28), child: SizedBox(height: 1, width: double.infinity, child: ColoredBox(color: wash(.14)))),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: _facts([('Director', t.by.join(', ')), ('Released', t.when)])),
                      Expanded(child: _facts([('Language', t.langs.join(tx(', ', '、'))), ('Country', t.places.map(tr).join(tx(', ', '、')))])),
                    ],
                  ),
                ],
              ],
            )),
          ),
        ),
      ],
    );
  }

  Widget _facts(List<(String, String)> f) => Column(
    children: [
      for (final (a, b) in f)
        if (b.isNotEmpty) Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(children: [SizedBox(width: 124, child: T(a, c: mute)), Expanded(child: T(b))]),
        ),
    ],
  );

  Widget _initials(String n, double s) => T(n.split(' ').where((x) => x.isNotEmpty).take(2).map((x) => x.characters.first).join(), z: s * .3, w: 600);

  Widget _cast(Fit f) => Cells(
    target: 207,
    min: f.phone ? 3 : 3,
    gap: f.phone ? 12 : 20,
    rowGap: 22,
    items: t.cast.length.clamp(0, f.phone ? 6 : 12),
    cell: (i, w) {
      final (n, r, photo) = t.cast[i];
      final s = f.phone ? 84.0 : 120.0;
      return Column(
        children: [
          ExcludeSemantics(
            child: Container(
              width: s,
              height: s,
              alignment: Alignment.center,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(shape: BoxShape.circle, color: const [Color(0xff5a3428), Color(0xff2f4656), Color(0xff4a3a5e), Color(0xff3d4a34), Color(0xff5c4630), Color(0xff34404f)][i % 6]),
              child: photo.isEmpty ? _initials(n, s) : SizedBox.expand(child: netImage(photo, 'w185', Center(child: _initials(n, s)))),
            ),
          ),
          const SizedBox(height: 12),
          T(n, raw: true, z: f.phone ? 14 : 16, w: 600, a: TextAlign.center),
          const SizedBox(height: 3),
          T(r, raw: true, z: f.phone ? 13 : 14, c: mute, a: TextAlign.center, lines: 2),
        ],
      );
    },
  );

  (Watch?, String) _status(Episode e) {
    final w = app.watched(widget.k, e.n);
    return (w, w == null ? (e.minutes > 0 ? mins(e.minutes) : '') : w.done ? tr('Watched') : leftOf(w));
  }

  Widget _row(Episode e) {
    final (w, note) = _status(e);
    final on = w != null && !w.done;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Transform.translate(
        offset: const Offset(-8, 0),
        child: Tap(
          r: 16,
          label: tx('Episode ${e.inSeason}, ${e.name}, $note', '第 ${e.inSeason} 集，${e.name}，$note'),
          onTap: () => openPlayer(context, widget.k, e.n),
          child: Container(
            decoration: BoxDecoration(color: wash(on ? .1 : 0), borderRadius: BorderRadius.circular(16)),
            padding: const EdgeInsets.fromLTRB(8, 10, 16, 10),
            child: Row(
              children: [
                SizedBox(width: 40, child: T('${e.inSeason}', z: 16, w: 600, c: mute, a: TextAlign.right)),
                const SizedBox(width: 18),
                frame(Art(widget.k, still: e.still), 100, w: 178, r: 10),
                const SizedBox(width: 18),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      T(e.name, raw: true, z: 16, w: 600, h: 1.3),
                      const SizedBox(height: 4),
                      T(e.blurb, z: 14, w: 400, c: mute, h: 1.4, lines: 2),
                      if (on) Padding(padding: const EdgeInsets.only(top: 9), child: SizedBox(width: 260, child: bar(w.p, o: .28))),
                    ],
                  ),
                ),
                const SizedBox(width: 18),
                T(note, z: 14, c: mute),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _phone(Fit f) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Stack(
        children: [
          Positioned(left: 0, right: 0, top: 0, height: 520, child: Art(widget.k, big: true)),
          Positioned(left: 0, right: 0, top: 0, height: 522, child: Scrim([(0, bg), (.02, bg), (.3, shade(.75)), (.62, shade(0))])),
          Padding(
            padding: EdgeInsets.fromLTRB(f.x, 326, f.x, 0),
            child: Column(
              children: [
                nameOf(t, 38, a: TextAlign.center),
                const SizedBox(height: 10),
                metaLine(t.orig, facts([t.caption, if (t.isMovie) t.length]), z: 15, centre: true),
                const SizedBox(height: 16),
                if (out) SizedBox(width: double.infinity, child: Btn(_play, icon: 'play', look: Look.white, onTap: () => playTitle(context, widget.k))),
                const SizedBox(height: 10),
                Row(
                  spacing: 10,
                  children: [
                    Expanded(child: Btn('My List', icon: app.saved(widget.k) ? 'check' : 'plus', fs: 14, px: 8, on: app.saved(widget.k), onTap: () => app.toggleSaved(widget.k))),
                    if (out && !kIsWeb) Expanded(child: Btn('Download', icon: _have ? 'tick' : 'down', fs: 14, px: 8, onTap: download)),
                    if (out) Expanded(child: Btn('Party', icon: 'people', fs: 14, px: 8, label: 'Watch together', onTap: () => hostParty(context, widget.k))),
                  ],
                ),
                const SizedBox(height: 16),
                Align(alignment: Alignment.centerLeft, child: T(t.blurb, z: 16, w: 400, c: const Color(0xffe2e3e8), h: 1.5, lines: 6)),
              ],
            ),
          ),
        ],
      ),
      Padding(
        padding: EdgeInsets.fromLTRB(f.x, 20, f.x, 40 + f.pads.bottom),
        child: _load(() => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: h2(t.isMovie ? 'Cast' : 'Episodes')),
                if (groups.length > 1)
                  Builder(
                    builder: (c) => Btn(group, trail: 'chev', h: 44, label: tx('Showing $group. Choose episodes', '当前为 $group，点击选择剧集'), onTap: () => choose(c, 'Episodes', [for (final (g, _) in groups) (g, null)], group, (v) => setState(() => group = v))),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (t.isMovie)
              Padding(padding: const EdgeInsets.only(top: 8), child: _cast(f))
            else
              for (final e in shown) _phoneRow(e),
            if (!out) _soon,
            if (t.similar.isNotEmpty) ...[
              const SizedBox(height: 28),
              h2('More Like This'),
              const SizedBox(height: 14),
              Cells(target: 108, min: 3, gap: 12, rowGap: 18, items: t.similar.length, cell: (i, w) => Poster(t.similar[i], w: w, h: w * 1.48, fs: 14)),
            ],
          ],
        )),
      ),
    ],
  );

  Widget _phoneRow(Episode e) {
    final (w, note) = _status(e);
    final on = w != null && !w.done;
    return Tap(
      r: 10,
      label: tx('Episode ${e.inSeason}, ${e.name}, $note', '第 ${e.inSeason} 集，${e.name}，$note'),
      onTap: () => openPlayer(context, widget.k, e.n),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(
          children: [
            frame(Art(widget.k, still: e.still), 64, w: 112, r: 10),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  T('${e.inSeason}. ${e.name}', w: 600, h: 1.3),
                  const SizedBox(height: 3),
                  T(note, z: 13, c: mute),
                  if (on) Padding(padding: const EdgeInsets.only(top: 7), child: bar(w.p, o: .28)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
