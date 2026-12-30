import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart' hide Title;
import '../data.dart';
import '../load.dart';
import '../shell.dart';
import '../source.dart';
import '../state.dart';
import '../ui.dart';
import '../fetch.dart' show isTorrent, wrongWith;
import 'choose.dart';
import 'episodes.dart';
import 'home.dart';
import 'party.dart';
import 'trailer.dart';

class TitlePage extends StatefulWidget {
  const TitlePage(this.k, {super.key});
  final String k;
  @override
  State<TitlePage> createState() => _TitlePageState();
}

class _TitlePageState extends State<TitlePage> {
  Title get t => titleOf(widget.k);

  /// Episodes by season, or in tens. Long runs and long seasons go in fifties, and more than ten of anything get a wider step first.
  List<Run> get parts {
    final eps = episodesOf(widget.k);
    if (t.seasons < 2) return _runs(eps, eps.length > 100 ? 50 : 10);
    return _widen([
      for (final s in {for (final e in eps) e.season})
        () {
          final own = eps.where((e) => e.season == s).toList();
          return Run(tx('Season $s', '第 $s 季'), own, own.length > 50 ? _runs(own, 50) : const [], season: true);
        }(),
    ]);
  }

  static List<Run> _runs(List<Episode> eps, int step) => _widen([
    for (var i = 0; i < eps.length; i += step)
      () {
        final some = eps.sublist(i, (i + step).clamp(0, eps.length));
        return Run(_span(some.first.inSeason, some.last.inSeason), some, const []);
      }(),
  ]);

  static List<Run> _widen(List<Run> all) => all.length <= 10
      ? all
      : [
          for (var i = 0; i < all.length; i += 10)
            () {
              final some = all.sublist(i, (i + 10).clamp(0, all.length)), a = some.first.eps.first, b = some.last.eps.last;
              if (some.length == 1) return some.first;
              final seasons = some.first.season, name = seasons ? _span(a.season, b.season) : _span(a.inSeason, b.inSeason);
              return Run(seasons ? tx('Seasons $name', '第 $name 季') : name, [for (final p in some) ...p.eps], some, season: seasons);
            }(),
        ];

  static String _span(int a, int b) => a == b ? '$a' : '$a–$b';

  /// An episode in the part being shown, and how many steps into the bar we are.
  int? _at;
  int _deep = 0;

  /// The part being shown, after the wider ones it is in.
  List<Run> get path {
    final n = _at ?? app.resume(widget.k)?.ep ?? 1, way = <Run>[];
    for (var level = parts; level.isNotEmpty; level = way.last.parts) {
      way.add(level.where((p) => p.eps.any((e) => e.n == n)).firstOrNull ?? level.first);
    }
    return way;
  }

  List<Episode> get shown => path.lastOrNull?.eps ?? const [];

  /// False for a series that is announced but not out.
  bool get out => t.isMovie || !t.full || episodesOf(widget.k).isNotEmpty;

  static const _soon = Padding(padding: EdgeInsets.symmetric(vertical: 20), child: T('No episodes are out yet.', z: 16, c: mute));

  /// The part under the picture needs the title's own page.
  Widget _load(Widget Function() done) => Load({'page': 'title', 'k': widget.k}, wait: const Waiting(hero: false), (_, _) => done());

  /// A movie starts at once. A show asks which episodes.
  Future<void> download() async {
    if (t.isMovie || episodesOf(widget.k).isEmpty) return _one(t.isMovie ? 0 : (app.resume(widget.k)?.ep ?? 1));
    final eps = await chooseEpisodes(context, widget.k);
    if (!mounted || eps == null || eps.isEmpty) return;
    eps.length == 1 ? await _one(eps.single) : _several(eps);
  }

  static void _seeDownloads() {
    app.showDownloads.value++;
    goTo(nav.currentContext!, Section.library);
  }

  /// Those with a video already start, then one page asks for the rest.
  void _several(List<int> eps) {
    void said(int n, int left) => app.say(
      [if (n > 0) tx('Downloading ${episodes(n)}', '正在下载 $n 集'), if (left > 0) tx('${episodes(left)} still ${left == 1 ? 'needs' : 'need'} a video', '还有 $left 集需要视频')].join(tx('. ', '，')),
      n > 0 ? _seeDownloads : null,
      'See downloads',
    );
    final need = <int>[];
    for (final ep in eps) {
      final src = app.videoFor(widget.k, ep);
      src != null && wrongWith(src) == null ? app.dl.add(widget.k, ep, src, app.parts[(widget.k, ep)]) : need.add(ep);
    }
    if (need.length < eps.length) said(eps.length - need.length, need.length);
    if (need.isEmpty) return;
    Navigator.of(context).push(pageRoute(ChooseDownload(widget.k, need.first, many: need.length, (src) {
      final got = isTorrent(src) ? need : [need.first];
      for (final ep in got) {
        app.dl.add(widget.k, ep, src);
      }
      said(got.length, need.length - got.length);
    }))).ignore();
  }

  /// Downloads still looking for a video. They go on after the page is left, so a second press must not start another.
  static final _finding = <(String, int)>{};

  Future<void> _one(int ep) async {
    final k = widget.k;
    final had = app.dl.of(k, ep) != null;
    final what = ep == 0 ? t.name : '${t.name} ${epShort(k, ep)}';
    void add(String src, [String? part]) {
      app.dl.add(k, ep, src, part);
      app.say(tx('Downloading $what', '正在下载 $what'), _seeDownloads, 'See downloads');
    }

    if (had) return app.say(tx('$what is already in Downloads', '$what 已在下载中'));
    final src = app.videoFor(k, ep);
    // What is already chosen for playing, unless it's a file on this device.
    if (src != null && wrongWith(src) == null) return add(src, app.parts[(k, ep)]);
    // Ask the built-in sources before asking the person for a link.
    app.say(tx('Finding $what. It will download by itself', '正在查找 $what，找到后会自动下载'));
    if (!_finding.add((k, ep))) return;
    final SourceHit? hit;
    try {
      hit = await findSource(t, ep);
    } finally {
      _finding.remove((k, ep));
    }
    if (hit != null && wrongWith(hit.src) == null) {
      app.found[(k, ep)] = hit.src;
      return add(hit.src, null);
    }
    // Only asks for a link while the title is what's on screen, never over something else.
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return app.say(tx('No video found for $what', '没有找到 $what 的视频'));
    app.toast.value = null;
    Navigator.of(context).push(pageRoute(ChooseDownload(k, ep, add))).ignore();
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

  bool get _have {
    final eps = episodesOf(widget.k);
    return t.isMovie ? app.dl.of(widget.k, 0) != null : eps.isNotEmpty && eps.every((e) => app.dl.of(widget.k, e.n) != null);
  }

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
              // Ends under the solid part of the shade. Ending with it leaves a thin line when the edge falls between two pixels.
              Positioned(left: 0, right: 0, top: 0, bottom: 2, child: Art(widget.k, pos: Alignment.center, big: true)),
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
                    const SizedBox(height: 14),
                    _made(),
                    const SizedBox(height: 24),
                    Row(
                      spacing: 12,
                      children: [
                        if (out) Btn(_play, icon: 'play', look: Look.white, px: 29, onTap: () => playTitle(context, widget.k)),
                        if (t.trailer.isNotEmpty) TrailerButton(t),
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
                          if (parts.length > 1 || parts.any((p) => p.parts.isNotEmpty)) Flexible(child: _bar()),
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
              ],
            )),
          ),
        ),
      ],
    );
  }

  /// Who made it and where, then who is in it. The lines are kept free until they're known, so nothing jumps.
  Widget _made() {
    final and = tx(', ', '、'), stars = t.cast.take(3).map((c) => c.$1).join(and);
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: t.full ? 22 : 50),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          Wrap(
            spacing: 24,
            runSpacing: 6,
            children: [
              for (final (a, b) in [(t.isMovie ? 'Director' : 'Created by', t.by.join(and)), ('Language', t.langs.map(tr).join(and)), ('Country', t.places.map(tr).join(and))])
                if (b.isNotEmpty) _fact(a, b),
            ],
          ),
          if (stars.isNotEmpty) _fact('Starring', t.cast.length > 3 ? tx('$stars and more', '$stars 等') : stars),
        ],
      ),
    );
  }

  Widget _fact(String a, String b) => Text.rich(
    TextSpan(children: [TextSpan(text: '${tr(a)}  ', style: ts(15, c: const Color(0xffc9cad1), h: 1.4)), TextSpan(text: b, style: ts(15, w: 600, c: const Color(0xffececf0), h: 1.4))]),
    maxLines: 2,
    overflow: TextOverflow.ellipsis,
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
                    if (t.trailer.isNotEmpty) ...[
                      Expanded(child: TrailerButton(t, small: true)),
                      // Four don't fit with words.
                      if (out && !kIsWeb) Round(_have ? 'tick' : 'down', _have ? 'In Downloads' : 'Download', download, look: Look.grey),
                      if (out) Round('people', 'Watch together', () => hostParty(context, widget.k), look: Look.grey),
                    ] else ...[
                      if (out && !kIsWeb) Expanded(child: Btn('Download', icon: _have ? 'tick' : 'down', fs: 14, px: 8, onTap: download)),
                      if (out) Expanded(child: Btn('Party', icon: 'people', fs: 14, px: 8, label: 'Watch together', onTap: () => hostParty(context, widget.k))),
                    ],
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
        child: _load(() {
          final all = parts, long = all.any((p) => p.parts.isNotEmpty);
          return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: h2(t.isMovie ? 'Cast' : 'Episodes')),
                if (!long && all.length > 1) _menu(all, path.first.name, (p) => setState(() => _at = p.eps.first.n)),
              ],
            ),
            if (long) Padding(padding: const EdgeInsets.only(top: 12), child: _bar()),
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
        );
        }),
      ),
    ],
  );

  Widget _bar() {
    final way = path, d = _deep.clamp(0, way.length - 1), now = way[d];
    // Inside a season its name stays in the bar.
    final season = way.take(d).where((p) => p.season).lastOrNull;
    return AnimatedSize(
      duration: ms(context, 280),
      curve: Curves.easeOutCubic,
      alignment: Alignment.centerLeft,
      child: AnimatedSwitcher(
        duration: ms(context, 220),
        layoutBuilder: (now, old) => Stack(
          alignment: Alignment.centerLeft,
          children: [
            // The one leaving fills the bar, so it can't hold it at the old width.
            for (final o in [...old, ?now])
              Positioned(
                key: o.key,
                left: o == now ? null : 0,
                right: o == now ? null : 0,
                child: IgnorePointer(ignoring: o != now, child: ExcludeSemantics(excluding: o != now, child: o)),
              ),
          ],
        ),
        child: Strip(
          d == 0 ? parts : way[d - 1].parts,
          now.name,
          (p) => setState(() {
            // The one already open keeps its place.
            if (p.name != now.name) _at = p.eps.first.n;
            _deep = p.parts.isEmpty ? d : d + 1;
          }),
          key: ValueKey(d),
          back: d == 0 ? null : () => setState(() => _deep = d - 1),
          inside: season?.name,
        ),
      ),
    );
  }

  Widget _menu(List<Run> all, String now, ValueChanged<Run> pick) => Builder(
    builder: (c) => Btn(now, trail: 'chev', h: 44, label: tx('Showing $now. Choose episodes', '当前为 $now，点击选择剧集'), onTap: () => choose(c, 'Episodes', [for (final p in all) (p.name, null)], now, (v) => pick(all.firstWhere((p) => p.name == v)))),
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

/// Some episodes in a row, and the smaller parts they split into.
class Run {
  const Run(this.name, this.eps, this.parts, {this.season = false});
  final String name;
  final List<Episode> eps;
  final List<Run> parts;
  final bool season;
  String get spoken => season ? name : tx('Episodes $name', '第 $name 集');
}

/// Choices in a row. The chosen one is always in view, also when the row has to scroll.
class Strip extends StatefulWidget {
  const Strip(this.all, this.now, this.pick, {super.key, this.back, this.inside});
  final List<Run> all;
  final String now;
  final ValueChanged<Run> pick;

  /// Goes back to the wider ranges.
  final VoidCallback? back;

  /// The season these are in, shown beside the arrow.
  final String? inside;
  @override
  State<Strip> createState() => _StripState();
}

class _StripState extends State<Strip> {
  final _keys = <String, GlobalKey>{};

  void _show() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final c = _keys[widget.now]?.currentContext;
    // Only this row: Scrollable.ensureVisible would move the page as well.
    if (c != null) Scrollable.of(c).position.ensureVisible(c.findRenderObject()!, alignment: .5).ignore();
  });

  @override
  void initState() {
    super.initState();
    _show();
  }

  @override
  void didUpdateWidget(Strip was) {
    super.didUpdateWidget(was);
    if (was.now != widget.now) _show();
  }

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(26),
    child: ColoredBox(
      color: wash(.08),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.back != null)
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Tap(
                label: tx('Back to all episodes', '返回全部剧集'),
                onTap: widget.back,
                child: Container(
                  height: 44,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(spacing: 6, children: [const Ic('back', size: 20), if (widget.inside != null) T(widget.inside!, raw: true, w: 600, c: soft)]),
                ),
              ),
            ),
          Flexible(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.all(4),
              child: Row(
                children: [
                  for (final p in widget.all)
                    KeyedSubtree(
                      key: _keys[p.name] ??= GlobalKey(),
                      child: Tap(
                        label: p.spoken,
                        on: p.name == widget.now,
                        onTap: () => widget.pick(p),
                        child: Container(height: 44, alignment: Alignment.center, padding: const EdgeInsets.symmetric(horizontal: 17), decoration: BoxDecoration(color: wash(p.name == widget.now ? .22 : 0), borderRadius: BorderRadius.circular(22)), child: T(p.name, raw: true, w: 600)),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
