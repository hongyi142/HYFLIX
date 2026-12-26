import 'dart:math' as math;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart' hide Title;
import 'package:flutter/services.dart' show LengthLimitingTextInputFormatter;
import '../api.dart';
import '../data.dart';
import '../shell.dart';
import '../state.dart';
import '../ui.dart';

String gb(double m) => m >= 1000 ? '${(m / 1000).toStringAsFixed(1)} GB' : '${m.round()} MB';

/// Space used so far, counting unfinished downloads by how far they are.
double usedMb() => app.dl.items.fold(0, (n, x) => n + x.mb * x.p / 100);

enum _V { home, list, hist, down, show, folder }

/// What a card needs, whichever shelf it came from.
class _Card {
  _Card(this.id, this.title, this.sub, this.art, this.open, {this.progress, this.dl = const [], this.bad = false, this.still});
  final Object id;
  final String title, sub, art;
  final String? still;
  final VoidCallback open;
  final double? progress;

  /// Unfinished downloads this card can pause or resume.
  final List<Download> dl;
  final bool bad;
}

class Library extends StatefulWidget {
  const Library({super.key});
  @override
  State<Library> createState() => _LibraryState();
}

class _LibraryState extends State<Library> {
  _V v = _V.home;
  String k = '', type = 'All';
  bool edit = false, rows = false;
  final sel = <Object>{};

  /// Days from today, chosen in the week above My List.
  int? day;

  /// Choosing a folder for the selected titles.
  bool filing = false;
  final _name = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (app.showDownloads.value > 0) v = _V.down;
    app.showDownloads.addListener(_toDownloads);
    app.stepBack[Section.library] = back;
    app.newFolder.addListener(_toNewFolder);
    // Asked for before this page was there.
    WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _toNewFolder() : null);
  }

  @override
  void dispose() {
    _name.dispose();
    app.newFolder.removeListener(_toNewFolder);
    app.showDownloads.removeListener(_toDownloads);
    app.stepBack.remove(Section.library);
    super.dispose();
  }

  void _toDownloads() => to(_V.down);

  void _toNewFolder() {
    final x = app.newFolder.value;
    if (x == null) return;
    app.newFolder.value = null;
    _editFolder('', [x]);
  }

  void to(_V n, [String key = '']) {
    setState(() {
      v = n;
      k = key;
      edit = false;
      filing = false;
      type = 'All';
      day = null;
      sel.clear();
    });
    app.update(() => app.hideTabs = false);
    // A title saved from a shelf hasn't told its dates yet.
    if (n == _V.list) api.need();
  }

  bool back() {
    if (filing) {
      setState(() => filing = false);
      return true;
    }
    if (edit) {
      v == _V.folder ? _leaveFolder() : toggleEdit();
      return true;
    }
    if (v == _V.home) return false;
    to(v == _V.show ? _V.down : v == _V.folder ? _V.list : _V.home);
    return true;
  }

  void toggleEdit() {
    setState(() {
      edit = !edit;
      filing = false;
      sel.clear();
    });
    app.toast.value = null;
    app.update(() => app.hideTabs = edit);
  }

  // ---------- Folders

  /// Opens the page where a folder gets its name and titles. Without an [id] it makes a new one, starting with [keys].
  void _editFolder(String id, Iterable<String> keys) {
    final pre = {...keys};
    to(_V.folder, id);
    setState(() {
      edit = true;
      _name.text = app.folder(id)?.name ?? '';
      sel.addAll(pre);
    });
    app.toast.value = null;
    app.update(() => app.hideTabs = true);
  }

  /// Without keeping what was changed.
  void _leaveFolder() => k.isEmpty ? to(_V.list) : to(_V.folder, k);

  void _saveFolder() {
    final name = _name.text.trim();
    to(_V.folder, app.putFolder(k.isEmpty ? null : k, name.isEmpty ? tr('New folder') : name, [for (final x in app.list) if (sel.contains(x)) x]));
  }

  void _dropFolder() {
    final d = app.folder(k);
    to(_V.list);
    if (d == null) return;
    app.dropFolder(d.id);
    app.say(tx('Deleted ${d.name}', '已删除 ${d.name}'), () => app.putFolder(d.id, d.name, d.keys));
  }

  void _file(Folder d) {
    final keys = [for (final x in app.list) if (sel.contains(x)) x];
    toggleEdit();
    app.addToFolder(d, keys);
  }

  void remove() {
    final n = sel.length;
    if (n == 0) return;
    (List<(int, X)>, List<X>) split<X>(List<X> l, Object Function(X) id) => ([for (final (i, x) in l.indexed) if (sel.contains(id(x))) (i, x)], [for (final x in l) if (!sel.contains(id(x))) x]);
    List<X> mend<X>(List<X> l, List<(int, X)> gone) {
      final r = [...l];
      for (final (i, x) in gone) {
        r.insert(i.clamp(0, r.length), x);
      }
      return r;
    }

    switch (v) {
      case _V.list:
        final (gone, keep) = split(app.list, (x) => x);
        app.update(() => app.list = keep);
        // Something may have been added again meanwhile.
        app.say(tx('Removed $n from My List', '已从我的片单移除 $n 项'), () => app.update(() => app.list = mend(app.list, gone.where((g) => !app.list.contains(g.$2)).toList())));
      case _V.hist:
        final (gone, keep) = split(app.hist, (x) => x);
        app.update(() => app.hist = keep);
        app.say(keep.isEmpty ? 'History cleared' : tx('Removed $n from History', '已从观看记录移除 $n 项'), () => app.update(() => app.hist = mend(app.hist, gone.where((g) => app.watched(g.$2.k, g.$2.ep) == null).toList())));
      default:
        final (gone, keep) = split(app.dl.items, (x) => v == _V.down ? x.k : x);
        app.dl.remove([for (final (_, x) in gone) x]);
        app.say(tx('Deleted $n ${n == 1 ? 'download' : 'downloads'}', '已删除 $n 个下载'), () => app.dl.restore(gone.where((g) => app.dl.of(g.$2.k, g.$2.ep) == null).toList()));
        if (v == _V.show && !keep.any((x) => x.k == k)) v = _V.down;
    }
    setState(() {
      edit = false;
      sel.clear();
    });
    app.update(() => app.hideTabs = false);
  }

  // ---------- Cards

  static String _say(Download d) => switch (d.st) {
    Dl.downloading => d.note.isNotEmpty ? tr(d.note) : d.mb == 0 ? tr('Starting') : tx('${gb(d.mb * d.p / 100)} of ${gb(d.mb)}', '${gb(d.mb * d.p / 100)} / ${gb(d.mb)}'),
    Dl.waiting => tr('Next in line'),
    Dl.paused => tx('Paused at ${d.p.round()}%', '已暂停，${d.p.round()}%'),
    Dl.failed => tr(d.note.isEmpty ? 'Stopped. Try again.' : d.note),
    Dl.checking => tr('Checking the file is complete'),
    Dl.ready => gb(d.mb),
  };

  /// Saved, but not in a folder yet.
  Iterable<String> get _loose => app.list.where((x) => !app.inAnyFolder(x));

  List<_Card> get list => _titles(_loose.where((x) => type == 'All' || titleOf(x).section == type));

  List<_Card> _titles(Iterable<String> keys) => [
    for (final x in keys)
      _Card(x, titleOf(x).name, _coming(titleOf(x)) ?? facts([if (titleOf(x).isMovie) tr('Movie'), titleOf(x).length]), x, () => openTitle(context, x)),
  ];

  /// "New Friday", or null for what has no date ahead.
  static String? _coming(Title t) {
    final s = nextUp(t);
    return s == null ? null : _starts(t, s) ? tx('Season ${s.season} starts ${dayOf(s.date)}', '第 ${s.season} 季${dayOf(s.date)}开播') : tx('New ${dayOf(s.date)}', '${dayOf(s.date)}更新');
  }

  static bool _starts(Title t, Spot s) => s.n == 1 && s.season > 1;

  List<_Card> get hist => [
    for (final w in app.hist)
      _Card(
        w,
        titleOf(w.k).name,
        [if (w.ep > 0) epLong(w.k, w.ep), w.done ? tx('watched ${w.when}', '${tr(w.when)}看完') : tr(w.when)].join(tx(', ', '，')).replaceFirstMapped(RegExp('^.'), (m) => m[0]!.toUpperCase()),
        w.k,
        () => openPlayer(context, w.k, w.ep),
        progress: w.done ? null : w.p,
      ),
  ];

  List<_Card> get down {
    final keys = {for (final d in app.dl.items) d.k};
    return [
      for (final key in keys)
        () {
          final all = app.dl.items.where((d) => d.k == key).toList(), ready = all.where((d) => d.st == Dl.ready).toList(), wait = all.where((d) => d.st != Dl.ready).toList();
          final a = [Dl.downloading, Dl.checking, Dl.failed, Dl.waiting, Dl.paused].map((s) => wait.where((d) => d.st == s).firstOrNull).nonNulls.firstOrNull;
          final show = all.first.ep > 0, size = gb(ready.fold(0, (n, d) => n + d.mb));
          final low = a == null ? '' : _say(a);
          final line = a == null
              ? facts([show ? episodes(ready.length) : tr('Movie'), size])
              : ready.isNotEmpty && a.active
              ? tx('${ready.length} ready, ${wait.length} downloading', '${ready.length} 个已完成，${wait.length} 个下载中')
              : a.ep > 0
              ? tx('${epLong(key, a.ep)}${a.st == Dl.failed ? ' ' : ', '}${low[0].toLowerCase()}${low.substring(1)}', '${epLong(key, a.ep)}，$low')
              : low;
          return _Card(key, titleOf(key).name, line, key, show ? () => to(_V.show, key) : (a == null ? () => openPlayer(context, key, 0) : () => openTitle(context, key)), dl: wait, bad: a?.st == Dl.failed);
        }(),
    ];
  }

  List<_Card> get eps => [
    for (final d in app.dl.items)
      if (d.k == k)
        () {
          final e = episodesOf(k).elementAtOrNull(d.ep - 1);
          return _Card(d, e == null ? epLong(k, d.ep) : '${e.inSeason}. ${e.name}', _say(d), k, still: e?.still, d.st == Dl.ready ? () => openPlayer(context, k, d.ep) : () => app.dl.press([d]), dl: d.st == Dl.ready ? const [] : [d], bad: d.st == Dl.failed);
        }(),
  ];

  // ---------- Pieces

  Widget _mark(bool on) => Container(
    width: 30,
    height: 30,
    alignment: Alignment.center,
    decoration: BoxDecoration(shape: BoxShape.circle, color: on ? white : const Color(0x59000000), border: on ? null : Border.all(color: white, width: 2)),
    child: on ? const Ic('tick', size: 19, stroke: 2.8, color: ink) : null,
  );

  Widget _pill(_Card c, {bool words = true, bool over = true}) {
    final a = [Dl.downloading, Dl.checking, Dl.failed, Dl.waiting, Dl.paused].map((s) => c.dl.where((d) => d.st == s).firstOrNull).nonNulls.first;
    final (icon, text, name) = switch (a.st) {
      Dl.downloading => ('pause', '${a.p.round()}%', 'Pause'),
      Dl.waiting => ('pause', 'Next', 'Pause'),
      Dl.paused => ('play', 'Resume', 'Resume'),
      Dl.failed => ('redo', 'Try again', 'Try again'),
      _ => ('tick', 'Checking', 'Checking'),
    };
    return Tap(
      label: '${tr(name)}, ${c.title}',
      onTap: () => app.dl.press(c.dl),
      child: Container(
        height: 44,
        padding: EdgeInsets.fromLTRB(6, 0, words ? 15 : 6, 0),
        decoration: BoxDecoration(color: over ? const Color(0xeb14151a) : wash(words ? .1 : 0), borderRadius: BorderRadius.circular(22)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox.square(
              dimension: 32,
              child: CustomPaint(
                painter: _Dial(a.p / 100),
                child: Center(child: Ic(icon, size: 14, stroke: 2.5)),
              ),
            ),
            if (words) ...[const SizedBox(width: 8), T(text, z: 14, w: 600)],
          ],
        ),
      ),
    );
  }

  Widget _card(_Card c, double w, double h, double fs, {bool picking = false}) {
    final on = sel.contains(c.id);
    return SizedBox(
      width: w,
      child: Stack(
        children: [
          Tap(
            r: 14,
            lift: !picking,
            ringH: h,
            on: picking ? on : null,
            label: '${picking ? tx('Select ', '选择 ') : ''}${c.title}, ${c.sub}',
            onTap: picking ? () => setState(() => on ? sel.remove(c.id) : sel.add(c.id)) : c.open,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _art(c, w, h, picking, on),
                const SizedBox(height: 10),
                T(c.title, z: fs, w: 600, lines: 1, h: 1.3),
                const SizedBox(height: 2),
                T(c.sub, z: fs > 15 ? 14 : 13, c: c.bad ? errorText : mute, h: 1.4, lines: 2),
              ],
            ),
          ),
          if (c.dl.isNotEmpty && !picking) Positioned(right: 10, top: h - 54, child: _pill(c)),
          if (picking) Positioned(right: 10, top: 10, child: IgnorePointer(child: _mark(on))),
        ],
      ),
    );
  }

  Widget _art(_Card c, double w, double h, bool picking, bool on) => Container(
    foregroundDecoration: BoxDecoration(borderRadius: BorderRadius.circular(17), border: Border.all(width: 3, color: wash(picking && on ? 1 : 0), strokeAlign: BorderSide.strokeAlignOutside)),
    child: frame(
      Stack(
        fit: StackFit.expand,
        children: [
          Art(c.art, still: c.still, tall: h > w),
          if (c.progress != null) ...progressOver(c.progress!),
          if (picking && !on) const ColoredBox(color: Color(0x73000000)),
        ],
      ),
      h,
      w: w,
    ),
  );

  Widget _row(_Card c, Fit f) {
    final p = f.phone, on = sel.contains(c.id);
    return Padding(
      padding: EdgeInsets.only(bottom: p ? 14 : 16),
      child: Row(
        children: [
          Expanded(
            child: Tap(
              r: 14,
              on: edit ? on : null,
              label: '${edit ? tx('Select ', '选择 ') : ''}${c.title}, ${c.sub}',
              onTap: edit ? () => setState(() => on ? sel.remove(c.id) : sel.add(c.id)) : c.open,
              child: Row(
                children: [
                  _art(c, p ? 128 : 192, p ? 72 : 108, edit, on),
                  SizedBox(width: p ? 14 : 22),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [T(c.title, z: p ? 16 : 20, w: 600, h: 1.3), SizedBox(height: p ? 2 : 4), T(c.sub, z: p ? 13 : 15, c: c.bad ? errorText : mute, h: 1.4)],
                    ),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(width: p ? 10 : 20),
          if (edit) IgnorePointer(child: _mark(on)) else if (c.dl.isNotEmpty) _pill(c, words: !p, over: false),
        ],
      ),
    );
  }

  Widget _empty(Fit f, String icon, String t, String s, String b) => Padding(
    padding: EdgeInsets.symmetric(vertical: f.phone ? 90 : 130, horizontal: 24),
    child: Column(
      children: [
        Opacity(opacity: .75, child: Ic(icon, size: 44, stroke: 1.5)),
        const SizedBox(height: 18),
        T(t, z: f.phone ? 26 : 32, w: 700, ls: -.02, a: TextAlign.center),
        const SizedBox(height: 10),
        ConstrainedBox(constraints: const BoxConstraints(maxWidth: 380), child: T(s, z: 16, w: 400, c: const Color(0xffc9cad1), h: 1.5, a: TextAlign.center)),
        const SizedBox(height: 26),
        Btn(b, look: Look.white, onTap: () => goTo(context, Section.home)),
      ],
    ),
  );

  // ---------- Pages

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([app, app.dl]),
    builder: (context, _) {
      final f = Fit(context);
      var cards = switch (v) { _V.list => list, _V.hist => hist, _V.down => down, _V.show => eps, _V.folder => _titles(edit ? app.list : app.inFolder(app.folder(k) ?? const Folder('', '', [], 0))), _ => <_Card>[] };
      // The last downloaded episode can be removed elsewhere.
      if (v == _V.show && cards.isEmpty) v = _V.down;
      // So can a folder, on another device.
      if (v == _V.folder && !edit && app.folder(k) == null) {
        v = _V.list;
        cards = list;
      }
      return Stack(
        fit: StackFit.expand,
        children: [
          if (v == _V.show)
            _show(f, cards)
          else ...[
            SingleChildScrollView(
              key: ValueKey((v, k, v == _V.folder && edit)),
              padding: EdgeInsets.only(top: f.desk ? 108 : f.top + 8, bottom: f.desk ? 72 : 130 + f.pads.bottom),
              child: v == _V.home ? _home(f) : v == _V.folder ? _folder(f, cards) : _page(f, cards),
            ),
            Align(alignment: Alignment.topCenter, child: SizedBox(height: f.desk ? 108 : f.top + 14, child: Scrim([(0, bg), (.55, bg), (1, shade(0))], down: true))),
          ],
          if (edit) _editBar(f, cards),
        ],
      );
    },
  );

  Widget _home(Fit f) {
    final any = app.list.isNotEmpty || app.hist.isNotEmpty || app.dl.items.isNotEmpty, p = f.phone;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(padding: EdgeInsets.symmetric(horizontal: f.x), child: h1('Library', f.pick(30, 38, 36))),
        if (!any) _empty(f, 'plus', 'Your library starts here', kIsWeb ? 'Movies and shows you save or watch will appear here.' : 'Movies and shows you save, download or watch will appear here.', 'Find something to watch'),
        if (app.dl.items.isNotEmpty) Shelf('Downloads', mt: p ? 14 : 20, onTitle: () => to(_V.down), [for (final c in down) _card(c, p ? 250 : 340, p ? 141 : 191, p ? 15 : 16)]),
        if (app.list.isNotEmpty) Shelf('My List', mt: p ? 24 : 32, onTitle: () => to(_V.list), [for (final c in _titles(app.list)) _card(c, p ? 128 : 184, p ? 190 : 272, p ? 14 : 15)]),
        if (app.hist.isNotEmpty) Shelf(tx('History', '观看记录'), mt: p ? 24 : 36, onTitle: () => to(_V.hist), [for (final c in hist) _card(c, p ? 220 : 300, p ? 124 : 169, p ? 14 : 15)]),
      ],
    );
  }

  Widget _page(Fit f, List<_Card> cards) {
    final p = f.phone, name = switch (v) { _V.list => 'My List', _V.hist => tx('History', '观看记录'), _ => 'Downloads' };
    final has = switch (v) { _V.list => app.list.isNotEmpty, _V.hist => app.hist.isNotEmpty, _ => app.dl.items.isNotEmpty };
    final note = v == _V.down && has ? T([tx('${gb(usedMb())} used', '已用 ${gb(usedMb())}'), if (app.dl.free case final x?) tx('${gb(x)} free', '可用 ${gb(x)}')].join(tx(', ', '，')), c: mute) : null;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: f.x),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(alignment: Alignment.centerLeft, child: Transform.translate(offset: const Offset(-6, 0), child: backTo('Library', () => to(_V.home)))),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 60),
            child: Row(
              children: [
                Expanded(child: h1(name, f.pick(30, 38, 36))),
                if (!p && note != null) Padding(padding: const EdgeInsets.only(right: 20), child: note),
                if (has && (v != _V.list || _loose.isNotEmpty)) ...[
                  Round(rows ? 'tiles' : 'rows', rows ? 'View as grid' : 'View as list', () => setState(() => rows = !rows), look: Look.grey, s: 44),
                  const SizedBox(width: 8),
                  Btn(edit ? 'Done' : 'Edit', h: 44, onTap: toggleEdit),
                ],
              ],
            ),
          ),
          if (p && note != null) note,
          SizedBox(height: p ? 16 : 22),
          if (!has)
            v == _V.list
                ? _empty(f, 'plus', 'Your list is empty', 'Press My List on any movie or show and it’ll wait here for you.', 'Find something to watch')
                : v == _V.hist
                ? _empty(f, 'clock', 'Nothing watched yet', 'What you watch appears here, so you can pick up where you left off.', 'Find something to watch')
                : _empty(f, 'down', 'No downloads yet', 'Download a movie or episode to watch it without internet.', 'Find something to download')
          else ...[
            if (v == _V.list) ...[..._week(f), ..._folders(f)],
            if (v == _V.list && _loose.isNotEmpty)
              Padding(
                padding: EdgeInsets.only(bottom: p ? 16 : 22),
                child: Chips(
                  const ['All', 'Movies', 'Shows', 'Anime'],
                  (x) => x == type,
                  (x) => setState(() {
                    type = x;
                    sel.clear();
                  }),
                  gap: 6,
                ),
              ),
            if (cards.isEmpty)
              Padding(padding: const EdgeInsets.symmetric(vertical: 60), child: T(v == _V.list && _loose.isEmpty ? 'Everything you saved is in a folder.' : 'Nothing of this type in My List.', z: 17, c: mute, a: TextAlign.center))
            else if (rows)
              for (final c in cards) _row(c, f)
            else
              Cells(
                target: switch (v) { _V.list => f.pick(108, 207, 160), _V.hist => f.pick(168, 321, 240), _ => f.pick(350, 433, 340) },
                min: switch (v) { _V.list => 3, _V.hist => 2, _ => 1 },
                gap: f.pick(12, 24, 20),
                rowGap: p ? 20 : 32,
                items: cards.length,
                cell: (i, w) => _card(cards[i], w, v == _V.list ? w * 1.5 : w * .5625, p && v != _V.down ? 14 : 16, picking: edit),
              ),
          ],
        ],
      ),
    );
  }

  /// The next seven days of everything in My List, then what comes back later. Nothing when no dates are known.
  List<Widget> _week(Fit f) {
    final p = f.phone, days = [for (var i = 0; i < 7; i++) airingOn(app.list, i)], first = days.indexWhere((d) => d.isNotEmpty);
    final later = [
      for (final k in app.list)
        if (nextUp(titleOf(k)) case final s? when daysTo(s.date) > 6) (titleOf(k), s),
    ]..sort((a, b) => a.$2.date.compareTo(b.$2.date));
    if (first < 0 && later.isEmpty) return const [];
    final on = day ?? first, now = DateTime.now(), swipe = f.w < 1000;
    final w = swipe ? (p ? 112.0 : 132.0) : (f.w - 2 * f.x - 60) / 7;
    Widget cell(int i) => _Day(DateTime(now.year, now.month, now.day + i), days[i], room: w - 20, today: i == 0, on: i == on, () => setState(() => day = i));
    return [
      // Editing is about the titles below.
      ExcludeFocus(
        excluding: edit,
        child: IgnorePointer(
          ignoring: edit,
          child: AnimatedOpacity(
            opacity: edit ? .35 : 1,
            duration: ms(context, 200),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                h2('New Episodes', f.pick(20, 26, 24)),
                SizedBox(height: p ? 10 : 14),
                if (first >= 0) ...[
                  if (swipe)
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      clipBehavior: Clip.none,
                      child: IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 6, children: [for (var i = 0; i < 7; i++) SizedBox(width: w, child: cell(i))])),
                    )
                  else
                    IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 10, children: [for (var i = 0; i < 7; i++) Expanded(child: cell(i))])),
                  const SizedBox(height: 16),
                  AnimatedSwitcher(
                    duration: ms(context, 200),
                    layoutBuilder: (now, _) => Align(alignment: Alignment.topLeft, child: now),
                    child: Wrap(
                      key: ValueKey(on),
                      spacing: 32,
                      runSpacing: 12,
                      children: [
                        if (days[on].isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 25), child: T('No new episodes on this day.', z: 16, c: mute)),
                        for (final (t, l) in days[on]) _airing(t, l, p),
                      ],
                    ),
                  ),
                ],
                if (later.isNotEmpty) ...[
                  if (first >= 0) Padding(padding: const EdgeInsets.only(top: 18, bottom: 8), child: SizedBox(height: 1, child: ColoredBox(color: wash(.12)))),
                  // shortcut: the six soonest, the rest still show their date on their own card.
                  Wrap(
                    spacing: 28,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const T('Later', c: mute),
                      for (final (t, s) in later.take(6))
                        Tap(
                          label: '${t.name}, ${_coming(t)}',
                          onTap: () => openTitle(context, t.k),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 44),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              spacing: 8,
                              children: [Flexible(child: T(t.name, raw: true, w: 600, lines: 1)), T(_starts(t, s) ? facts([tx('Season ${s.season}', '第 ${s.season} 季'), dayOf(s.date)]) : dayOf(s.date), raw: true, c: mute)],
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
                SizedBox(height: p ? 28 : 40),
              ],
            ),
          ),
        ),
      ),
    ];
  }

  /// The folders, and the line above everything that is saved.
  List<Widget> _folders(Fit f) {
    final p = f.phone, fs = f.pick(20.0, 26.0, 24.0), make = Btn('New folder', icon: 'plus', h: 44, onTap: () => _editFolder('', const []));
    Widget head(String t, [Widget? end]) => ConstrainedBox(constraints: const BoxConstraints(minHeight: 44), child: Row(children: [Expanded(child: h2(t, fs)), if (!edit) ?end]));
    return [
      if (app.folders.isNotEmpty && !edit) ...[
        head('Folders', make),
        const SizedBox(height: 14),
        Cells(target: f.pick(168, 270, 220), gap: f.pick(12, 24, 20), rowGap: p ? 18 : 26, items: app.folders.length, cell: (i, w) => _folderCard(app.folders[i], w, p)),
        SizedBox(height: p ? 28 : 40),
      ],
      head('Saved', app.folders.isEmpty ? make : null),
      const SizedBox(height: 12),
    ];
  }

  Widget _folderCard(Folder d, double w, bool p) {
    final keys = app.inFolder(d), count = _count(keys.length);
    return Tap(
      r: 14,
      lift: true,
      ringH: w * .6,
      label: '${d.name}, $count',
      onTap: () => to(_V.folder, d.id),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          frame(
            keys.isEmpty
                ? const ColoredBox(color: Color(0xff1b1c22), child: Center(child: Ic('folder', size: 34, stroke: 1.5, color: mute)))
                : Row(spacing: 2, children: [for (final x in keys.take(3)) Expanded(child: Art(x, tall: keys.length > 1))]),
            w * .6,
            w: w,
          ),
          const SizedBox(height: 10),
          T(d.name, raw: true, z: p ? 14 : 16, w: 600, lines: 1, h: 1.3),
          const SizedBox(height: 2),
          T(count, raw: true, z: p ? 13 : 14, c: mute),
        ],
      ),
    );
  }

  static String _count(int n) => tx('$n ${n == 1 ? 'title' : 'titles'}', '$n 部');

  /// One folder. While editing, all of My List is there to choose from.
  Widget _folder(Fit f, List<_Card> cards) {
    final p = f.phone, d = app.folder(k);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: f.x),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(alignment: Alignment.centerLeft, child: Transform.translate(offset: const Offset(-6, 0), child: backTo('My List', () => to(_V.list)))),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 60),
            child: Row(
              children: [
                Expanded(
                  child: edit
                      ? Align(
                          alignment: Alignment.centerLeft,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 480),
                            child: Field(null, name: 'Folder name', hint: k.isEmpty ? 'New folder' : 'Folder name', ctrl: _name, focus: k.isEmpty, fs: p ? 18 : 22, w: 600, formats: [LengthLimitingTextInputFormatter(40)], onSubmit: (_) => _saveFolder()),
                          ),
                        )
                      : Semantics(header: true, child: T(d?.name ?? '', raw: true, z: f.pick(30, 38, 36), w: 700, ls: -.025, h: 1.08, lines: 2)),
                ),
                const SizedBox(width: 12),
                if (edit) ...[
                  Btn('Cancel', h: 44, px: p ? 14 : null, onTap: _leaveFolder),
                  const SizedBox(width: 8),
                  Btn('Done', h: 44, px: p ? 14 : null, look: Look.white, onTap: _saveFolder),
                ] else
                  Btn('Edit', h: 44, label: 'Edit folder', onTap: () => _editFolder(k, app.inFolder(d!))),
              ],
            ),
          ),
          const SizedBox(height: 6),
          T(edit ? 'Choose what goes in it' : _count(cards.length), c: mute),
          SizedBox(height: p ? 16 : 22),
          if (cards.isEmpty)
            Padding(padding: const EdgeInsets.symmetric(vertical: 60), child: T(edit ? 'Your list is empty' : 'Nothing in this folder yet. Press Edit to choose titles.', z: 17, c: mute, h: 1.5, a: TextAlign.center))
          else
            Cells(
              target: f.pick(108, 207, 160),
              min: 3,
              gap: f.pick(12, 24, 20),
              rowGap: p ? 20 : 32,
              items: cards.length,
              cell: (i, w) => _card(cards[i], w, w * 1.5, p ? 14 : 16, picking: edit),
            ),
        ],
      ),
    );
  }

  Widget _airing(Title t, List<Spot> l, bool p) => Tap(
    r: 12,
    label: '${t.name}, ${_when(t, l)}',
    onTap: () => openTitle(context, t.k),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        frame(Art(t.k), 72, w: 128, r: 10),
        const SizedBox(width: 14),
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: p ? 180 : 260),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [T(t.name, raw: true, z: 16, w: 600, lines: 1, h: 1.3), const SizedBox(height: 3), T(_when(t, l), raw: true, z: 14, c: mute, h: 1.4, lines: 2)],
          ),
        ),
      ],
    ),
  );

  static String _when(Title t, List<Spot> l) => facts([l.length == 1 ? spotName(t, l.first) : tx('${l.length} new episodes', '${l.length} 集更新'), dayOf(l.first.date)]);

  /// A downloaded show, full screen.
  Widget _show(Fit f, List<_Card> cards) {
    final p = f.phone, t = titleOf(k), ready = app.dl.items.where((d) => d.k == k && d.st == Dl.ready).toList();
    final w = app.resume(k), at0 = w != null && ready.any((d) => d.ep == w.ep) ? w.ep : ready.firstOrNull?.ep;
    final play = at0 == null ? null : Btn(tx('${w?.ep == at0 ? 'Resume' : 'Play'} ${epShort(k, at0)}', '${w?.ep == at0 ? '续播' : '播放'}${epShort(k, at0)}'), icon: 'play', look: Look.white, px: p ? 16 : 27, onTap: () => openPlayer(context, k, at0));
    final more = Btn('More episodes', look: Look.glass, px: p ? 16 : null, onTap: () => openTitle(context, k));
    final meta = tx('${episodes(ready.length)} ready, ${gb(ready.fold(0, (n, d) => n + d.mb))}', '${ready.length} 集可观看，${gb(ready.fold(0, (n, d) => n + d.mb))}');
    final heroH = f.size.height.clamp(p ? 700.0 : 640.0, 1100.0);
    return Stack(
      fit: StackFit.expand,
      children: [
        SingleChildScrollView(
          child: SizedBox(
            height: heroH,
            child: Stack(
              children: [
                Positioned(left: 0, right: 0, top: 0, height: p ? 520 : heroH - 54, child: Art(k, big: true)),
                if (!p) const Scrim([(0, Color(0xd605060a)), (.36, Color(0x8005060a)), (.62, Color(0x0005060a))], across: true),
                Positioned(left: 0, right: 0, top: 0, height: p ? 522 : heroH - 52, child: Scrim([(0, bg), (.03, bg), (.3, shade(.76)), (.58, shade(0))])),
                Positioned(
                  left: f.x,
                  right: f.x,
                  bottom: f.desk ? 26 : 100 + f.pads.bottom,
                  child: Column(
                    crossAxisAlignment: p ? CrossAxisAlignment.center : CrossAxisAlignment.start,
                    children: [
                      nameOf(t, p ? 36 : math.min(62, f.w / 20), a: p ? TextAlign.center : null),
                      SizedBox(height: p ? 8 : 14),
                      T(meta, z: p ? 15 : 17, w: 600, c: const Color(0xffececf0)),
                      SizedBox(height: p ? 16 : 24),
                      Row(spacing: 10, children: p ? [if (play != null) Expanded(child: play), Expanded(child: more)] : [?play, more]),
                      SizedBox(height: p ? 26 : 48),
                      Row(children: [Expanded(child: h2('Episodes', p ? 20 : 22)), Btn(edit ? 'Done' : 'Edit', h: 44, onTap: toggleEdit)]),
                      SizedBox(
                        width: double.infinity,
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          clipBehavior: Clip.none,
                          padding: const EdgeInsets.only(top: 10, bottom: 6),
                          child: Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: p ? 12 : 18, children: [for (final c in cards) _card(c, p ? 250 : 300, p ? 141 : 169, p ? 15 : 16, picking: edit)]),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        if (f.desk) Align(alignment: Alignment.topCenter, child: SizedBox(height: 128, child: Scrim([(0, shade(.8)), (1, shade(0))], down: true))),
        Positioned(left: f.x - 6, top: f.desk ? 108 : f.top + 4, child: backTo('Downloads', () => to(_V.down))),
      ],
    );
  }

  /// The bar while choosing a folder.
  List<Widget> _where(Fit f) => [
    Flexible(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          spacing: 8,
          children: [
            const T('Add to folder', w: 600),
            const SizedBox(width: 2),
            for (final d in app.folders) Btn(d.name, h: 44, onTap: () => _file(d)),
            Btn('New folder', icon: 'plus', h: 44, onTap: () => _editFolder('', sel.cast<String>())),
          ],
        ),
      ),
    ),
    Btn('', icon: 'x', label: 'Back', h: 44, onTap: () => setState(() => filing = false)),
  ];

  Widget _editBar(Fit f, List<_Card> cards) {
    final n = sel.length, all = n > 0 && n == cards.length;
    return Positioned(
      left: 12,
      right: 12,
      bottom: f.desk ? 32 : 20 + f.pads.bottom,
      child: Center(
        child: Glass(
          r: 28,
          heavy: true,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 6, 6, 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: f.phone ? 6 : 10,
              children: filing ? _where(f) : [
                Flexible(child: Semantics(liveRegion: true, child: T(n > 0 ? tx('$n selected', '已选择 $n 项') : v == _V.show ? 'Select episodes' : 'Select titles', w: 600, lines: 1))),
                Btn(
                  all ? 'Select none' : 'Select all',
                  h: 44,
                  px: f.phone ? 14 : 18,
                  onTap: () => setState(() {
                    sel.clear();
                    if (!all) sel.addAll(cards.map((c) => c.id));
                  }),
                ),
                if (v == _V.list) Btn('', icon: 'folder', label: 'Add to folder', h: 44, dim: n == 0, onTap: n == 0 ? null : () => app.folders.isEmpty ? _editFolder('', sel.cast<String>()) : setState(() => filing = true)),
                if (v == _V.folder) ...[if (k.isNotEmpty) Btn('Delete folder', h: 44, px: f.phone ? 14 : 18, onTap: _dropFolder)] else
                Btn(v == _V.hist && all ? 'Clear history' : v == _V.list || v == _V.hist ? 'Remove' : 'Delete', look: Look.white, h: 44, dim: n == 0, onTap: n == 0 ? null : remove),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Ring around the pause button that fills as the download does.
class _Dial extends CustomPainter {
  _Dial(this.p);
  final double p;
  @override
  void paint(Canvas c, Size s) {
    final r = (Offset.zero & s).deflate(1.5), k = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = wash(.28);
    c.drawArc(r, 0, math.pi * 2, false, k);
    c.drawArc(r, -math.pi / 2, math.pi * 2 * p, false, k..color = white);
  }

  @override
  bool shouldRepaint(_Dial o) => o.p != p;
}

/// One day of the week: its date, and the posters of what is new.
class _Day extends StatelessWidget {
  const _Day(this.date, this.items, this.onTap, {required this.room, required this.today, required this.on});
  final DateTime date;

  /// How wide the pictures can be.
  final double room;
  final List<(Title, List<Spot>)> items;
  final VoidCallback onTap;
  final bool today, on;

  /// The posters of a day with several titles, as one picture. Two stand side by side, three are one beside two, more make a square.
  Widget _collage() {
    Widget art(int i) => Expanded(child: Art(items[i].$1.k, tall: true));
    Widget pair(Widget a, Widget b) => Expanded(child: Column(spacing: 2, children: [a, b]));
    final more = items.length - 4;
    final last = more < 1
        ? null
        : Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [Art(items[3].$1.k, tall: true), const ColoredBox(color: Color(0x99000000)), Center(child: T('+${more + 1}', raw: true, z: 18, w: 700))],
            ),
          );
    return Row(
      spacing: 2,
      children: switch (items.length) {
        2 => [art(0), art(1)],
        3 => [art(0), pair(art(1), art(2))],
        _ => [pair(art(0), art(2)), pair(art(1), last ?? art(3))],
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final name = today ? tr('Today') : dayShort(date), lead = items.firstOrNull, h = math.min(128, room) * 1.5;
    return Tap(
      r: 16,
      on: on,
      label: facts(['$name ${date.day}', if (lead == null) tr('No new episodes on this day.') else for (final (t, _) in items) t.name]),
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 150),
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
        decoration: BoxDecoration(color: wash(on ? .12 : 0), borderRadius: BorderRadius.circular(16)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            T(name, raw: true, z: 14, w: 600, c: today || on ? white : mute),
            T('${date.day}', raw: true, z: 24, w: 700, ls: -.02, h: 1.2, c: lead == null && !on ? mute : white),
            if (lead != null) ...[
              const SizedBox(height: 10),
              items.length == 1 ? frame(Art(lead.$1.k, tall: true), h, w: h / 1.5, r: 10) : frame(_collage(), h, w: math.min(room, h), r: 10),
              const SizedBox(height: 8),
              T(
                items.length > 1 ? tx('${items.length} shows', '${items.length} 部更新') : lead.$2.length > 1 ? episodes(lead.$2.length) : spotName(lead.$1, lead.$2.first),
                raw: true,
                z: 13,
                c: on ? soft : mute,
                lines: 1,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
