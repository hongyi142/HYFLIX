import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/cupertino.dart' show CupertinoPageRoute;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show TapGestureRecognizer;
import 'package:flutter/material.dart' hide Title;
import 'package:flutter/services.dart';
import 'data.dart';
import 'icons.dart';
import 'playback_resources.dart';
import 'remote.dart';
import 'state.dart';
import 'words.dart';

export 'icons.dart';
export 'words.dart';

// ---------- Colour and type

const bg = Color(0xff08090c), panel = Color(0xff17181d), ink = Color(0xff0b0b0d);
const white = Color(0xffffffff), mute = Color(0xffb9bac1), soft = Color(0xffe6e7eb);
const red = Color(0xffff3b44), brand = Color(0xffc81e2a), errorText = Color(0xffffb3b7);
Color wash(double o) => white.withValues(alpha: o);
Color shade(double o) => bg.withValues(alpha: o);

TextStyle ts(double size, {int w = 500, Color c = white, double ls = 0, double? h, List<Shadow>? sh}) => TextStyle(
  fontFamily: 'Inter',
  fontFamilyFallback: const ['PingFang SC', 'Microsoft YaHei', 'Noto Sans CJK SC', 'Malgun Gothic', 'Yu Gothic'],
  fontSize: size,
  fontWeight: FontWeight.values[(w ~/ 100) - 1],
  fontVariations: [FontVariation('wght', w.toDouble()), FontVariation('opsz', size.clamp(14, 32))],
  color: c,
  letterSpacing: ls * size,
  height: h,
  shadows: sh,
);

class T extends StatelessWidget {
  const T(this.text, {super.key, this.z = 15, this.w = 500, this.c = white, this.ls = 0, this.h, this.lines, this.a, this.raw = false});
  final String text;
  final double z, ls;
  final int w;
  final Color c;
  final double? h;
  final int? lines;
  final TextAlign? a;

  /// Names and messages people wrote, shown exactly as they are.
  final bool raw;

  // Chinese characters touch when they are set as tight as Latin headings.
  @override
  Widget build(BuildContext context) => Text(raw ? text : tr(text, context), style: ts(z, w: w, c: c, ls: zh ? 0 : ls, h: h), maxLines: lines, overflow: lines == null ? null : TextOverflow.ellipsis, textAlign: a);
}

/// Page title, section title.
Widget h1(String t, double z, {TextAlign? a}) => Semantics(header: true, child: T(t, z: z, w: 700, ls: -.025, h: 1.08, a: a));

/// A title's name. Long ones get smaller, so three lines are always enough.
Widget nameOf(Title t, double z, {TextAlign? a}) {
  final n = t.name.runes.fold(0.0, (n, r) => n + (r > 0x2e7f ? 1.8 : 1));
  return Semantics(header: true, child: T(t.name, raw: true, z: z * (n > 44 ? .5 : n > 28 ? .62 : n > 17 ? .8 : 1), w: 700, ls: -.03, h: 1.06, lines: 3, a: a));
}

Widget h2(String t, [double z = 22]) => Semantics(header: true, child: T(t, z: z, w: 700, ls: -.015, h: 1.2, lines: 1));

// ---------- Layout

/// In a browser, the computer or phone it runs on.
bool get isDesktopOs => isTv ? false : kIsWeb ? const {TargetPlatform.windows, TargetPlatform.macOS, TargetPlatform.linux}.contains(defaultTargetPlatform) : Platform.isWindows || Platform.isMacOS || Platform.isLinux;

/// Everything after signing in is drawn at this size, like zooming a web page.
/// A mouse needs less room than a thumb. Tests change it to try both.
double zoom = isDesktopOs ? .87 : 1;

/// Lays [child] out in a window that much larger, then shrinks it to fit.
class Zoom extends StatelessWidget {
  const Zoom(this.z, {super.key, required this.child});
  final double z;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final m = MediaQuery.of(context);
    return FittedBox(
      fit: BoxFit.fill,
      child: SizedBox.fromSize(
        size: m.size / z,
        child: MediaQuery(data: m.copyWith(size: m.size / z, padding: m.padding / z, viewPadding: m.viewPadding / z, viewInsets: m.viewInsets / z), child: child),
      ),
    );
  }
}

/// Phone and tablet use the touch layout with a tab bar, desktop has the top menu.
class Fit {
  Fit(BuildContext c) : size = MediaQuery.sizeOf(c), pads = MediaQuery.paddingOf(c);
  final Size size;
  final EdgeInsets pads;
  double get w => size.width;
  bool get desk => w >= 1024;
  bool get phone => w < 600;
  double get x => phone ? 20 : desk ? 48 : 36;
  X pick<X>(X p, X d, [X? tablet]) => desk ? d : phone ? p : tablet ?? p;

  /// Safe top inset for floating chrome. The design's phone frame has 54.
  double get top => math.max(pads.top, desk ? 0 : 20);
}

bool still(BuildContext c) => MediaQuery.disableAnimationsOf(c);
Duration ms(BuildContext c, int v) => still(c) ? Duration.zero : Duration(milliseconds: v);
const settle = Cubic(.22, 1, .36, 1);

/// CSS-style object-position, in percent.
Alignment at(double x, [double y = 50]) => Alignment(x / 50 - 1, y / 50 - 1);

/// A title's picture: wide, or [tall] for posters, or an episode's [still].
/// Names without a number are drawings that ship with the app.
class Art extends StatelessWidget {
  const Art(this.k, {super.key, this.pos, this.big = false, this.tall = false, this.still});
  final String k;
  final Alignment? pos;
  final bool big, tall;
  final String? still;

  static final _real = RegExp(r'^[mt]\d+$');

  @override
  Widget build(BuildContext context) {
    if (!_real.hasMatch(k)) {
      return SizedBox.expand(child: Image.asset('assets/sample/$k.png', fit: BoxFit.cover, alignment: pos ?? at(k == 'rail' ? 22 : 78), cacheWidth: big ? null : 960, excludeFromSemantics: true, gaplessPlayback: true));
    }
    final t = titleOf(k);
    final (path, size) = still != null && still!.isNotEmpty
        ? (still!, big ? 'original' : 'w300')
        : (tall && t.poster.isNotEmpty) || t.wide.isEmpty
        ? (t.poster, big ? 'w780' : 'w500')
        : (t.wide, big ? 'w1280' : 'w780');
    return SizedBox.expand(
      child: ColoredBox(
        color: const Color(0xff1b1c22),
        // shortcut: pictures are kept only while the app is open, save them to disk for offline use with real downloads.
        child: path.isEmpty ? _none(t) : !big && budget == PlaybackBudget.low
            ? LayoutBuilder(builder: (context, bounds) {
                final pixels = bounds.maxWidth * MediaQuery.devicePixelRatioOf(context);
                return netImage(path, size, _none(t), width: pixels.isFinite && pixels > 0 ? pixels.ceil() : null);
              })
            : netImage(path, size, _none(t)),
      ),
    );
  }

  Widget _none(Title t) => big || !t.known ? const SizedBox() : const Center(child: Ic('film', size: 30, color: Color(0xff6d6f79)));
}

/// A TMDB picture that fades in, or [none] when it can't be loaded.
Widget netImage(String path, String size, Widget none, {int? width}) => Image.network(
  'https://image.tmdb.org/t/p/$size$path',
  cacheWidth: width,
  fit: BoxFit.cover,
  excludeFromSemantics: true,
  gaplessPlayback: true,
  errorBuilder: (_, _, _) => none,
  frameBuilder: (c, child, frame, now) => now ? child : AnimatedOpacity(opacity: frame == null ? 0 : 1, duration: ms(c, 300), child: child),
);

Widget logo(double h) => Image.asset('assets/logo.png', height: h, semanticLabel: 'HYFLIX', filterQuality: FilterQuality.medium);

/// Gradient over artwork. Stops run from [from] to [to], as fractions.
class Scrim extends StatelessWidget {
  const Scrim(this.stops, {super.key, this.across = false, this.down = false});
  final List<(double, Color)> stops;
  final bool across, down;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: across ? Alignment.centerLeft : down ? Alignment.topCenter : Alignment.bottomCenter,
          end: across ? Alignment.centerRight : down ? Alignment.bottomCenter : Alignment.topCenter,
          colors: [for (final (_, c) in stops) c],
          stops: [for (final (at, _) in stops) at],
        ),
      ),
      child: const SizedBox.expand(),
    ),
  );
}

// ---------- Press, buttons and glass

/// Anything you can press. Shrinks the moment it is touched, shows a ring when
/// reached by keyboard, and lifts under the mouse when [lift] is set.
class Tap extends StatefulWidget {
  const Tap({super.key, required this.child, required this.onTap, this.label, this.r = 22, this.lift = false, this.on, this.onHover, this.toggled, this.ringH, this.main = false, this.focus});
  final Widget child;

  /// What the page is for. A TV remote starts there.
  final bool main;
  final FocusNode? focus;
  final VoidCallback? onTap;
  final String? label;
  final double r;
  final bool lift;
  final bool? on, toggled;
  final ValueChanged<bool>? onHover;

  /// How far down the keyboard outline goes, to leave out a caption. 0 when the child draws its own.
  final double? ringH;

  @override
  State<Tap> createState() => _TapState();
}

class _TapState extends State<Tap> {
  late final _spot = Reach();
  FocusNode? _node;

  @override
  void initState() {
    super.initState();
    if (isTv) _node = (widget.focus ?? _spot)..addListener(_reached);
  }

  @override
  void dispose() {
    _node?.removeListener(_reached);
    if (isTv) _spot.dispose();
    super.dispose();
  }

  /// A card with buttons in it is only outlined while the remote is on the card itself.
  void _reached() {
    if (mounted && ring != _node!.hasPrimaryFocus) _outline(!ring);
  }

  void _outline(bool v) {
    setState(() => ring = v);
    if (!v) return;
    // Flutter scrolls the card flush against the edge. Leave the page's margin, so the outline shows too.
    final box = context.findRenderObject()! as RenderBox;
    box.showOnScreen(rect: (isTv ? const EdgeInsets.fromLTRB(48, 150, 48, 48) : const EdgeInsets.symmetric(horizontal: 48, vertical: 16)).inflateRect(Offset.zero & box.size));
  }

  bool down = false, ring = false, over = false;
  Offset? from;

  void _down(bool v) {
    if (down != v && mounted) setState(() => down = v);
  }

  @override
  Widget build(BuildContext context) {
    final live = widget.onTap != null, node = _node ?? widget.focus;
    if (node is Reach) {
      node
        ..main = widget.main
        ..on = widget.on ?? false;
    }
    final scale = still(context)
        ? 1.0
        : down
        ? .97
        : (over || isTv && ring) && widget.lift
        ? 1.035
        : 1.0;
    return Semantics(
      button: true,
      enabled: live,
      label: widget.label == null ? null : tr(widget.label!, context),
      selected: widget.on,
      toggled: widget.toggled,
      excludeSemantics: widget.label != null,
      onTap: widget.onTap,
      child: FocusableActionDetector(
        enabled: live,
        focusNode: node,
        mouseCursor: live ? SystemMouseCursors.click : MouseCursor.defer,
        onShowFocusHighlight: isTv ? null : _outline,
        onFocusChange: (v) => v ? widget.onHover?.call(true) : null,
        onShowHoverHighlight: (v) {
          setState(() => over = v);
          widget.onHover?.call(v);
        },
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onTap?.call();
              return null;
            },
          ),
        },
        child: Listener(
          onPointerDown: live
              ? (e) {
                  from = e.position;
                  _down(true);
                }
              : null,
          onPointerMove: (e) {
            if (down && (e.position - from!).distance > 40) _down(false);
          },
          onPointerUp: (_) => _down(false),
          onPointerCancel: (_) => _down(false),
          child: RawGestureDetector(
            behavior: HitTestBehavior.opaque,
            // A finger may slide this far, as on an iPhone. Scrolling still wins where the page scrolls.
            gestures: {
              if (live)
                TapGestureRecognizer: GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                  () => TapGestureRecognizer(preAcceptSlopTolerance: 40, postAcceptSlopTolerance: 40),
                  (r) => r
                    ..onTap = widget.onTap
                    ..onTapCancel = () => _down(false),
                ),
            },
            child: AnimatedScale(
              scale: scale,
              duration: Duration(milliseconds: down ? 90 : 300),
              curve: settle,
              child: CustomPaint(foregroundPainter: ring && widget.ringH != 0 ? _Ring(widget.r, widget.ringH) : null, child: widget.child),
            ),
          ),
        ),
      ),
    );
  }
}

class _Ring extends CustomPainter {
  _Ring(this.r, this.h);
  final double r;
  final double? h;
  @override
  void paint(Canvas c, Size s) => c.drawRRect(
    RRect.fromRectAndRadius((Offset.zero & Size(s.width, h ?? s.height)).inflate(4.5), Radius.circular(r + 4.5)),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = white,
  );
  @override
  bool shouldRepaint(_Ring o) => o.r != r || o.h != h;
}

/// Builds again when something in the app changes, but not while its page is out of sight:
/// then it waits until it shows, and only if something did change.
class Live extends StatefulWidget {
  const Live(this.builder, {super.key, this.also});
  final WidgetBuilder builder;
  final Listenable? also;
  @override
  State<Live> createState() => _LiveState();
}

class _LiveState extends State<Live> {
  Widget? made;
  int version = -1;
  bool shows = true;

  @override
  void initState() {
    super.initState();
    app.addListener(_app);
    widget.also?.addListener(_also);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    shows = TickerMode.valuesOf(context).enabled;
  }

  @override
  void didUpdateWidget(Live was) {
    super.didUpdateWidget(was);
    was.also?.removeListener(_also);
    widget.also?.addListener(_also);
    made = null;
  }

  @override
  void dispose() {
    app.removeListener(_app);
    widget.also?.removeListener(_also);
    super.dispose();
  }

  void _app() {
    if (version != app.version) _also();
  }

  void _also() {
    made = null;
    if (shows) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    // Handing back the same widget keeps Flutter from building the page again.
    if (made != null) return made!;
    version = app.version;
    return made = Builder(builder: widget.builder);
  }
}

/// Floating glass. [heavy] is for panels and notices with text on them.
/// Turns solid when the system asks for high contrast.
class Glass extends StatelessWidget {
  const Glass({super.key, required this.child, this.r = 24, this.heavy = false, this.tint});
  final Widget child;
  final double r;
  final bool heavy;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final solid = MediaQuery.highContrastOf(context);
    final body = DecoratedBox(
      decoration: BoxDecoration(
        color: solid ? const Color(0xff1c1c20) : tint ?? (heavy ? const Color(0xe61a1a1f) : const Color(0x941c1c20)),
        borderRadius: BorderRadius.circular(r),
        border: Border.all(color: wash(solid ? .5 : .13)),
      ),
      child: child,
    );
    return CustomPaint(
      painter: _Under(r, BoxShadow(color: Color.fromRGBO(0, 0, 0, heavy ? .5 : .32), blurRadius: heavy ? 60 : 34, offset: Offset(0, heavy ? 24 : 12))),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(r),
        child: solid ? body : BackdropFilter(filter: ImageFilter.blur(sigmaX: heavy ? 18 : 14, sigmaY: heavy ? 18 : 14), child: body),
      ),
    );
  }
}

/// A shadow around glass but not behind it, where it would show through.
/// BlurStyle.outer can't do this: it cuts the hole where the shadow is, not where the glass is.
class _Under extends CustomPainter {
  const _Under(this.r, this.shadow);
  final double r;
  final BoxShadow shadow;
  @override
  void paint(Canvas c, Size s) {
    final glass = RRect.fromRectAndRadius(Offset.zero & s, Radius.circular(r));
    c
      ..save()
      ..clipPath(Path()
        ..fillType = PathFillType.evenOdd
        ..addRect((Offset.zero & s).inflate(shadow.blurRadius * 2 + shadow.offset.dy))
        ..addRRect(glass))
      ..drawRRect(glass.shift(shadow.offset), shadow.toPaint())
      ..restore();
  }

  @override
  bool shouldRepaint(_Under o) => o.r != r || o.shadow != shadow;
}

enum Look { white, grey, glass, bare, red }

class Btn extends StatelessWidget {
  const Btn(this.text, {super.key, this.icon, this.onTap, this.look = Look.grey, this.h = 48, this.label, this.trail, this.px, this.fs, this.dim = false, this.on});
  final String text;
  final String? icon, label, trail;
  final VoidCallback? onTap;
  final Look look;
  final double h;
  final double? px, fs;
  final bool dim;
  final bool? on;

  @override
  Widget build(BuildContext context) {
    final fg = look == Look.white ? ink : white, z = fs ?? (h < 48 ? 15.0 : h > 50 ? 17.0 : 16.0);
    final pad = px ?? (h < 48 ? 18.0 : 24.0);
    Widget b = ConstrainedBox(
      constraints: BoxConstraints(minHeight: h, minWidth: h),
      child: Padding(
        padding: text.isEmpty ? EdgeInsets.zero : EdgeInsets.fromLTRB(icon == null ? pad : pad - 5, 0, trail == null ? pad : pad - 6, 0),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) Ic(icon!, color: fg, size: text.isEmpty ? 22 : 20, stroke: text.isEmpty ? 2 : 1.8),
            if (icon != null && text.isNotEmpty) const SizedBox(width: 8),
            if (text.isNotEmpty) Flexible(child: T(text, z: z, w: 600, c: fg, lines: 1)),
            if (trail != null) ...[const SizedBox(width: 6), Ic(trail!, color: fg, size: 18)],
          ],
        ),
      ),
    );
    final r = h / 2;
    b = look == Look.glass
        ? Glass(r: r, child: b)
        : DecoratedBox(
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(r), color: switch (look) { Look.white => white, Look.red => brand, Look.bare => null, _ => wash(.16) }),
            child: b,
          );
    return Opacity(opacity: dim ? .5 : 1, child: Tap(main: look == Look.white, onTap: onTap, r: r, label: label ?? (text.isEmpty ? null : text), on: on, child: b));
  }
}

/// Icon-only button with a name for screen readers and a tooltip.
class Round extends StatelessWidget {
  const Round(this.icon, this.label, this.onTap, {super.key, this.look = Look.glass, this.s = 48});
  final String icon, label;
  final VoidCallback? onTap;
  final Look look;
  final double s;
  @override
  Widget build(BuildContext context) => Tooltip(
    message: tr(label, context),
    excludeFromSemantics: true,
    child: Btn('', icon: icon, label: label, onTap: onTap, look: look, h: s),
  );
}

Widget backTo(String t, VoidCallback onTap, {double z = 15}) => Tap(
  label: t == 'Back' ? t : tx('Back to $t', '返回${tr(t)}'),
  onTap: onTap,
  child: SizedBox(
    height: 44,
    child: Row(mainAxisSize: MainAxisSize.min, children: [Ic('back', size: z + 5), const SizedBox(width: 4), T(t, z: z, w: 600), const SizedBox(width: 10)]),
  ),
);

/// Choose one of a few. White marks the choice.
class Seg extends StatelessWidget {
  const Seg(this.items, this.value, this.onPick, {super.key, this.h = 44, this.fill = false, this.px = 18, this.tint, this.fs = 15, this.r});
  final List<String> items;
  final String value;
  final ValueChanged<String> onPick;
  final double h, px, fs;
  final bool fill;
  final Color? tint;
  final double? r;

  @override
  Widget build(BuildContext context) {
    final rad = r ?? h / 2;
    Widget one(String v) {
      final on = v == value;
      return Tap(
        r: rad,
        on: on,
        label: v,
        onTap: () => onPick(v),
        child: AnimatedContainer(
          duration: ms(context, 180),
          height: h,
          alignment: Alignment.center,
          padding: EdgeInsets.symmetric(horizontal: fill ? 4 : px),
          decoration: BoxDecoration(color: on ? wash(.92) : wash(0), borderRadius: BorderRadius.circular(rad)),
          child: T(v, z: fs, w: 600, c: on ? ink : white, lines: 1),
        ),
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(color: tint ?? wash(.1), borderRadius: BorderRadius.circular(rad + 4)),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Row(mainAxisSize: fill ? MainAxisSize.max : MainAxisSize.min, children: [for (final v in items) fill ? Expanded(child: one(v)) : one(v)]),
      ),
    );
  }
}

class Chips extends StatelessWidget {
  const Chips(this.items, this.isOn, this.onPick, {super.key, this.pad = EdgeInsets.zero, this.gap = 8, this.solid = false, this.h = 44, this.px = 18});
  final List<String> items;
  final bool Function(String) isOn;
  final ValueChanged<String> onPick;
  final EdgeInsets pad;
  final double gap, h, px;

  /// White when chosen and bare otherwise, for dense filter rows.
  final bool solid;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    clipBehavior: Clip.none,
    padding: pad,
    child: Row(
      spacing: gap,
      children: [
        for (final v in items)
          Tap(
            r: h / 2,
            on: isOn(v),
            label: v,
            onTap: () => onPick(v),
            child: AnimatedContainer(
              duration: ms(context, 150),
              height: h,
              alignment: Alignment.center,
              padding: EdgeInsets.symmetric(horizontal: px),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(h / 2), color: solid ? wash(isOn(v) ? 1 : 0) : wash(isOn(v) ? .24 : .09)),
              child: T(v, w: solid && !isOn(v) ? 500 : 600, c: solid && isOn(v) ? ink : white),
            ),
          ),
      ],
    ),
  );
}

class Switcher extends StatelessWidget {
  const Switcher(this.label, this.on, this.onChange, {super.key});
  final String label;
  final bool on;
  final ValueChanged<bool> onChange;
  @override
  Widget build(BuildContext context) => Tap(
    label: label,
    toggled: on,
    r: 16,
    onTap: () => onChange(!on),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: AnimatedContainer(
        duration: ms(context, 200),
        width: 52,
        height: 32,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(color: on ? white : wash(.24), borderRadius: BorderRadius.circular(16)),
        child: AnimatedAlign(
          duration: ms(context, 250),
          curve: settle,
          alignment: on ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(width: 28, height: 28, decoration: BoxDecoration(color: on ? ink : white, shape: BoxShape.circle)),
        ),
      ),
    ),
  );
}

Widget bar(double p, {double o = .4}) => ClipRRect(
  borderRadius: BorderRadius.circular(2),
  child: SizedBox(
    height: 4,
    child: ColoredBox(
      color: wash(o),
      child: Align(alignment: Alignment.centerLeft, child: FractionallySizedBox(widthFactor: (p / 100).clamp(0, 1), child: const ColoredBox(color: red, child: SizedBox.expand()))),
    ),
  ),
);

Widget errorLine(String t) => Semantics(
  liveRegion: true,
  child: Padding(
    padding: const EdgeInsets.only(top: 9),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [const Ic('warn', size: 18, stroke: 2, color: errorText), const SizedBox(width: 6), Expanded(child: T(t, c: errorText, h: 1.3))]),
  ),
);

class Field extends StatelessWidget {
  const Field(this.label, {super.key, this.ctrl, this.hint, this.error, this.hide = false, this.trail, this.onChange, this.onSubmit, this.auto, this.type, this.h = 52, this.r = 16, this.tint, this.name, this.lead, this.fs = 17, this.formats, this.focus = false, this.stay = false, this.ls = 0, this.w = 500});
  final String? label, hint, error, name;

  /// Enter leaves the cursor here, as in a chat.
  final bool stay;
  final TextEditingController? ctrl;
  final bool hide, focus;
  final Widget? trail, lead;
  final ValueChanged<String>? onChange, onSubmit;
  final List<String>? auto;
  final TextInputType? type;
  final double h, r, fs, ls;
  final int w;
  final Color? tint;
  final List<TextInputFormatter>? formats;

  @override
  Widget build(BuildContext context) => isTv
      ? Typed(
          spot: (node, open, child) => Tap(focus: node, main: focus, r: r, ringH: 0, label: name ?? label, onTap: open, child: _column(context, child)),
          box: (node, done, ring) => _text(context, node, done, ring),
        )
      : _column(context, _text(context));

  Widget _column(BuildContext context, Widget text) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      if (label != null) Padding(padding: const EdgeInsets.only(bottom: 7), child: ExcludeSemantics(child: T(label!, z: fs < 16 ? 13 : 15, w: 600))),
      SizedBox(
        height: h,
        child: text,
      ),
      if (error != null && error!.isNotEmpty) errorLine(error!),
    ],
  );

  Widget _text(BuildContext context, [FocusNode? node, VoidCallback? done, bool ring = false]) => Semantics(
          label: tr(name ?? label ?? '', context),
          child: TextField(
            controller: ctrl,
            focusNode: node,
            obscureText: hide,
            autofocus: focus && node == null,
            onChanged: onChange,
            onEditingComplete: stay && done == null ? ctrl?.clearComposing : null,
            onSubmitted: done == null ? onSubmit : (v) {
              done();
              onSubmit?.call(v);
            },
            autofillHints: auto,
            keyboardType: type,
            inputFormatters: formats,
            autocorrect: !(hide || type == TextInputType.emailAddress || type == TextInputType.url),
            style: ts(fs, w: w, ls: ls),
            cursorColor: white,
            textAlignVertical: TextAlignVertical.center,
            decoration: InputDecoration(
              hintText: hint == null ? null : tr(hint!, context),
              hintStyle: ts(fs, c: const Color(0xffa9abb3)),
              filled: true,
              fillColor: tint ?? const Color(0x9e4a4c58),
              hoverColor: Colors.transparent,
              constraints: BoxConstraints(minHeight: h),
              contentPadding: EdgeInsets.symmetric(horizontal: r > 20 ? 22 : 16),
              prefixIcon: lead,
              suffixIcon: trail,
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(r), borderSide: ring ? const BorderSide(color: white, width: 3) : error == null ? BorderSide(color: wash(.0), width: 0) : const BorderSide(color: errorText, width: 2)),
              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(r), borderSide: const BorderSide(color: white, width: 2)),
            ),
          ),
        );
}

Widget searchField(TextEditingController c, {double h = 60, String hint = 'Titles, people', bool focus = false}) => ValueListenableBuilder(
  valueListenable: c,
  builder: (_, v, _) => Field(
    null,
    name: 'Search',
    ctrl: c,
    hint: hint,
    h: h,
    r: h / 2,
    fs: h > 50 ? 19 : 17,
    focus: focus,
    tint: wash(.1),
    lead: const Padding(padding: EdgeInsets.fromLTRB(20, 0, 12, 0), child: Ic('search', size: 22, color: Color(0xffd5d6db))),
    trail: v.text.isEmpty ? null : Padding(padding: const EdgeInsets.only(right: 6), child: Btn('Clear', look: Look.bare, h: 44, px: 12, onTap: c.clear)),
  ),
);

// ---------- Cards and shelves

Widget frame(Widget child, double h, {double r = 14, double? w}) => ClipRRect(
  borderRadius: BorderRadius.circular(r),
  child: SizedBox(height: h, width: w, child: child),
);

/// Progress over artwork, with a little shade so it always shows.
List<Widget> progressOver(double p, {double inset = 12}) => [
  const Positioned(left: 0, right: 0, bottom: 0, height: 54, child: Scrim([(0, Color(0x8c000000)), (1, Color(0x00000000))])),
  Positioned(left: inset, right: inset, bottom: inset, child: bar(p)),
];

/// Keeps a card's place empty until it comes near the screen, then builds it for good.
/// Rows and pages hold far more cards than fit, and building them all at once freezes a phone.
/// A TV remote and screen readers look for cards out of sight, so there they are always built.
class Near extends StatefulWidget {
  const Near({super.key, required this.w, required this.h, required this.child});
  final double w, h;
  final Widget child;
  @override
  State<Near> createState() => _NearState();
}

class _NearState extends State<Near> {
  bool near = isTv;

  @override
  Widget build(BuildContext context) {
    if (near || MediaQuery.accessibleNavigationOf(context)) return widget.child;
    return CustomPaint(size: Size(widget.w, widget.h), painter: _Nearby(MediaQuery.sizeOf(context), _come));
  }

  void _come() => WidgetsBinding.instance.addPostFrameCallback((_) => mounted && !near ? setState(() => near = true) : null);
}

/// Scrolling paints the whole page again, so this hears of every move.
class _Nearby extends CustomPainter {
  const _Nearby(this.screen, this.come);
  final Size screen;
  final VoidCallback come;

  @override
  void paint(Canvas c, Size s) {
    final m = c.getTransform(), at = Offset(m[12], m[13]) / m[0];
    if (((-const Offset(300, 500)) & Size(screen.width + 600, screen.height + 1000)).overlaps(at & s)) come();
  }

  @override
  bool shouldRepaint(_Nearby o) => o.screen != screen;
}

/// Scrolling that takes taps again once it has nearly stopped. While it is fast, a tap only stops it.
class Glide extends ScrollController {
  @override
  ScrollPosition createScrollPosition(ScrollPhysics physics, ScrollContext context, ScrollPosition? oldPosition) =>
      _GlidePosition(physics: physics, context: context, initialPixels: initialScrollOffset, keepScrollOffset: keepScrollOffset, oldPosition: oldPosition, debugLabel: debugLabel);
}

class _GlidePosition extends ScrollPositionWithSingleContext {
  _GlidePosition({required super.physics, required super.context, super.initialPixels, super.keepScrollOffset, super.oldPosition, super.debugLabel});

  @override
  double setPixels(double to) {
    final over = super.setPixels(to);
    if (activity case BallisticScrollActivity a) context.setIgnorePointer(a.velocity.abs() > 250);
    return over;
  }
}

class Poster extends StatelessWidget {
  const Poster(this.t, {super.key, required this.w, required this.h, this.cap, this.rank, this.fs = 15, this.right});
  final Title t;
  final double w, h, fs;
  final String? cap, right;
  final int? rank;

  @override
  Widget build(BuildContext context) => Near(w: w, h: h + (rank != null ? 52 : cap != null ? 50 : 30), child: SizedBox(
    width: w,
    child: Tap(
      lift: true,
      r: 14,
      ringH: h,
      label: [if (rank != null) tx('Number $rank', '第 $rank 名'), t.name, ?cap, if (right != null) tx('rated $right', '评分 $right')].join(', '),
      onTap: () => openTitle(context, t.k),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          frame(Art(t.k, tall: true), h, w: w),
          const SizedBox(height: 10),
          Row(
            children: [
              if (rank != null) ...[T('$rank', z: fs > 14 ? 42 : 34, w: 800, ls: -.05, h: 1), const SizedBox(width: 11)],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    T(t.name, raw: true, z: fs, w: 600, lines: 1, h: 1.3),
                    if (cap != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Row(
                          children: [
                            Expanded(child: T(cap!, z: fs > 14 ? 14 : 13, c: mute, lines: 1)),
                            if (right != null) T(right!, z: 13, w: 600),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  ));
}

class Wide extends StatelessWidget {
  const Wide(this.k, this.cap, {super.key, required this.w, required this.h, this.progress, this.onTap, this.name});
  final String k, cap;
  final String? name;
  final double w, h;
  final double? progress;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Near(w: w, h: h + 50, child: SizedBox(
    width: w,
    child: Tap(
      lift: true,
      r: 14,
      ringH: h,
      label: '${name ?? titleOf(k).name}, $cap',
      onTap: onTap ?? () => openTitle(context, k),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          frame(Stack(fit: StackFit.expand, children: [Art(k), if (progress != null) ...progressOver(progress!)]), h, w: w),
          const SizedBox(height: 10),
          T(name ?? titleOf(k).name, raw: true, w: 600, lines: 1, h: 1.3),
          const SizedBox(height: 2),
          T(cap, z: 14, c: mute, lines: 1),
        ],
      ),
    ),
  ));
}

/// A titled row that scrolls sideways. Arrows only where there is a mouse.
class Shelf extends StatefulWidget {
  const Shelf(this.title, this.items, {super.key, this.onTitle, this.mt, this.arrows, this.extra});
  final String title;
  final List<Widget> items;
  final VoidCallback? onTitle;
  final double? mt;
  final bool? arrows;
  final Widget? extra;

  @override
  State<Shelf> createState() => _ShelfState();
}

class _ShelfState extends State<Shelf> {
  final c = Glide();

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  void move(int d) {
    final to = (c.offset + d * c.position.viewportDimension * .75).clamp(0.0, c.position.maxScrollExtent);
    still(context) ? c.jumpTo(to) : c.animateTo(to, duration: const Duration(milliseconds: 450), curve: settle);
  }

  @override
  Widget build(BuildContext context) {
    final f = Fit(context), head = h2(widget.title, f.pick(20, 24, 22));
    return Padding(
      padding: EdgeInsets.only(top: widget.mt ?? f.pick(26, 44, 36)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: f.x),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: widget.onTitle == null
                          ? head
                          : Tap(
                              label: widget.title,
                              onTap: widget.onTitle,
                              child: SizedBox(
                                height: 44,
                                child: Row(mainAxisSize: MainAxisSize.min, children: [Flexible(child: head), const SizedBox(width: 4), const Ic('next', stroke: 2.2, color: mute)]),
                              ),
                            ),
                    ),
                  ),
                  ?widget.extra,
                  if (!isTv && (widget.arrows ?? f.desk)) ...[
                    Round('back', tx('Scroll ${widget.title} left', '${tr(widget.title)}：向左滚动'), () => move(-1), look: Look.grey, s: 44),
                    const SizedBox(width: 8),
                    Round('next', tx('Scroll ${widget.title} right', '${tr(widget.title)}：向右滚动'), () => move(1), look: Look.grey, s: 44),
                  ],
                ],
              ),
            ),
          ),
          SingleChildScrollView(
            controller: c,
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            padding: EdgeInsets.fromLTRB(f.x, 10, f.x, 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: f.pick(12, 24, 16), children: widget.items),
          ),
        ],
      ),
    );
  }
}

/// Even columns, as many as fit [target] width.
/// shortcut: builds every cell, switch to a sliver grid once lists come from the real catalogue.
class Cells extends StatelessWidget {
  const Cells({super.key, required this.target, required this.items, required this.cell, this.min = 2, this.gap = 20, this.rowGap = 32});
  final double target, gap, rowGap;
  final int min;
  final int items;
  final Widget Function(int i, double w) cell;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, b) {
      final n = math.max(min, ((b.maxWidth + gap) / (target + gap)).round()), w = ((b.maxWidth - gap * (n - 1)) / n).floorToDouble();
      return Wrap(spacing: gap, runSpacing: rowGap, children: [for (var i = 0; i < items; i++) SizedBox(width: w, child: cell(i, w))]);
    },
  );
}

// ---------- Menus and panels

/// One choice in a list, with a tick on the current one.
class OptionRow extends StatelessWidget {
  const OptionRow(this.text, this.on, this.onTap, {super.key, this.sub, this.h = 44});
  final String text;
  final String? sub;
  final bool on;
  final VoidCallback onTap;
  final double h;
  @override
  Widget build(BuildContext context) => Tap(
    r: 12,
    on: on,
    label: sub == null ? text : '${tr(text)}, ${tr(sub!)}',
    onTap: onTap,
    child: ConstrainedBox(
      constraints: BoxConstraints(minHeight: h),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        child: Row(
          children: [
            Opacity(opacity: on ? 1 : 0, child: const Ic('check', stroke: 2.4)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [T(text, z: 16), if (sub != null) T(sub!, z: 13, c: mute)],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// A list of choices: grows out of the button on desktop, a sheet on touch.
Future<void> choose(BuildContext context, String title, List<(String, String?)> items, String value, ValueChanged<String> onPick) {
  Widget list(BuildContext c) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(padding: const EdgeInsets.fromLTRB(12, 6, 12, 8), child: T(title, z: 14, w: 600, c: mute)),
      for (final (v, s) in items)
        OptionRow(v, v == value, () {
          Navigator.pop(c);
          onPick(v);
        }, sub: s, h: 50),
    ],
  );
  if (!Fit(context).desk) {
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: panel,
      showDragHandle: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(30))),
      builder: (c) => SafeArea(child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 16), child: list(c))),
    );
  }
  final box = context.findRenderObject()! as RenderBox, screen = MediaQuery.sizeOf(context), p = box.localToGlobal(Offset.zero) / zoom;
  const w = 320.0, gap = 8.0, edge = 16.0;
  final right = p.dx + box.size.width / 2 > screen.width / 2;
  // Grow toward whichever side has more room, and scroll when the list is too long for it.
  final belowRoom = screen.height - (p.dy + box.size.height) - gap - edge, aboveRoom = p.dy - gap - edge;
  final want = 60.0 + items.length * 54, h = math.min(want, math.max(120.0, math.max(belowRoom, aboveRoom)));
  final below = belowRoom >= h || belowRoom >= aboveRoom;
  final top = math.max(edge, math.min(screen.height - edge - h, below ? p.dy + box.size.height + gap : p.dy - gap - h));
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: tr('Close'),
    barrierColor: Colors.transparent,
    transitionDuration: ms(context, 220),
    pageBuilder: (c, _, _) => Stack(
      children: [
        Positioned(
          left: right ? null : p.dx,
          right: right ? screen.width - p.dx - box.size.width : null,
          top: top,
          width: w,
          child: Material(
            type: MaterialType.transparency,
            child: Glass(
              heavy: true,
              child: ConstrainedBox(constraints: BoxConstraints(maxHeight: h), child: SingleChildScrollView(padding: const EdgeInsets.all(10), child: list(c))),
            ),
          ),
        ),
      ],
    ),
    transitionBuilder: (_, a, _, child) {
      final e = CurvedAnimation(parent: a, curve: settle, reverseCurve: Curves.easeIn);
      return FadeTransition(
        opacity: e,
        child: ScaleTransition(
          scale: Tween(begin: .94, end: 1.0).animate(e),
          alignment: Alignment((p.dx + (right ? box.size.width : 0)) / screen.width * 2 - 1, (p.dy + box.size.height / 2) / screen.height * 2 - 1),
          child: child,
        ),
      );
    },
  );
}

// ---------- Going places. Screens register here so shared cards can open them.

/// For things that happen by themselves, such as a party starting.
final nav = GlobalKey<NavigatorState>();

late void Function(BuildContext, String k) openTitle;
late void Function(BuildContext, String k, int ep, {bool replace}) openPlayer;

/// Plays where you left off, or from the start.
void playTitle(BuildContext c, String k) => openPlayer(c, k, app.resume(k)?.ep ?? (titleOf(k).isMovie ? 0 : 1));

String resumeLabel(String k) {
  final w = app.resume(k);
  if (w == null) return 'Play';
  if (w.ep > 0 && w.p == 0) return tx('Play ${epShort(k, w.ep)}', '播放${epShort(k, w.ep)}');
  return w.ep == 0 ? 'Resume' : tx('Resume ${epShort(k, w.ep)}', '续播${epShort(k, w.ep)}');
}

String leftOf(Watch w) {
  if (w.p == 0) return mins(minutesOf(w.k, w.ep));
  final m = mins(math.max(1, (minutesOf(w.k, w.ep) * (100 - w.p) / 100).round()));
  return tx('$m left', '剩余 $m');
}

Route<void> pageRoute(Widget page) {
  if (defaultTargetPlatform == TargetPlatform.iOS) return CupertinoPageRoute(builder: (_) => page);
  if (defaultTargetPlatform == TargetPlatform.android) return MaterialPageRoute(builder: (_) => page);
  return PageRouteBuilder(
    transitionDuration: const Duration(milliseconds: 260),
    reverseTransitionDuration: const Duration(milliseconds: 200),
    pageBuilder: (_, _, _) => page,
    transitionsBuilder: (c, a, _, child) => still(c)
        ? child
        : FadeTransition(
            opacity: CurvedAnimation(parent: a, curve: Curves.easeOut),
            child: ScaleTransition(scale: Tween(begin: 1.02, end: 1.0).animate(CurvedAnimation(parent: a, curve: settle)), child: child),
          ),
  );
}

/// Every full screen: dark ground, white text, Escape goes back.
class Screen extends StatefulWidget {
  const Screen({super.key, required this.child, this.esc = true});
  final Widget child;
  final bool esc;
  @override
  State<Screen> createState() => _ScreenState();
}

class _ScreenState extends State<Screen> {
  final glide = Glide();

  @override
  void dispose() {
    glide.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: bg,
    resizeToAvoidBottomInset: true,
    body: CallbackShortcuts(
      bindings: {if (widget.esc) const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.maybePop(context)},
      child: PrimaryScrollController(controller: glide, child: Focus(autofocus: true, skipTraversal: true, child: widget.child)),
    ),
  );
}
