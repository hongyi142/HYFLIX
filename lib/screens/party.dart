import 'dart:async';
import 'package:flutter/material.dart' hide Title;
import 'package:flutter/services.dart';
import '../api.dart';
import '../data.dart';
import '../fetch.dart' show Trouble;
import '../room.dart';
import '../shell.dart';
import '../state.dart';
import '../ui.dart';

const _tints = [Color(0xff5a3428), Color(0xff2f4656), Color(0xff4a3a5e), Color(0xff2f5140), Color(0xff5c4a22), Color(0xff57304a)];

/// Each name keeps its own colour.
Color tintOf(String name) => _tints[name.runes.fold(0, (a, b) => a + b) % _tints.length];
String initial(String name) => String.fromCharCode(name.runes.first).toUpperCase();
const field = Color(0x9e4a4c58);

String andList(List<String> l) => l.length < 2 ? l.map(tr).join() : '${l.sublist(0, l.length - 1).map(tr).join(tx(', ', '、'))}${tx(' and ', '和')}${l.last}';
String epLine(String k, int ep) {
  if (ep == 0) return titleOf(k).caption;
  final name = episodesOf(k).elementAtOrNull(ep - 1)?.name ?? '';
  // Many episodes are only named after their number.
  return facts([epLong(k, ep), if (!RegExp(r'^(episode\s*\d+|第\s*\d+\s*集)$', caseSensitive: false).hasMatch(name.trim())) name]);
}

/// Everyone else in the party.
List<String> get here => app.party?.people ?? const [];

void copyInvite() {
  final code = spaced(app.party?.code ?? '');
  Clipboard.setData(ClipboardData(text: tx('Join my HYFLIX watch party with code $code', '来 HYFLIX 和我一起看，邀请码 $code')));
}

void hostParty(BuildContext context, String k) {
  final p = app.party;
  if (p != null) return p.k == k ? returnToParty(context) : app.say(tx('You’re already in a party for ${titleOf(p.k).name}', '你已经在《${titleOf(p.k).name}》的房间里了'));
  room.host(k, app.resume(k)?.ep ?? (titleOf(k).isMovie ? 0 : 1));
  Navigator.of(context).push(pageRoute(const PartyPage(PartyView.room)));
}

void returnToParty(BuildContext context) {
  final p = app.party;
  if (p == null) return;
  if (p.live) return openPlayer(context, p.k, p.ep);
  Navigator.of(context).push(pageRoute(PartyPage(p.host ? PartyView.room : PartyView.wait)));
}

/// Artwork behind, words on the left (at the bottom on phones). Also used by sign in.
class Backdrop extends StatelessWidget {
  const Backdrop({super.key, this.arts = const [], this.art = 0, this.behind, required this.child, this.phoneArt = 520, this.width = 600, this.flush = false, this.low = false, this.foot = 40});
  final List<(String, double)> arts;
  final int art;
  final Widget child;

  /// Shown in place of [arts].
  final Widget? behind;
  final double phoneArt, width, foot;

  /// [flush] lets the content run to the edges, [low] darkens the lower part for a shelf.
  final bool flush, low;

  @override
  Widget build(BuildContext context) {
    final f = Fit(context), p = f.phone, x = p ? 20.0 : f.desk ? 96.0 : 48.0;
    final back = Stack(
      fit: StackFit.expand,
      children: [
        ?behind,
        for (final (i, (k, pos)) in arts.indexed) AnimatedOpacity(opacity: i == art ? 1 : 0, duration: ms(context, 500), child: Art(k, pos: p ? at(pos) : Alignment.center, big: true)),
        if (p)
          Scrim([(0, bg), (.03, bg), (.4, shade(.8)), (.72, shade(.1)), (1, shade(.75))])
        else ...[
          const Scrim([(0, Color(0xe606070b)), (.46, Color(0x0006070b))]),
          const Scrim([(0, Color(0xf006070b)), (.14, Color(0xf006070b)), (.36, Color(0xc706070b)), (.68, Color(0x0006070b))], across: true),
          if (low) const Scrim([(0, Color(0xdb06070b)), (.42, Color(0xdb06070b)), (.74, Color(0x0006070b))]),
        ],
      ],
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        if (p) Positioned(left: 0, right: 0, top: 0, child: AnimatedContainer(duration: ms(context, 500), curve: settle, height: phoneArt, child: back)) else back,
        LayoutBuilder(
          builder: (_, b) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: b.maxHeight),
              child: Align(
                alignment: p ? Alignment.bottomLeft : Alignment.centerLeft,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(flush ? 0 : x, p ? 110 : 100, flush ? 0 : p ? 20 : 48, (p ? foot : 48) + f.pads.bottom),
                  child: ConstrainedBox(constraints: BoxConstraints(maxWidth: flush || p ? double.infinity : width), child: child),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

Widget topLogo(BuildContext context, {VoidCallback? onTap, double? h}) {
  final f = Fit(context), l = logo(h ?? (f.phone ? 26 : 30));
  return Positioned(
    left: f.phone ? 20 : 48,
    top: f.phone ? f.top + 6 : 32,
    child: onTap == null ? l : Tap(label: 'HYFLIX home', r: 8, onTap: onTap, child: Padding(padding: const EdgeInsets.symmetric(vertical: 9), child: l)),
  );
}

Widget para(String t, {int w = 500, double top = 10, double z = 17}) => Padding(padding: EdgeInsets.only(top: top), child: T(t, z: z, w: w, c: const Color(0xffe3e4e9), h: 1.5));

// ---------- Start or join

class PartyHub extends StatefulWidget {
  const PartyHub({super.key});
  @override
  State<PartyHub> createState() => _PartyHubState();
}

class _PartyHubState extends State<PartyHub> {
  final code = TextEditingController();
  String err = '';
  bool busy = false;

  @override
  void dispose() {
    code.dispose();
    super.dispose();
  }

  Future<void> join() async {
    if (busy) return;
    final c = code.text.replaceAll(' ', '');
    if (c.length < 8) return setState(() => err = 'Codes have 8 letters and numbers.');
    if (app.party != null) return setState(() => err = 'You’re already in a party. Leave it first.');
    FocusScope.of(context).unfocus();
    setState(() {
      err = '';
      busy = true;
    });
    try {
      await room.find(c);
      if (!mounted) return room.close();
      code.clear();
      setState(() => busy = false);
      Navigator.of(context).push(pageRoute(const PartyPage(PartyView.invite)));
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          err = e is Trouble ? e.text : 'Something went wrong. Try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: app, builder: (context, _) => _hub(context));

  Widget _hub(BuildContext context) {
    final f = Fit(context), p = f.phone, x = p ? 20.0 : f.desk ? 96.0 : 48.0;
    final going = app.continuing.where((w) => titleOf(w.k).known).toList();
    final picks = going.isEmpty ? [for (final t in titlesIn(api.peek(const {'page': 'home'})?['popular'])) (t.k, t.caption)] : [for (final w in going.take(8)) (w.k, w.ep == 0 ? leftOf(w) : epLong(w.k, w.ep))];
    return Stack(
      fit: StackFit.expand,
      children: [
        Backdrop(
          arts: const [('wheel', 70)],
          art: 0,
          flush: true,
          low: true,
          foot: 116,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: EdgeInsets.symmetric(horizontal: x),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 464),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      h1('Watch together', p ? 34 : 46),
                      para('Got a code from a friend? Enter it here.'),
                      SizedBox(height: p ? 18 : 24),
                      Row(
                        spacing: 10,
                        children: [
                          Expanded(
                            child: Field(
                              null,
                              name: 'Party code',
                              ctrl: code,
                              hint: 'Party code',
                              r: 26,
                              fs: 19,
                              w: 600,
                              ls: .04,
                              tint: field,
                              formats: [_CodeFormat()],
                              error: err.isEmpty ? null : '',
                              onChange: (_) => err.isEmpty ? null : setState(() => err = ''),
                              onSubmit: (_) => join(),
                            ),
                          ),
                          Btn(busy ? 'Joining…' : 'Join', look: Look.white, h: 52, dim: busy, onTap: join),
                        ],
                      ),
                      if (err.isNotEmpty) errorLine(err),
                    ],
                  ),
                ),
              ),
              SizedBox(height: p ? 28 : 60),
              Padding(padding: EdgeInsets.symmetric(horizontal: x), child: h2('Or start your own', p ? 20 : 24)),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                padding: EdgeInsets.fromLTRB(x, 14, x, 6),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: p ? 12 : 18, children: [for (final (k, s) in picks) Wide(k, s, w: p ? 200 : 252, h: p ? 113 : 142, onTap: () => hostParty(context, k))]),
              ),
            ],
          ),
        ),
        if (!f.desk) topLogo(context, onTap: () => goTo(context, Section.home)),
      ],
    );
  }
}

/// Upper case, spaced in fours. A pasted invite keeps only its code, which comes last.
class _CodeFormat extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue old, TextEditingValue v) {
    var c = v.text.split('/').last.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
    if (c.length > 8) c = c.length > old.text.length + 2 ? c.substring(c.length - 8) : c.substring(0, 8);
    if (c.length > 4) c = '${c.substring(0, 4)} ${c.substring(4)}';
    return TextEditingValue(text: c, selection: TextSelection.collapsed(offset: c.length));
  }
}

// ---------- Room, invite, waiting and ended

enum PartyView { room, invite, wait, ended }

class PartyPage extends StatefulWidget {
  const PartyPage(this.view, {super.key, this.minutes = 0, this.was});
  final PartyView view;

  /// The party that just ended.
  final Party? was;
  final int minutes;
  @override
  State<PartyPage> createState() => _PartyPageState();
}

class _PartyPageState extends State<PartyPage> {
  late var v = widget.view;
  bool copied = false;

  /// Kept, so the page can still fade out once the party is gone.
  late Party party = widget.was ?? app.party ?? room.found!;
  bool _left = false;

  @override
  void initState() {
    super.initState();
    app.addListener(_gone);
    // The name and episode fill in when they arrive; the player asks again if this fails.
    Future.microtask(() => api.title(party.k)).then((_) {}, onError: (_) {});
  }

  @override
  void dispose() {
    app.removeListener(_gone);
    // Looked at an invitation and went back.
    if (v == PartyView.invite) room.close();
    super.dispose();
  }

  /// The host ended it, or it never connected.
  void _gone() {
    if (_left || app.party != null || v != PartyView.wait && v != PartyView.room) return;
    _left = true;
    final r = ModalRoute.of(context);
    if (r != null) scheduleMicrotask(() => r.isActive ? r.navigator?.removeRoute(r) : null);
  }

  void home() => goTo(context, Section.home);

  void start() {
    final p = app.party!;
    room.start();
    openPlayer(context, p.k, p.ep, replace: true);
  }

  void accept() {
    v = PartyView.wait;
    party = room.found ?? party;
    room.accept();
    if (mounted) setState(() {});
  }

  void leave() {
    _left = true;
    app.leaveParty();
    Navigator.pop(context);
  }

  /// Off to someone else's party. This one closes, so it's only offered while nobody has come.
  void joinOther() {
    _left = true;
    app.leaveParty();
    goTo(context, Section.party);
  }

  Widget _faces(List<(String, Color)> l, double gap) => Wrap(
    spacing: gap,
    runSpacing: 12,
    children: [
      for (final (n, c) in l)
        SizedBox(
          width: 64,
          child: Column(
            children: [
              ExcludeSemantics(child: Container(width: 64, height: 64, alignment: Alignment.center, decoration: BoxDecoration(color: c, shape: BoxShape.circle), child: T(initial(n == 'You' ? app.name : n), raw: true, z: 24, w: 700))),
              const SizedBox(height: 8),
              T(n, raw: n != 'You', w: 600, lines: 1),
            ],
          ),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) => Screen(
    child: ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final f = Fit(context), p = f.phone;
        final k = party.k, ep = party.ep, who = party.hostName, t = titleOf(k), you = ('You', brand), g = p ? 16.0 : 20.0;
        Widget row(List<Widget> b) => Padding(
          padding: EdgeInsets.only(top: p ? 24 : 30),
          child: p ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 12, children: b) : Wrap(spacing: 12, runSpacing: 12, children: b),
        );
        Widget white(String s, VoidCallback on, [String? icon]) => Btn(s, icon: icon, look: Look.white, h: 52, px: 32, onTap: on);
        Widget grey(String s, VoidCallback on) => Btn(s, look: Look.glass, h: 52, px: 26, onTap: on);
        final name = nameOf(t, p ? 34 : 46), line = para(epLine(k, ep), w: 600);
        return Stack(
          fit: StackFit.expand,
          children: [
            Backdrop(
              arts: [(k, 50)],
              art: 0,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: switch (v) {
                  PartyView.room => [
                    name,
                    line,
                    SizedBox(height: p ? 20 : 32),
                    Wrap(
                      spacing: p ? 12 : 32,
                      runSpacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const T('Party code', c: Color(0xffe3e4e9)),
                            Semantics(label: party.code.split('').join(' '), excludeSemantics: true, child: T(spaced(party.code), raw: true, z: p ? 30 : 42, w: 700, ls: .05, h: 1.2)),
                          ],
                        ),
                        Btn(
                          copied ? 'Copied' : 'Copy invite',
                          icon: copied ? 'check' : 'link',
                          look: Look.glass,
                          h: 52,
                          fs: 16,
                          px: p ? 18 : 24,
                          onTap: () {
                            copyInvite();
                            setState(() => copied = true);
                          },
                        ),
                      ],
                    ),
                    SizedBox(height: p ? 22 : 34),
                    _faces([you, for (final n in party.people) (n, tintOf(n))], g),
                    const SizedBox(height: 14),
                    Semantics(
                      liveRegion: true,
                      child: T(here.isEmpty ? 'Just you so far. Friends appear here as they join.' : tx('${andList(here)} ${here.length > 1 ? 'are' : 'is'} here', '${andList(here)}已加入'), z: 16, c: const Color(0xffe3e4e9)),
                    ),
                    row([white('Start watching', start, 'play'), if (here.isEmpty) grey('Join a friend’s party', joinOther), grey('Cancel', leave)]),
                    const SizedBox(height: 16),
                    const T('Friends can still join after you start.', c: Color(0xffc9cad1)),
                  ],
                  PartyView.invite => [
                    T(tx('$who invited you to watch', '$who邀请你一起看'), raw: true, z: 19, w: 600),
                    const SizedBox(height: 12),
                    name,
                    line,
                    SizedBox(height: p ? 24 : 34),
                    _faces([for (final n in party.people) (n, tintOf(n))], g),
                    row([white('Join party', accept), grey('Not now', () => Navigator.pop(context))]),
                  ],
                  PartyView.wait => [
                    h1(tx('Waiting for $who to start', '等待$who开始'), p ? 34 : 46),
                    para(facts([t.name, epLong(k, ep).toLowerCase()]), w: 600),
                    SizedBox(height: p ? 24 : 34),
                    _faces([for (final n in party.people) (n, tintOf(n)), you], g),
                    const SizedBox(height: 18),
                    T(tx('It opens by itself when $who starts, so you can keep browsing.', '$who开始后会自动打开，你可以继续浏览。'), z: 16, c: Color(0xffe3e4e9), h: 1.5),
                    row([white('Browse while you wait', home), grey('Leave party', leave)]),
                  ],
                  PartyView.ended => [
                    h1(tx('$who ended the party', '$who结束了一起看'), p ? 34 : 46),
                    para(tx('You watched ${widget.minutes} ${widget.minutes == 1 ? 'minute' : 'minutes'} of ${t.name} together. Your place is saved.', '你们一起看了 ${widget.minutes} 分钟《${t.name}》。进度已保存。')),
                    row([white('Keep watching', () => openPlayer(context, k, ep, replace: true), 'play'), grey('Go home', home)]),
                  ],
                },
              ),
            ),
            topLogo(context, onTap: home),
          ],
        );
      },
    ),
  );
}

/// Floating way back while you browse.
class PartyPill extends StatelessWidget {
  const PartyPill({super.key, required this.bottom});
  final double bottom;

  @override
  Widget build(BuildContext context) {
    final p = app.party!, t = titleOf(p.k), phone = Fit(context).phone;
    final who = !p.host && !p.live ? tx('Waiting for ${p.hostName} to start', '等待${p.hostName}开始') : here.isEmpty ? 'Just you so far' : tx('${phone ? 'With' : 'Party with'} ${andList(here)}', '和${andList(here)}一起看');
    return Positioned(
      left: 16,
      right: 16,
      bottom: bottom,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Tap(
            r: 34,
            label: tx('Return to the watch party. ${t.name}, $who', '返回一起看。${t.name}，${tr(who)}'),
            onTap: () => returnToParty(context),
            child: Glass(
              r: 34,
              heavy: true,
              child: SizedBox(
                height: 68,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 10, 0),
                  child: Row(
                    children: [
                      frame(Art(p.k), 44, w: 72),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [T(t.name, raw: true, w: 700, lines: 1), T(who, z: 14, c: const Color(0xffd5d6db), lines: 1)],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(height: 48, alignment: Alignment.center, padding: const EdgeInsets.symmetric(horizontal: 20), decoration: BoxDecoration(color: white, borderRadius: BorderRadius.circular(24)), child: const T('Return', w: 600, c: ink)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
