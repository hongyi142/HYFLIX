import 'dart:math' as math;
import 'package:flutter/material.dart' hide Title;
import '../data.dart';
import '../remote.dart';
import '../state.dart';
import '../ui.dart';
import 'library.dart' show gb;
import 'title.dart' show Run, Strip;

/// Asks which episodes to download: from the right on wide screens, a sheet on phones.
Future<List<int>?> chooseEpisodes(BuildContext context, String k) {
  if (Fit(context).phone) {
    return showModalBottomSheet<List<int>>(
      context: context,
      backgroundColor: panel,
      showDragHandle: true,
      isScrollControlled: true,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(30))),
      builder: (c) => SizedBox(height: MediaQuery.sizeOf(c).height * .84, child: _Episodes(k)),
    );
  }
  return showGeneralDialog<List<int>>(
    context: context,
    barrierDismissible: true,
    barrierLabel: tr('Close'),
    barrierColor: shade(.6),
    transitionDuration: ms(context, 380),
    transitionBuilder: (_, a, _, child) => SlideTransition(position: Tween(begin: const Offset(1, 0), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: settle, reverseCurve: settle.flipped)), child: child),
    pageBuilder: (c, _, _) => Trap(
      child: Align(
        alignment: Alignment.centerRight,
        child: SafeArea(
          minimum: const EdgeInsets.all(14),
          child: SizedBox(width: 480, height: double.infinity, child: Material(color: panel, clipBehavior: Clip.antiAlias, borderRadius: BorderRadius.circular(30), child: _Episodes(k))),
        ),
      ),
    ),
  );
}

/// Seasons, and long ones in fifties.
List<Run> runsOf(String k) {
  final eps = episodesOf(k), seasons = {for (final e in eps) e.season};
  return [
    for (final s in seasons)
      ...() {
        final own = eps.where((e) => e.season == s).toList(), name = tx('Season $s', '第 $s 季');
        if (own.length <= 60) return [Run(name, own, const [], season: true)];
        return [
          for (var i = 0; i < own.length; i += 50)
            () {
              final some = own.sublist(i, math.min(i + 50, own.length)), span = '${some.first.inSeason}–${some.last.inSeason}';
              return Run(seasons.length > 1 ? tx('S$s, $span', '第 $s 季 $span') : span, some, const []);
            }(),
        ];
      }(),
  ];
}

class _Episodes extends StatefulWidget {
  const _Episodes(this.k);
  final String k;
  @override
  State<_Episodes> createState() => _EpisodesState();
}

class _EpisodesState extends State<_Episodes> {
  static const _row = 78.0;
  late final runs = runsOf(widget.k);
  final picked = <int>{};
  late int at;
  late final ScrollController list;

  bool _free(Episode e) => app.dl.of(widget.k, e.n) == null;

  /// The next [n] to watch that aren't downloaded yet.
  List<int> _next(int n) {
    final from = app.resume(widget.k)?.ep ?? 1;
    return [for (final e in episodesOf(widget.k).where((e) => e.n >= from && _free(e)).take(n)) e.n];
  }

  bool _same(List<int> l) => l.length == picked.length && picked.containsAll(l);

  @override
  void initState() {
    super.initState();
    picked.addAll(_next(1));
    final n = picked.firstOrNull ?? app.resume(widget.k)?.ep ?? 1;
    at = math.max(0, runs.indexWhere((r) => r.eps.any((e) => e.n == n)));
    list = ScrollController(initialScrollOffset: _spot(n));
  }

  @override
  void dispose() {
    list.dispose();
    super.dispose();
  }

  /// Leaves the row before it in view.
  double _spot(int n) => math.max(0, runs[at].eps.indexWhere((e) => e.n == n) - 1) * _row;

  void _go(int to, [int? n]) {
    setState(() => at = to);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && list.hasClients) list.jumpTo(math.min(n == null ? 0 : _spot(n), list.position.maxScrollExtent));
    });
  }

  void _pick(List<int> l) {
    final off = _same(l);
    setState(() {
      picked.clear();
      if (!off) picked.addAll(l);
    });
    if (off) return;
    final to = runs.indexWhere((r) => r.eps.any((e) => e.n == l.first));
    _go(to, l.first);
  }

  String _note(Episode e) {
    final d = app.dl.of(widget.k, e.n), w = app.watched(widget.k, e.n);
    return switch (d?.st) {
      Dl.ready => tr('Downloaded'),
      Dl.downloading => tx('Downloading ${d!.p.round()}%', '下载中 ${d.p.round()}%'),
      Dl.paused => tx('Paused at ${d!.p.round()}%', '已暂停，${d.p.round()}%'),
      Dl.failed => tr(d!.note.isEmpty ? 'Stopped. Try again.' : d.note),
      Dl.checking => tr('Checking the file is complete'),
      Dl.waiting => tr('Next in line'),
      null => w == null ? (e.minutes > 0 ? mins(e.minutes) : '') : w.done ? tr('Watched') : leftOf(w),
    };
  }

  Widget _episode(Episode e) {
    final d = app.dl.of(widget.k, e.n), on = picked.contains(e.n), note = _note(e);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Tap(
        r: 16,
        toggled: d == null ? on : null,
        label: tx('Episode ${e.inSeason}, ${e.name}, $note', '第 ${e.inSeason} 集，${e.name}，$note'),
        onTap: d != null ? null : () => setState(() => on ? picked.remove(e.n) : picked.add(e.n)),
        child: AnimatedContainer(
          duration: ms(context, 150),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: wash(on && d == null ? .1 : 0), borderRadius: BorderRadius.circular(16)),
          child: Row(
            children: [
              frame(Art(widget.k, still: e.still), 54, w: 96, r: 8),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 3,
                  children: [T('${e.inSeason}. ${e.name}', raw: true, z: 16, w: 600, lines: 1), if (note.isNotEmpty) T(note, raw: true, z: 14, c: mute, lines: 1)],
                ),
              ),
              const SizedBox(width: 14),
              SizedBox.square(
                dimension: 26,
                child: switch (d?.st) {
                  null => AnimatedContainer(
                    duration: ms(context, 150),
                    decoration: BoxDecoration(shape: BoxShape.circle, color: wash(on ? 1 : 0), border: Border.all(color: wash(on ? 1 : .4), width: 2)),
                    child: on ? const Center(child: Ic('check', size: 15, stroke: 3.2, color: ink)) : null,
                  ),
                  Dl.ready => const Center(child: Ic('check', size: 20, stroke: 2.6, color: mute)),
                  _ => Padding(padding: const EdgeInsets.all(2), child: CircularProgressIndicator(value: d!.p / 100, strokeWidth: 2.5, color: white, backgroundColor: wash(.2))),
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app.dl,
    builder: (context, _) {
      // Something can start downloading by itself meanwhile.
      picked.removeWhere((n) => app.dl.of(widget.k, n) != null);
      final f = Fit(context), low = f.size.height < 560, x = f.phone ? 20.0 : 24.0, run = runs[at];
      final five = _next(5), all = [for (final e in run.eps) if (_free(e)) e.n];
      final quick = <(String, List<int>)>[
        (tr('Next episode'), _next(1)),
        if (five.length > 1) (tx('Next ${five.length}', '接下来 ${five.length} 集'), five),
        (runs.length == 1 ? tr('All episodes') : run.season ? tr('Whole season') : tx('All of ${run.name}', '${run.name} 全部'), all),
      ].where((q) => q.$2.isNotEmpty).toList();
      final strip = runs.length > 1 ? Strip(runs, run.name, (r) => _go(runs.indexOf(r))) : null;
      final chips = Chips([for (final q in quick) q.$1], (v) => _same(quick.firstWhere((q) => q.$1 == v).$2), (v) => _pick(quick.firstWhere((q) => q.$1 == v).$2), px: 16);
      final n = picked.length, free = app.dl.free;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(x, f.phone ? 0 : low ? 10 : 20, 14, low ? 6 : 14),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [h2('Download', 24), if (!low) ...[const SizedBox(height: 2), T(titleOf(widget.k).name, raw: true, z: 15, c: mute, lines: 1)]],
                  ),
                ),
                Round('x', 'Close', () => Navigator.pop(context), look: Look.grey, s: 44),
              ],
            ),
          ),
          // A phone on its side only has room for one line.
          if (low)
            Padding(padding: EdgeInsets.symmetric(horizontal: x), child: Row(spacing: 8, children: [if (strip != null) Flexible(child: strip), Flexible(child: ClipRect(child: chips))]))
          else ...[
            if (strip != null) Padding(padding: EdgeInsets.fromLTRB(x, 0, x, 12), child: Align(alignment: Alignment.centerLeft, child: strip)),
            Chips(chips.items, chips.isOn, chips.onPick, px: 16, pad: EdgeInsets.symmetric(horizontal: x)),
          ],
          SizedBox(height: low ? 4 : 10),
          Expanded(
            child: ListView.builder(
              controller: list,
              // One row further, so a remote can reach it.
              cacheExtent: _row,
              padding: EdgeInsets.symmetric(horizontal: x - 12),
              itemExtent: _row,
              itemCount: run.eps.length,
              itemBuilder: (_, i) => _episode(run.eps[i]),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(x, low ? 6 : 8, x, (low ? 10 : 18) + (f.phone ? f.pads.bottom : 0)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!low)
                  SizedBox(
                    height: 44,
                    child: Row(
                      children: [
                        Expanded(child: T([if (n > 0) tx('$n selected', '已选 $n 集'), if (free != null) tx('${gb(free)} free', '可用 ${gb(free)}')].join(tx(', ', '，')), raw: true, z: 14, c: mute, lines: 1)),
                        if (n > 0) Btn('Clear', look: Look.bare, h: 44, px: 8, onTap: () => setState(picked.clear)),
                      ],
                    ),
                  ),
                Btn(
                  n == 0
                      ? 'Choose episodes'
                      : n == 1
                      ? tx('Download ${epShort(widget.k, picked.first)}', '下载${epShort(widget.k, picked.first)}')
                      : tx('Download ${episodes(n)}', '下载 $n 集'),
                  look: n == 0 ? Look.grey : Look.white,
                  dim: n == 0,
                  onTap: n == 0 ? null : () => Navigator.pop(context, picked.toList()..sort()),
                ),
              ],
            ),
          ),
        ],
      );
    },
  );
}
