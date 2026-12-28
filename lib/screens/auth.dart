import 'dart:math';
import 'package:flutter/material.dart' hide Title;
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;
import '../account.dart';
import '../api.dart';
import '../data.dart';
import '../remote.dart';
import '../state.dart';
import '../ui.dart';
import 'party.dart' show Backdrop, topLogo, para, field;

enum _A { signIn, create, confirm, forgot, reset, done }

/// Sign in, create an account, reset a password.
/// Emails carry a code to type in, which works the same on every device.
class Auth extends StatefulWidget {
  const Auth({super.key});
  @override
  State<Auth> createState() => _AuthState();
}

class _AuthState extends State<Auth> {
  var v = _A.signIn;
  final name = TextEditingController(), email = TextEditingController(), code = TextEditingController(), pw = TextEditingController();
  String eName = '', eEmail = '', ePw = '', eCode = '', form = '';
  /// Fields and buttons: slim for a mouse, a bit taller for a thumb.
  double get tall => Fit(context).phone ? 48 : 42;
  static const wide = 340.0;

  bool see = false, busy = false, taken = false, wrong = false, again = false;

  @override
  void dispose() {
    name.dispose();
    email.dispose();
    code.dispose();
    pw.dispose();
    super.dispose();
  }

  void clear() {
    eName = eEmail = ePw = eCode = form = '';
    taken = wrong = false;
  }

  void to(_A n) {
    if (!mounted) return;
    setState(() {
      v = n;
      clear();
      pw.clear();
      code.clear();
      see = busy = again = false;
    });
  }

  Future<void> send() async {
    if (busy) return;
    final m = email.text.trim(), c = code.text.trim(), at = v;
    setState(() {
      clear();
      if (at == _A.create && name.text.trim().isEmpty) eName = 'Enter the name you want others to see.';
      if (!RegExp(r'^\S+@\S+\.\S+$').hasMatch(m)) eEmail = m.isEmpty ? 'Enter your email.' : 'This email doesn’t look complete.';
      if ((at == _A.confirm || at == _A.reset) && c.length < 6) eCode = 'Enter the code from the email.';
      if (at == _A.signIn && pw.text.isEmpty) ePw = 'Enter your password.';
      if ((at == _A.create || at == _A.reset) && pw.text.length < 8) ePw = 'Use at least 8 characters.';
      busy = [eName, eEmail, eCode, ePw].every((e) => e.isEmpty);
    });
    if (!busy) return;
    try {
      switch (at) {
        case _A.signIn:
          await account.signIn(m, pw.text);
          return account.enter();
        case _A.create:
          await account.signUp(name.text.trim(), m, pw.text) ? to(_A.confirm) : _stop(() => taken = true);
        case _A.confirm:
          await account.confirm(m, c);
          to(_A.done);
        case _A.forgot:
          await account.forgot(m);
          to(_A.reset);
        case _A.reset:
          await account.reset(m, c, pw.text);
          return account.enter();
        case _A.done:
      }
    } catch (e) {
      // Signed up before but never confirmed: send a fresh code and ask for it.
      if (at == _A.signIn && e is AuthException && e.code == 'email_not_confirmed') {
        account.sendAgain(m).ignore();
        return to(_A.confirm);
      }
      _stop(() {
        wrong = e is AuthException && e.code == 'invalid_credentials';
        if (wrong) pw.clear();
        form = whyNot(e);
      });
    }
  }

  Future<void> google() async {
    if (busy) return;
    setState(clear);
    try {
      if (await account.google()) account.enter();
    } catch (e) {
      _stop(() => form = whyNot(e));
    }
  }

  void _stop(VoidCallback f) {
    if (mounted) setState(() { busy = false; f(); });
  }

  Future<void> resend() async {
    setState(clear);
    try {
      await (v == _A.reset ? account.forgot(email.text.trim()) : account.sendAgain(email.text.trim()));
      _stop(() => again = true);
    } catch (e) {
      _stop(() => form = whyNot(e));
    }
  }

  Widget _box(List<Widget> words) => Semantics(
    liveRegion: true,
    child: Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(padding: EdgeInsets.only(top: 7), child: Ic('warn', size: 18, stroke: 2, color: errorText)),
          const SizedBox(width: 9),
          Expanded(child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 5, children: words)),
        ],
      ),
    ),
  );

  Widget _link(String t, VoidCallback on) => Tap(
    r: 8,
    label: t,
    onTap: on,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Text(tr(t), style: ts(14, w: 700).copyWith(decoration: TextDecoration.underline, decorationColor: white)),
    ),
  );

  Widget _in(String l, TextEditingController c, String e, {TextInputType? type, List<String>? auto, bool pass = false}) => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: Field(
      l,
      ctrl: c,
      error: e.isEmpty ? null : e,
      tint: field,
      h: tall,
      r: 12,
      fs: 15,
      type: type,
      auto: auto,
      hide: pass && !see,
      onChange: (_) => setState(clear),
      onSubmit: (_) => send(),
      trail: pass ? Padding(padding: const EdgeInsets.only(right: 4), child: Btn(see ? 'Hide' : tx('Show', '显示'), look: Look.bare, h: tall, px: 12, fs: 13, label: see ? 'Hide password' : 'Show password', onTap: () => setState(() => see = !see))) : null,
    ),
  );

  Widget _wide(String t, VoidCallback on, {Look look = Look.white, String? icon}) => SizedBox(width: double.infinity, child: Btn(t, icon: icon, look: look, h: tall, fs: 15, dim: busy && look == Look.white, onTap: on));

  @override
  Widget build(BuildContext context) {
    final p = Fit(context).phone;
    Widget h(String t) => Semantics(header: true, child: T(t, z: 28, w: 700, ls: -.02, h: 1.15));
    final back = Align(alignment: Alignment.centerLeft, child: Transform.translate(offset: const Offset(-6, 0), child: backTo('Sign in', () => to(_A.signIn), z: 14)));
    final mail = _in('Email', email, eEmail, type: TextInputType.emailAddress, auto: const [AutofillHints.email]);
    final up = v == _A.create;
    final rule = Container(height: 1, color: wash(.18));
    return Screen(
      esc: false,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Backdrop(
            behind: const PosterWall(),
            phoneArt: up || v == _A.signIn ? 420 : 620,
            width: wide,
            child: AutofillGroup(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: switch (v) {
                  _A.signIn || _A.create => [
                    h(up ? 'Create your account' : 'Welcome back'),
                    const SizedBox(height: 18),
                    Seg(const ['Sign in', 'Create account'], up ? 'Create account' : 'Sign in', (x) => to(x == 'Sign in' ? _A.signIn : _A.create), fill: true, tint: const Color(0x804a4c58), h: p ? 40 : 34, fs: 14),
                    if (form.isNotEmpty) _box([T(form, z: 14, c: errorText), if (wrong) ...[const T('Try again, or', z: 14, c: errorText), _link('reset your password', () => to(_A.forgot))]]),
                    if (taken) _box([const T('This email already has an account.', z: 14, c: errorText), _link('Sign in instead', () => to(_A.signIn))]),
                    const SizedBox(height: 4),
                    if (up) _in('Your name', name, eName, auto: const [AutofillHints.name]),
                    mail,
                    _in('Password', pw, ePw, pass: true, auto: [up ? AutofillHints.newPassword : AutofillHints.password]),
                    if (up && ePw.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Row(spacing: 6, children: [if (pw.text.length >= 8) const Ic('check', size: 15, stroke: 2.4), const T('At least 8 characters', z: 13, c: Color(0xffd5d6db))]),
                      ),
                    if (!up) Align(alignment: Alignment.centerRight, child: Btn('Forgot password?', look: Look.bare, h: p ? 44 : 36, px: 2, fs: 13, onTap: () => to(_A.forgot))),
                    SizedBox(height: up ? 20 : 8),
                    _wide(busy ? (up ? 'Creating your account…' : 'Signing in…') : up ? 'Create account' : 'Sign in', send),
                    // Google's page needs a browser, which TVs don't have.
                    if (!isTv) Padding(
                      padding: EdgeInsets.symmetric(vertical: 14),
                      child: Row(spacing: 14, children: [Expanded(child: rule), const T('or', z: 13, c: Color(0xffd5d6db)), Expanded(child: rule)]),
                    ),
                    if (!isTv) Tap(
                      r: 26,
                      label: 'Continue with Google',
                      onTap: google,
                      child: Glass(r: 26, tint: field, child: SizedBox(height: tall, child: Row(mainAxisAlignment: MainAxisAlignment.center, spacing: 10, children: [googleMark(), const T('Continue with Google', z: 15, w: 600)]))),
                    ),
                  ],
                  _A.forgot => [back, const SizedBox(height: 8), h('Reset your password'), para('Enter your email and we’ll send you a code to choose a new one.', top: 10, z: 15), if (form.isNotEmpty) _box([T(form, z: 14, c: errorText)]), const SizedBox(height: 8), mail, const SizedBox(height: 20), _wide(busy ? 'Sending…' : 'Send code', send)],
                  _A.confirm || _A.reset => [
                    back,
                    const SizedBox(height: 12),
                    const Align(alignment: Alignment.centerLeft, child: Ic('mail', size: 34, stroke: 1.5)),
                    const SizedBox(height: 14),
                    h('Check your email'),
                    para(v == _A.confirm ? tx('We sent a code to ${email.text.trim()}. It can take a minute, so check spam too.', '验证码已发送到 ${email.text.trim()}。可能需要一分钟，也请查看垃圾邮件。') : tx('If ${email.text.trim()} has an account, a code is on its way. It can take a minute, so check spam too.', '如果 ${email.text.trim()} 已注册，验证码很快就会送达。可能需要一分钟，也请查看垃圾邮件。'), top: 10, z: 15),
                    if (form.isNotEmpty) _box([T(form, z: 14, c: errorText)]),
                    _in('Code', code, eCode, type: TextInputType.number, auto: const [AutofillHints.oneTimeCode]),
                    if (v == _A.reset) _in('New password', pw, ePw, pass: true, auto: const [AutofillHints.newPassword]),
                    const SizedBox(height: 20),
                    _wide(busy ? 'Checking…' : v == _A.confirm ? 'Confirm' : 'Save and sign in', send),
                    const SizedBox(height: 12),
                    if (again) SizedBox(height: tall, child: const Row(mainAxisAlignment: MainAxisAlignment.center, spacing: 8, children: [Ic('check', size: 18, stroke: 2.4), T('Sent again', z: 15, w: 600)])) else _wide('Send it again', resend, look: Look.glass),
                  ],
                  _A.done => [
                    h(tx('You’re in${name.text.trim().isEmpty ? '' : ', ${name.text.trim()}'}', '${name.text.trim().isEmpty ? '' : '${name.text.trim()}，'}欢迎加入')),
                    para('Your account is ready. Find something for tonight.', top: 10, z: 15),
                    const SizedBox(height: 24),
                    _wide('Start watching', account.enter, icon: 'play'),
                  ],
                },
              ),
            ),
          ),
          topLogo(context, h: 24),
        ],
      ),
    );
  }
}

/// A tilted wall of what's popular now. Stays a plain red glow until it loads, or offline.
class PosterWall extends StatefulWidget {
  const PosterWall({super.key, this.tile, this.drift});

  /// How wide each poster is. Setting it leaves out the shade the sign-in form needs.
  final double? tile;

  /// Slides the rows slowly past each other.
  final Animation<double>? drift;
  @override
  State<PosterWall> createState() => _PosterWallState();
}

class _PosterWallState extends State<PosterWall> {
  static const home = {'page': 'home'};
  static const tilt = -.14;

  @override
  void initState() {
    super.initState();
    api.get(home).ignore();
  }

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: widget.tile != null ? const BoxDecoration() : const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xff4a0d16), bg])),
    child: ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final d = api.peek(home);
        final pics = {
          for (final s in const ['popular', 'movies', 'top', 'episodes'])
            for (final t in titlesIn(d?[s])) if (t.poster.isNotEmpty) t.poster,
        }.toList();
        if (pics.isEmpty) return const SizedBox.expand();
        return LayoutBuilder(
          builder: (_, b) {
            final drift = widget.drift, w = widget.tile ?? (Fit(context).phone ? 112.0 : 196.0), h = w * 1.5, gap = w * .08;
            // Big enough that no corner shows once it is tilted.
            final wide = b.maxWidth * cos(tilt) + b.maxHeight * sin(-tilt) + (drift == null ? 0 : 140), high = b.maxHeight * cos(tilt) + b.maxWidth * sin(-tilt);
            final cols = (wide / (w + gap)).ceil() + 1, rows = (high / (h + gap)).ceil();
final f = Fit(context), form = (f.desk ? 96 : 48) + _AuthState.wide;
            return Stack(
              fit: StackFit.expand,
              children: [
                ClipRect(
                  child: OverflowBox(
                    maxWidth: double.infinity,
                    maxHeight: double.infinity,
                    child: Transform.rotate(
                      angle: tilt,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        spacing: gap,
                        children: [
                          for (var r = 0; r < rows; r++)
                            AnimatedBuilder(
                              animation: drift ?? kAlwaysDismissedAnimation,
                              builder: (_, row) => Transform.translate(offset: Offset((r.isOdd ? 1 : -1) * (w / 4 + (drift == null ? 0 : 140 * drift.value - 70)), 0), child: row),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                spacing: gap,
                                children: [
                                  for (var c = 0; c < cols; c++)
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(w * .07),
                                      child: SizedBox(width: w, height: h, child: ColoredBox(color: const Color(0x14ffffff), child: netImage(pics[(r * cols + c) % pics.length], 'w342', const SizedBox()))),
                                    ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (widget.tile == null) ColoredBox(color: shade(.22)),
                // Dark under the logo and the form, wherever the window's edge is.
                if (widget.tile != null)
                  const SizedBox()
                else if (f.phone)
                  DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, stops: const [0, .15, .36, .5, .7], colors: [shade(.85), shade(.7), shade(0), shade(0), shade(.8)])))
                else
                  Align(
                    alignment: Alignment.centerLeft,
                    child: SizedBox(
                      width: form + 200,
                      height: double.infinity,
                      child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(stops: [0, form / (form + 200), 1], colors: [shade(.8), shade(.72), shade(0)]))),
                    ),
                  ),
              ],
            );
          },
        );
      },
    ),
  );
}
