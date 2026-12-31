import 'dart:async';
import 'dart:io';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart' hide Title;
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;
import 'package:url_launcher/url_launcher.dart' show launchUrl;
import '../account.dart';
import '../shell.dart';
import '../api.dart';
import '../data.dart';
import '../load.dart';
import '../fetch.dart';
import '../remote.dart';
import '../source.dart';
import '../state.dart';
import '../torrent.dart';
import '../ui.dart';
import '../web/device.dart' if (dart.library.js_interop) '../web/browser.dart' show fillsVideoOnly;
import 'library.dart' show gb, usedMb;

/// Browsers can't save downloads; everything else is there, torrents through TorBox.
const _sections = ['Account', 'Playback', 'Sources', 'Subtitles', 'Filters', 'Add-ons', if (!kIsWeb) 'Downloads', 'Language'];
const subSizes = {'Small': .8, 'Medium': 1.0, 'Large': 1.25};

/// Eight sections. Everything edits in place. Phones start from the list.
class Settings extends StatefulWidget {
  const Settings({super.key});
  @override
  State<Settings> createState() => _SettingsState();
}

class _SettingsState extends State<Settings> {
  String? sec;
  String edit = '', err = '';
  bool busy = false;
  final a = TextEditingController(), b = TextEditingController();

  @override
  void initState() {
    super.initState();
    app.stepBack[Section.settings] = back;
  }

  @override
  void dispose() {
    app.stepBack.remove(Section.settings);
    a.dispose();
    b.dispose();
    super.dispose();
  }

  bool back() {
    if (edit.isNotEmpty) {
      shut();
      return true;
    }
    if (sec == null || Fit(context).desk) return false;
    setState(() => sec = null);
    return true;
  }

  void shut() {
    a.clear();
    b.clear();
    setState(() {
      edit = err = '';
      busy = false;
    });
  }

  void open(String e) {
    shut();
    setState(() => edit = e);
    if (e == 'name') a.text = app.name;
  }

  void fail(String m) => setState(() {
    err = m;
    busy = false;
  });

  void done(String note, VoidCallback change) {
    app.update(change);
    shut();
    app.say(note);
  }

  /// Waits for the server before showing the change. An answer that comes after
  /// the form was closed only shows its note.
  Future<void> ask(Future<void> job, String note, VoidCallback change) async {
    final form = edit;
    setState(() {
      busy = true;
      err = '';
    });
    try {
      await job;
      if (mounted && edit == form) return done(note, change);
      app.update(change);
      app.say(note);
    } catch (e) {
      if (mounted && edit == form) fail(e is AuthException && e.code == 'invalid_credentials' ? 'That password isn’t right.' : whyNot(e));
    }
  }

  void save() {
    if (busy) return;
    final x = a.text.trim(), y = b.text;
    switch (edit) {
      case 'name':
        x.isEmpty ? fail('Enter a name.') : ask(account.rename(x), 'Name saved', () => app.name = x);
      case 'email':
        if (!RegExp(r'^\S+@\S+\.\S+$').hasMatch(x)) return fail('This email doesn’t look complete.');
        y.isEmpty ? fail('Enter your password to change your email.') : ask(account.changeEmail(y, x), 'Open the links we sent to both addresses to finish', () {});
      case 'pass':
        if (a.text.isEmpty) return fail('Enter your current password.');
        y.length < 8 ? fail('Use at least 8 characters for the new one.') : ask(account.changePassword(a.text, y), 'Password changed', () {});
      case 'gone':
        final google = !account.hasPassword;
        if (google ? x.isEmpty : a.text.isEmpty) return fail(google ? 'Type your email.' : 'Enter your password.');
        setState(() {
          busy = true;
          err = '';
        });
        account.delete(a.text).then((_) => app.say('Your account is deleted'), onError: (e) => mounted ? fail(e is AuthException && e.code == 'invalid_credentials' ? 'That password isn’t right.' : whyNot(e)) : null);
      case 'key':
        x.isEmpty ? fail('Paste your TorBox key.') : ask(TorBox(x, Stop()).check().then((_) => account.saveTorbox(x)), 'TorBox connected', () => app.torboxKey = x);
    }
  }

  @override
  Widget build(BuildContext context) => Live(
    also: Listenable.merge([app.dl, chinese]),
    (context) {
      final f = Fit(context), s = sec ?? 'Account';
      if (f.desk) {
        return Stack(
          fit: StackFit.expand,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 48),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1052),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Lane(child: SizedBox(
                        width: 230,
                        child: Padding(
                          padding: const EdgeInsets.only(top: 140),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Padding(padding: EdgeInsets.only(left: 14, bottom: 20), child: T('Settings', z: 30, w: 700, ls: -.025, h: 1.2)),
                              for (final n in _sections)
                                Tap(
                                  r: 12,
                                  label: n,
                                  on: n == s,
                                  onTap: () {
                                    shut();
                                    setState(() => sec = n);
                                  },
                                  child: Container(height: 44, alignment: Alignment.centerLeft, padding: const EdgeInsets.symmetric(horizontal: 14), decoration: BoxDecoration(color: wash(n == s ? .14 : 0), borderRadius: BorderRadius.circular(12)), child: T(n, z: 16, w: 600)),
                                ),
                            ],
                          ),
                        ),
                      )),
                      const SizedBox(width: 46),
                      Expanded(
                        child: SingleChildScrollView(
                          key: ValueKey(s),
                          padding: const EdgeInsets.fromLTRB(4, 142, 4, 100),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Semantics(header: true, child: T(s, z: 30, w: 700, ls: -.025, h: 1.2)), const SizedBox(height: 14), ..._body(s, f)]),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Align(alignment: Alignment.topCenter, child: SizedBox(height: 100, child: Scrim([(0, bg), (.72, bg), (1, shade(0))], down: true))),
          ],
        );
      }
      return SingleChildScrollView(
        key: ValueKey(sec),
        padding: EdgeInsets.fromLTRB(f.x, f.top, f.x, 60 + f.pads.bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(alignment: Alignment.centerLeft, child: Transform.translate(offset: const Offset(-6, 0), child: sec == null ? backTo('Home', () => goTo(context, Section.home)) : backTo('Settings', () => setState(() {
              shut();
              sec = null;
            })))),
            const SizedBox(height: 6),
            Semantics(header: true, child: T(sec ?? 'Settings', z: 30, w: 700, ls: -.028, h: 1.2)),
            SizedBox(height: sec == null ? 18 : 14),
            if (sec == null) _list(f) else ..._body(s, f),
          ],
        ),
      );
    },
  );

  Widget _list(Fit f) {
    final vals = {'Account': app.email, 'Playback': kIsWeb ? '' : app.quality, 'Sources': app.sourceOrder, 'Subtitles': app.sub, 'Filters': app.advancedFilters ? 'Advanced' : 'Modern', 'Add-ons': app.bangumi || app.danmu ? [if (app.bangumi) 'Bangumi', if (app.danmu) tr('Danmu')].join(', ') : 'Off', 'Downloads': app.dlQuality, 'Language': app.language};
    return _group([
      for (final n in _sections)
        Tap(
          r: 14,
          label: '${tr(n)}, ${tr(vals[n]!)}',
          onTap: () => setState(() => sec = n),
          child: Container(
            constraints: const BoxConstraints(minHeight: 60),
            padding: const EdgeInsets.fromLTRB(16, 0, 12, 0),
            child: Row(children: [T(n, z: 17, w: 600), const SizedBox(width: 10), Expanded(child: T(vals[n]!, z: 16, c: mute, lines: 1, a: TextAlign.right)), const SizedBox(width: 10), const Ic('next', stroke: 2.2, color: mute)]),
          ),
        ),
    ], 0);
  }

  // ---------- Pieces

  Widget _group(List<Widget> rows, [double mt = 20]) => Padding(
    padding: EdgeInsets.only(top: mt),
    child: DecoratedBox(
      decoration: BoxDecoration(color: panel, borderRadius: BorderRadius.circular(22)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, r) in rows.indexed) ...[if (i > 0) SizedBox(height: 1, child: ColoredBox(color: wash(.09))), r],
        ],
      ),
    ),
  );

  Widget _row(Fit f, String t, String? s, Widget c, {bool stack = false}) {
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [T(t, z: 17, w: 600), if (s != null) Padding(padding: const EdgeInsets.only(top: 3), child: T(s, w: 400, c: mute, h: 1.4))],
    );
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: f.phone ? 16 : 22, vertical: f.phone ? 12 : 14),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: stack && f.phone ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 12, children: [words, c]) : Row(children: [Expanded(child: words), const SizedBox(width: 16), c]),
      ),
    );
  }

  Widget _seg(Fit f, List<String> items, String v, ValueChanged<String> on, double w) => SizedBox(width: f.phone ? null : w, child: Seg(items, v, (x) => app.update(() => on(x)), fill: true, r: 11, fs: 14, h: 42));

  Widget _form(Fit f, String t, List<Widget> fields, [String act = 'Save']) => Align(
    alignment: Alignment.centerLeft,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 460),
      child: Padding(
        padding: EdgeInsets.all(f.phone ? 16 : 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            T(t, z: 17, w: 600),
            for (final x in fields) Padding(padding: const EdgeInsets.only(top: 14), child: x),
            if (err.isNotEmpty) errorLine(err),
            const SizedBox(height: 18),
            Row(spacing: 10, children: [Btn(act, look: Look.white, h: 44, dim: busy, onTap: save), Btn('Cancel', h: 44, onTap: shut)]),
          ],
        ),
      ),
    ),
  );

  Widget _in(String l, TextEditingController c, {bool hide = false, String? hint, TextInputType? type, List<String>? auto, bool focus = false}) =>
      Field(l, ctrl: c, hide: hide, hint: hint, type: type, auto: auto, focus: focus, h: 48, r: 14, tint: wash(.1), onChange: (_) => err.isEmpty ? null : setState(() => err = ''), onSubmit: (_) => save());

  Widget _picks(Fit f, List<String> items, String v, ValueChanged<String> on) => _group([
    for (final x in items)
      Tap(
        r: 14,
        on: x == v,
        label: x,
        onTap: () => app.update(() => on(x)),
        child: Container(
          constraints: const BoxConstraints(minHeight: 58),
          padding: EdgeInsets.symmetric(horizontal: f.phone ? 16 : 22),
          child: Row(children: [Expanded(child: T(x, raw: items.contains('简体中文'), z: 17, w: 600)), if (x == v) const Ic('check', size: 22, stroke: 2.4)]),
        ),
      ),
  ]);

  Future<void> _folder() async {
    try {
      final at = await getDirectoryPath(initialDirectory: await Directory(app.dl.folder).exists() ? app.dl.folder.replaceAll('/', r'\') : null, confirmButtonText: tr('Save here'));
      if (at == null) return;
      await app.dl.moveTo(at);
      app.say(app.dl.items.isEmpty ? 'Download folder changed' : 'New downloads go there. The ones you have stay where they are.');
    } on Trouble catch (e) {
      app.say(e.text);
    }
  }

  void _later() => app.say('Not available yet');

  // ---------- Sections

  List<Widget> _body(String s, Fit f) => switch (s) {
    'Account' => _account(f),
    'Playback' => [
      if (!kIsWeb) _group([
        _row(f, 'Video quality', 'Auto picks the best your connection can hold.', _seg(f, const ['Auto', '4K', '1080p', '720p'], app.quality, (v) => app.quality = v, 330), stack: true),
        _row(f, 'Audio', 'Used when a show has both.', _seg(f, const ['Original', 'English dub'], app.audio, (v) => app.audio = v, 250), stack: true),
      ], 8),
      _group([
        _row(f, 'Play the next episode', 'Starts by itself when an episode ends.', Switcher('Play the next episode', app.autoNext, (v) => app.update(() => app.autoNext = v))),
        _row(f, 'Skip intros', 'Jumps past them without asking.', Switcher('Skip intros', app.skipIntros, (v) => app.update(() => app.skipIntros = v))),
      ]),
    ],
    'Sources' => _sources(f),
    'Subtitles' => _subtitles(f),
    'Filters' => _filters(f),
    'Add-ons' => _addons(f),
    'Downloads' => _downloads(f),
    _ => [
      const T('Changes menus and show titles. Subtitles and audio have their own settings.', z: 16, w: 400, c: mute, h: 1.5),
      _picks(f, const ['English', '简体中文'], app.language, (v) {
        if (v == app.language) return;
        app.language = v;
        api.reset();
        account.speak();
      }),
    ],
  };

  List<Widget> _account(Fit f) {
    final p = f.phone, s = p ? 72.0 : 96.0;
    return [
      Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 6),
        child: Row(
          children: [
            ExcludeSemantics(child: Container(width: s, height: s, alignment: Alignment.center, decoration: const BoxDecoration(shape: BoxShape.circle, color: brand), child: T(String.fromCharCode(app.name.runes.first).toUpperCase(), z: p ? 30 : 40, w: 700))),
            SizedBox(width: p ? 16 : 22),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 10, children: [T(app.name, raw: true, z: p ? 22 : 28, w: 700, ls: -.02, h: 1.2), Btn('Change photo', h: 44, onTap: _later)])),
          ],
        ),
      ),
      _group([
        edit == 'name' ? _form(f, 'Change your name', [_in('Name', a, auto: const [AutofillHints.name], focus: true)]) : _row(f, 'Name', app.name, Btn('Change', h: 44, label: 'Change name', onTap: () => open('name'))),
        edit == 'email'
            ? _form(f, 'Change your email', [_in('New email', a, type: TextInputType.emailAddress, auto: const [AutofillHints.email], focus: true), _in('Your password', b, hide: true, auto: const [AutofillHints.password])])
            : _row(f, 'Email', app.email, Btn('Change', h: 44, label: 'Change email', onTap: () => open('email'))),
        if (account.hasPassword) edit == 'pass'
            ? _form(f, 'Change your password', [_in('Current password', a, hide: true, auto: const [AutofillHints.password], focus: true), _in('New password', b, hide: true, auto: const [AutofillHints.newPassword])])
            : _row(f, 'Password', null, Btn('Change', h: 44, label: 'Change password', onTap: () => open('pass'))),
      ]),
      if (kIsWeb) _group([_row(f, 'HYFLIX app', 'For downloads and offline viewing.', Btn('Get the app', h: 44, onTap: () => launchUrl(Uri.base.resolve('/download/'), webOnlyWindowName: '_self')))]),
      Padding(padding: const EdgeInsets.only(top: 20), child: Align(alignment: Alignment.centerLeft, child: Btn('Sign out', onTap: account.signOut))),
      _group([
        edit == 'gone'
            ? _form(f, 'Delete your account', [
                const T('Your library, settings and downloads on this device are deleted for good. This can’t be undone.', z: 16, w: 400, c: soft, h: 1.5),
                account.hasPassword ? _in('Your password', a, hide: true, auto: const [AutofillHints.password], focus: true) : _in('Type your email to confirm', a, type: TextInputType.emailAddress, focus: true),
              ], busy ? 'Deleting…' : 'Delete account')
            : _row(f, 'Delete account', 'Removes your account and everything saved with it.', Btn('Delete', h: 44, label: 'Delete account', onTap: () => open('gone'))),
      ]),
      const Padding(padding: EdgeInsets.only(top: 28), child: T('Titles and pictures come from TMDB. This product uses the TMDB API but is not endorsed or certified by TMDB.', z: 14, w: 400, c: mute, h: 1.5)),
    ];
  }

  List<Widget> _subtitles(Fit f) {
    final p = f.phone, z = (p ? 17 : 26) * subSizes[app.subSize]!, both = app.sub == 'Both';
    final lines = [if (both || app.sub == 'English') 'That lantern was lit for me.', if (both || app.sub == '简体中文') '那盏灯是为我点的。'];
    return [
      const SizedBox(height: 8),
      Semantics(
        label: tr('Subtitle preview'),
        excludeSemantics: true,
        child: frame(
          Stack(
            fit: StackFit.expand,
            alignment: Alignment.bottomCenter,
            children: [
              Art('lanterns', pos: at(60), big: true),
              if (app.cover) Positioned(left: 0, right: 0, bottom: p ? 10 : 18, height: p ? 64 : 92, child: const FractionallySizedBox(widthFactor: .84, child: ColoredBox(color: Color(0xff000000)))),
              if (lines.isNotEmpty)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: p ? 14 : 24,
                  child: Center(
                    child: AnimatedContainer(
                      duration: ms(context, 180),
                      padding: const EdgeInsets.fromLTRB(14, 4, 14, 6),
                      decoration: BoxDecoration(color: Color.fromRGBO(0, 0, 0, app.subShade ? .72 : 0), borderRadius: BorderRadius.circular(10)),
                      child: Text(lines.join('\n'), textAlign: TextAlign.center, style: subStyle(z)),
                    ),
                  ),
                ),
            ],
          ),
          p ? 200 : 340,
          r: 22,
        ),
      ),
      _group([
        _row(f, 'Language', null, _seg(f, const ['Off', 'English', '简体中文', 'Both'], app.sub, (v) => app.sub = v, 400), stack: true),
        _row(f, 'Size', null, _seg(f, const ['Small', 'Medium', 'Large'], app.subSize, (v) => app.subSize = v, 300), stack: true),
        _row(f, 'Colour', null, _seg(f, const ['White', 'Yellow'], app.subColour, (v) => app.subColour = v, 220), stack: true),
        _row(f, 'Dark background', 'Easier to read over bright scenes.', Switcher('Dark background', app.subShade, (v) => app.update(() => app.subShade = v))),
        _row(f, 'Cover built-in subtitles', 'Starts every show with a black box over subtitles in the video. The player remembers your changes for each show.', Switcher('Cover built-in subtitles', app.cover, (v) => app.update(() => app.cover = v))),
      ]),
    ];
  }

  List<Widget> _filters(Fit f) {
    Widget line(double w, double h, double a) => Container(width: w, height: h, decoration: BoxDecoration(color: wash(a), borderRadius: BorderRadius.circular(h / 2)));
    Widget pics(List<String> l) => Row(spacing: 8, children: [for (final k in l) Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(8), child: SizedBox.expand(child: Art(k))))]);
    // A small Movies page: the title, its filters, then pictures.
    Widget mini(bool adv) => Container(
      height: f.phone ? 180 : 226,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          line(84, 16, .5),
          const SizedBox(height: 14),
          for (var j = 0; j < (adv ? 3 : 1); j++)
            Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                physics: const NeverScrollableScrollPhysics(),
                child: Row(spacing: 7, children: [for (var i = 0; i < 7; i++) line(const [24.0, 38.0, 30.0, 44.0, 34.0, 40.0, 28.0][(i + j) % 7], adv ? 11 : 16, i == (adv ? const [2, 0, 1][j] : 0) ? 1 : .22)]),
              ),
            ),
          const SizedBox(height: 4),
          if (!adv) ...[
            Expanded(flex: 3, child: pics(const ['peaks'])),
            const SizedBox(height: 8),
          ],
          Expanded(flex: 2, child: pics(adv ? const ['market', 'lanterns', 'tunnel', 'harbour', 'pines', 'rail'] : const ['bridge', 'tunnel', 'orbit', 'deep'])),
        ],
      ),
    );
    Widget opt(String t, String d, bool adv) {
      final on = app.advancedFilters == adv;
      return Tap(
        r: 24,
        on: on,
        label: '${tr(t)}. ${tr(d)}',
        onTap: () => app.update(() => app.advancedFilters = adv),
        child: AnimatedContainer(
          duration: ms(context, 150),
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 20),
          decoration: BoxDecoration(color: panel, borderRadius: BorderRadius.circular(24)),
          foregroundDecoration: BoxDecoration(borderRadius: BorderRadius.circular(24), border: Border.all(width: 3, color: wash(on ? 1 : 0))),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              mini(adv),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 18, 8, 0),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [T(t, z: 19, w: 700), const SizedBox(height: 5), T(d, w: 400, c: mute, h: 1.45)])),
                    const SizedBox(width: 16),
                    Container(width: 28, height: 28, alignment: Alignment.center, decoration: BoxDecoration(shape: BoxShape.circle, color: wash(on ? 1 : 0), border: Border.all(color: wash(.5), width: 2)), child: on ? const Ic('check', size: 18, stroke: 2.6, color: ink) : null),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    final m = opt('Modern', 'One row of popular categories.', false), x = opt('Advanced', 'Separate rows for genre, region and year that you can combine.', true);
    return [
      const T('Choose how you filter Movies, Shows and Anime.', z: 16, w: 400, c: mute, h: 1.5),
      const SizedBox(height: 20),
      f.phone ? Column(spacing: 16, children: [m, x]) : Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 22, children: [Expanded(child: m), Expanded(child: x)]),
    ];
  }

  List<Widget> _addons(Fit f) {
    Widget card(List<Title> l) => _addon(f, 'Bangumi', 'Adds a row of new Chinese animation to Home, with the most followed first.', l, app.bangumi, (v) => app.bangumi = v);
    // Until Bangumi has answered, its card borrows what Home already shows.
    final spare = card(_home('Top Trending Chinese Animation'));
    return [
      const T('Extras from other services. HYFLIX works the same without them.', z: 16, w: 400, c: mute, h: 1.5),
      const SizedBox(height: 20),
      Load(const {'page': 'bangumi'}, wait: spare, fail: (_) => spare, (context, d) => titlesIn(d['items']).isEmpty ? spare : card(titlesIn(d['items']))),
      const SizedBox(height: 16),
      _addon(f, 'Danmu', '${tr('Shows viewers’ comments flying over the video. Best for Chinese shows, and not every video has them.')}${fillsVideoOnly ? tx(' Hidden in full screen on iPhone.', 'iPhone 全屏时不显示。') : ''}', _home('Top Trending Series'), app.danmu, (v) => app.danmu = v, flying: true),
    ];
  }

  /// A row that Home already has.
  List<Title> _home(String name) => [for (final s in api.peek(const {'page': 'home'})?['shelves'] as List? ?? const []) if (s['name'] == name) ...titlesIn(s['items'])];

  /// A wide card with what the add-on brings. The pictures light up when it is on.
  Widget _addon(Fit f, String name, String what, List<Title> l, bool on, ValueChanged<bool> set, {bool flying = false}) {
    final p = f.phone, h = p ? 178.0 : 236.0, pics = [for (final t in l) if (t.poster.isNotEmpty) t].take(8).toList();
    return Tap(
      r: 24,
      toggled: on,
      label: '${tr(name)}. ${tr(what)}',
      onTap: () => app.update(() => set(!on)),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: ColoredBox(
          color: panel,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: h,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // Ends just above the fade, or its edge shows as a line.
                    Positioned.fill(
                      bottom: 2,
                      child: AnimatedOpacity(
                        opacity: on ? 1 : .42,
                        duration: ms(context, 350),
                        curve: settle,
                        child: OverflowBox(
                          alignment: Alignment.topLeft,
                          maxWidth: double.infinity,
                          child: Row(spacing: 3, children: [for (final t in pics) SizedBox(width: h * 2 / 3, height: h, child: netImage(t.poster, 'w500', const SizedBox()))]),
                        ),
                      ),
                    ),
                    if (flying)
                      for (final (i, x) in const ['前方高能', '哈哈哈哈哈', '名场面来了', '这段太好看了', '泪目'].indexed)
                        Positioned(
                          left: (p ? 300 : 620) * const [.06, .5, .24, .72, .02][i],
                          top: h * const [.07, .14, .29, .36, .5][i],
                          child: ExcludeSemantics(child: AnimatedOpacity(opacity: on ? 1 : .5, duration: ms(context, 350), child: Text(x, style: ts(p ? 16 : 21, w: 600, sh: const [Shadow(blurRadius: 4, offset: Offset(0, 1))])))),
                        ),
                    Scrim([(0, panel), (.06, panel), (.7, panel.withValues(alpha: 0))]),
                    Positioned(left: p ? 18 : 26, right: 18, bottom: p ? 4 : 6, child: T(tr(name), z: p ? 28 : 34, w: 700, ls: -.028, h: 1.15)),
                  ],
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(p ? 18 : 26, 4, p ? 18 : 26, p ? 18 : 24),
                child: Row(
                  children: [
                    Expanded(child: T(what, z: p ? 15 : 16, w: 400, c: soft, h: 1.45)),
                    SizedBox(width: p ? 16 : 28),
                    // The whole card is the switch.
                    ExcludeSemantics(child: ExcludeFocus(child: IgnorePointer(child: Switcher(name, on, (_) {})))),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _downloads(Fit f) {
    final p = !f.desk, used = usedMb();
    return [
      Container(
        margin: const EdgeInsets.only(top: 8),
        padding: EdgeInsets.all(f.phone ? 18 : 24),
        decoration: BoxDecoration(color: panel, borderRadius: BorderRadius.circular(22)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            T(tx('${gb(used)} used', '已用 ${gb(used)}'), z: f.phone ? 26 : 32, w: 700, ls: -.025),
            if (app.dl.free case final x?) ...[const SizedBox(height: 4), T(tx('${gb(x)} free on this ${p ? 'device' : 'computer'}', '此${p ? '设备' : '电脑'}可用 ${gb(x)}'), w: 400, c: mute)],
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: Container(height: 10, color: wash(.14), alignment: Alignment.centerLeft, child: FractionallySizedBox(widthFactor: app.dl.free == null ? 0 : used / (used + app.dl.free! + 1), child: const ColoredBox(color: white, child: SizedBox.expand()))),
            ),
            const SizedBox(height: 20),
            Btn(
              'See downloads',
              h: 44,
              onTap: () {
                app.showDownloads.value++;
                goTo(context, Section.library);
              },
            ),
          ],
        ),
      ),
      _group([
        _row(f, 'Download quality', '720p uses about half the space of 1080p.', _seg(f, const ['1080p', '720p', '480p'], app.dlQuality, (v) => app.dlQuality = v, 270), stack: true),
        if (p) _row(f, 'Download on Wi-Fi only', 'Waits instead of using mobile data.', Switcher('Download on Wi-Fi only', app.wifiOnly, (v) => app.update(() => app.wifiOnly = v))) else if (Platform.isWindows)
          _row(f, 'Save to', app.dl.folder.isEmpty ? 'Videos, HYFLIX' : app.dl.folder.replaceAll('/', r'\'), Btn('Change', h: 44, label: 'Change download folder', onTap: _folder))
        else
          // shortcut: Macs only let the app into a chosen folder until it closes, add bookmarks to offer Change there.
          _row(f, 'Save to', 'Inside HYFLIX', const SizedBox()),
        _row(f, 'Remove watched episodes', 'Deletes each download a day after you finish it.', Switcher('Remove watched episodes', app.cleanUp, (v) {
          app.update(() => app.cleanUp = v);
          app.tidy();
        })),
      ]),
    ];
  }

  List<Widget> _sources(Fit f) {
    final on = [for (final (id, _) in vodSites) if (app.vodEnabled(id)) id];
    final pref = on.contains(app.vodFirst) ? app.vodFirst : '';
    final prefName = pref.isEmpty ? 'Any' : [for (final (id, name) in vodSites) if (id == pref) name].first;
    final off = app.torrents == 'Off';
    // A browser always plays torrents through TorBox, even if the account's setting is Direct.
    final mode = kIsWeb && !off ? 'TorBox' : app.torrents;
    final why = switch (app.sourceOrder) {
      'Torrents' when off => 'Torrents are off, so the video sites are used. Turn on Stream torrents below.',
      'Torrents' => 'Torrents first, then the video sites.',
      'Video sites' when off => 'Only the video sites are used, because torrents are off.',
      'Video sites' => 'The video sites first, then torrents.',
      _ when off => 'Video sites only, because torrents are off.',
      _ => 'Video sites for Chinese titles, torrents for other titles.',
    };
    Widget warning(String text) => Padding(
      padding: EdgeInsets.fromLTRB(f.phone ? 16 : 22, 0, f.phone ? 16 : 22, 20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [const Ic('warn', stroke: 2, color: Color(0xffffd9a0)), const SizedBox(width: 9), Expanded(child: T(text, c: Color(0xffffd9a0), h: 1.5))],
      ),
    );
    Future<void> pick(BuildContext c) => choose(c, 'Preferred video site', [('Any', null), for (final (id, name) in vodSites) if (on.contains(id)) (name, null)], prefName, (v) {
      app.update(() {
        app.vodFirst = v == 'Any' ? '' : [for (final (id, name) in vodSites) if (name == v) id].firstOrNull ?? '';
        app.found.clear();
      });
    });
    Widget caption(String title, String? status) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 26, 4, 8),
      child: Row(children: [Expanded(child: T(title, z: 13, w: 600, c: mute, ls: .02)), if (status != null && status.isNotEmpty) T(status, z: 13, w: 500, c: mute, ls: .02)]),
    );
    return [
      const T('Choose where videos come from. If the first one has nothing, the next one is tried.', z: 16, w: 400, c: mute, h: 1.5),
      _group([
        _row(f, 'Default source', why, _seg(f, const ['Automatic', 'Torrents', 'Video sites'], app.sourceOrder, (v) {
          app.sourceOrder = v;
          app.found.clear();
        }, 390), stack: true),
      ], 16),
      caption('Torrents', mode),
      _group([
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _row(
              f,
              'Stream torrents',
              kIsWeb ? 'Used for magnet links and the torrent add-ons.' : 'Used for magnet links, torrent files and the torrent add-ons.',
              _seg(f, ['Off', if (!kIsWeb) 'Direct', 'TorBox'], mode, (v) {
                app.torrents = v;
                app.found.clear();
              }, kIsWeb ? 220 : 300),
              stack: true,
            ),
            if (!kIsWeb && app.torrents == 'Direct') warning('Direct shows your internet address to others sharing the same file. TorBox keeps it hidden from them.'),
            if (mode == 'TorBox')
              edit == 'key'
                  ? _form(f, 'Add your TorBox key', [_in('Key', a, hide: true, focus: true)], busy ? 'Checking…' : 'Save')
                  : app.torboxKey.isNotEmpty
                  ? _row(f, 'TorBox connected', 'Your key is saved to your account.', Btn('Replace', h: 44, label: 'Replace TorBox key', onTap: () => open('key')))
                  : _row(f, 'Connect TorBox', 'Needs a key from your TorBox account.', Btn('Add key', look: Look.white, h: 44, onTap: () => open('key'))),
          ],
        ),
      ], 0),
      _group([
        _row(f, 'Preferred video site', 'Asked first.', Builder(builder: (c) => Btn(prefName, trail: 'chev', h: 44, dim: on.isEmpty, onTap: on.isEmpty ? null : () => pick(c)))),
      ]),
      caption('Video sites', tx('${on.length} of ${vodSites.length} on', '${on.length} / ${vodSites.length} 已开启')),
      if (on.isEmpty)
        const Padding(
          padding: EdgeInsets.fromLTRB(4, 0, 4, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Ic('warn', size: 18, stroke: 2, color: Color(0xffffd9a0)),
              SizedBox(width: 8),
              Expanded(child: T('All video sites are off. Torrents are used if they are on.', c: Color(0xffffd9a0), h: 1.5)),
            ],
          ),
        ),
      _group([
        for (final (id, name) in vodSites)
          _row(
            f,
            name,
            null,
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (id == pref) Padding(padding: const EdgeInsets.only(right: 10), child: T('Preferred', z: 13, w: 600, c: mute, ls: .02)),
                Switcher(name, on.contains(id), (v) => app.update(() {
                  if (v) {
                    app.vodOff.remove(id);
                  } else {
                    app.vodOff.add(id);
                    if (app.vodFirst == id) app.vodFirst = '';
                  }
                  app.found.clear();
                })),
              ],
            ),
          ),
      ], 0),
    ];
  }
}

/// How subtitles look, shared by the preview and the player.
TextStyle subStyle(double z) => ts(z, w: 600, h: 1.35, c: app.subColour == 'White' ? white : const Color(0xffffe14d), sh: const [Shadow(blurRadius: 3), Shadow(blurRadius: 6, offset: Offset(0, 2), color: Color(0xe6000000))]);
