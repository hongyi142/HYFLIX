/// Everything for a TV remote: arrows, OK and Back. Other devices leave all of it alone.
library;

import 'dart:async';
import 'package:flutter/material.dart' hide Title;
import 'package:flutter/services.dart';
import 'state.dart';
import 'ui.dart' show zoom;

/// Set once at the start. `--dart-define=TV=true` tries it on any device.
bool isTv = const bool.fromEnvironment('TV');

/// Televisions, and projectors and boxes without a touchscreen.
Future<void> findTv() async {
  try {
    isTv = isTv || await const MethodChannel('hyflix/device').invokeMethod<bool>('tv') == true;
  } catch (_) {} // Only Android answers.
  if (!isTv) return;
  zoom = .8;
  FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
}

/// Something the remote can stop at.
class Reach extends FocusNode {
  /// What a page is for, such as Play. The remote starts there.
  bool main = false;

  /// The current choice in a list.
  bool on = false;

  /// A text box.
  bool typed = false;
}

/// Takes the remote for itself, as the player does while a video plays. [free] says when it doesn't need to.
class Hold extends FocusNode {
  Hold(this.free);
  final bool Function() free;
}

/// Keeps the remote inside a panel while it is open.
class Trap extends StatefulWidget {
  const Trap({super.key, required this.child});
  final Widget child;
  @override
  State<Trap> createState() => _TrapState();
}

class _TrapState extends State<Trap> {
  final scope = FocusScopeNode();

  @override
  void initState() {
    super.initState();
    if (isTv) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? scope.requestFocus() : null);
  }

  @override
  void dispose() {
    scope.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => isTv ? FocusScope(node: scope, child: widget.child) : widget.child;
}

/// The buttons in a notice. Down goes in, up or back comes out.
final toastScope = FocusScopeNode();

bool isOk(LogicalKeyboardKey k) => const [LogicalKeyboardKey.select, LogicalKeyboardKey.enter, LogicalKeyboardKey.numpadEnter, LogicalKeyboardKey.gameButtonA].contains(k);

FocusNode? get _now => FocusManager.instance.primaryFocus;

/// Typing in a text box, so keys are letters.
bool typing([FocusNode? n]) => (n ?? _now)?.context?.findAncestorWidgetOfExactType<EditableText>() != null;

/// Where the remote was last, for when that thing goes away.
Offset? _at;
FocusNode? _scopeThen;

/// The top menu. The remote never starts there while a page has anything else.
class Low extends StatelessWidget {
  const Low({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => child;
}

/// A column beside another one. Up and down stay in it.
class Lane extends StatelessWidget {
  const Lane({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => child;
}

/// What is next above or below: the nearest row, and in it whatever is most in line.
/// Flutter's own way skips a row when nothing in it is exactly in line.
int? nextRow(Rect from, List<Rect> all, {required bool down}) {
  double far(Rect r) => down ? r.top - from.bottom : from.top - r.bottom;
  final l = [for (final (i, r) in all.indexed) if (down ? r.center.dy > from.bottom - 4 : r.center.dy < from.top + 4) i];
  if (l.isEmpty) return null;
  final near = l.map((i) => far(all[i])).reduce((a, b) => a < b ? a : b);
  double off(Rect r) => r.left > from.right ? r.left - from.right : r.right < from.left ? from.left - r.right : 0;
  // Below something wide, such as the time bar, a row starts at its left.
  double aim(Rect r) => (from.width > r.width * 2 ? r.left - from.left : r.center.dx - from.center.dx).abs();
  return ([for (final i in l) if (far(all[i]) < near + 40) i]..sort((a, b) {
        final d = off(all[a]).compareTo(off(all[b]));
        return d != 0 ? d : aim(all[a]).compareTo(aim(all[b]));
      }))
      .first;
}

/// What is next to the side: the nearest in the same row. Without one, [any] takes whatever is nearest on that side.
int? nextBeside(Rect from, List<Rect> all, {required bool right, bool any = true}) {
  double gap(Rect r) => right ? r.left - from.right : from.left - r.right;
  double level(Rect r) => (r.center.dy - from.center.dy).abs();
  final side = [for (final (i, r) in all.indexed) if (right ? r.center.dx > from.right : r.center.dx < from.left) i];
  final row = [for (final i in side) if (level(all[i]) < (all[i].height + from.height) * .4) i];
  if (row.isNotEmpty) {
    final near = row.map((i) => gap(all[i])).reduce((a, b) => a < b ? a : b);
    return ([for (final i in row) if (gap(all[i]) < near + 8) i]..sort((a, b) => level(all[a]).compareTo(level(all[b])))).first;
  }
  if (!any || side.isEmpty) return null;
  return (side..sort((a, b) => (all[a].center - from.center).distance.compareTo((all[b].center - from.center).distance))).first;
}

bool _seen(FocusNode n) {
  final v = WidgetsBinding.instance.platformDispatcher.implicitView!;
  return (Offset.zero & v.physicalSize / v.devicePixelRatio).contains(n.rect.center);
}

bool _low(FocusNode n) => n.context?.findAncestorWidgetOfExactType<Low>() != null;

/// Puts the remote somewhere sensible. With [any] the top menu will do too.
/// [gone] is when what it was on disappeared.
void land({bool any = false, bool gone = false, FocusScopeNode? inside}) {
  final now = _now, scope = inside ?? (now is FocusScopeNode ? now : now?.enclosingScope);
  if (scope == null) return;
  final all = [for (final n in scope.traversalDescendants) if (n is Reach && n.context != null && _seen(n)) n]
    ..sort((a, b) => (a.rect.top - b.rect.top).abs() > 12 ? a.rect.top.compareTo(b.rect.top) : a.rect.left.compareTo(b.rect.left));
  var l = [for (final n in all) if (!_low(n)) n];
  if (l.isEmpty && any) l = all;
  if (l.isEmpty) return;
  // When only the thing itself went away, stay close to where it was.
  final at = gone && _scopeThen == scope ? _at : null;
  final to = at != null
      ? l.reduce((a, b) => (a.rect.center - at).distance <= (b.rect.center - at).distance ? a : b)
      : l.first.typed
      ? l.first
      : l.any((n) => n.main)
      // A form starts at its first box, not at the button that sends it.
      ? l.where((n) => n.typed).firstOrNull ?? l.firstWhere((n) => n.main)
      : l.where((n) => n.on).firstOrNull ?? l.first;
  to.requestFocus();
}

/// Up or down from [n]. With nothing further on, it still scrolls through the rest of the page.
void _step(Reach n, {required bool down}) {
  if (down && _low(n)) return land();
  Lane? lane(FocusNode x) => x.context!.findAncestorWidgetOfExactType<Lane>();
  final all = [for (final x in n.enclosingScope!.traversalDescendants) if (x is Reach && x != n && x.context != null) x];
  Reach? pick(bool Function(Reach) ok) {
    final l = all.where(ok).toList(), i = nextRow(n.rect, [for (final x in l) x.rect], down: down);
    return i == null ? null : l[i];
  }

  final next = pick((x) => !_low(x) && lane(x) == lane(n)) ?? (down ? null : pick(_low));
  if (next != null) {
    next.requestFocus();
  } else {
    final p = Scrollable.maybeOf(n.context!, axis: Axis.vertical)?.position;
    p?.animateTo((p.pixels + (down ? 200 : -200)).clamp(p.minScrollExtent, p.maxScrollExtent), duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
  }
  if (!down) WidgetsBinding.instance.addPostFrameCallback((_) => _top(!_low(n)));
}

void _aside(Reach n, {required bool right}) {
  final l = [for (final x in n.enclosingScope!.traversalDescendants) if (x is Reach && x != n && x.context != null && _low(x) == _low(n)) x];
  // At the end of a shelf, stay in it.
  final i = nextBeside(n.rect, [for (final x in l) x.rect], right: right, any: !_low(n) && Scrollable.maybeOf(n.context!, axis: Axis.horizontal) == null);
  if (i != null) l[i].requestFocus();
}

/// Coming up to what the page opened with shows its very top again.
/// [came] is true when it was on the page before. The menu then starts at the section that is open.
void _top(bool came) {
  final n = _now;
  if (came && n is Reach && _low(n)) return n.enclosingScope!.traversalDescendants.whereType<Reach>().where((x) => x.on && _low(x)).firstOrNull?.requestFocus();
  final p = n is Reach && n.context != null ? Scrollable.maybeOf(n.context!, axis: Axis.vertical)?.position : null;
  if (p != null && p.pixels > 0 && n!.rect.bottom / zoom + p.pixels < p.viewportDimension) p.animateTo(0, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
}

class Remote extends StatefulWidget {
  const Remote({super.key, required this.child});
  final Widget child;
  @override
  State<Remote> createState() => _RemoteState();
}

class _RemoteState extends State<Remote> {
  Timer? _look;
  FocusNode? _before, _last;
  FocusScopeNode? _lastScope;

  @override
  void initState() {
    super.initState();
    if (!isTv) return;
    app.toast.addListener(_toast);
    FocusManager.instance.addListener(_moved);
    // Pages fill in and change by themselves, so this looks now and then whether the remote still has a place.
    _look = Timer.periodic(const Duration(milliseconds: 250), (_) {
      final n = _now;
      if (n is Reach) {
        // Something that loaded above it can push it away.
        if (!_seen(n)) n.context!.findRenderObject()!.showOnScreen();
        _at = n.rect.center;
        _scopeThen = n.enclosingScope;
      } else if (!typing(n) && !(n is Hold && !n.free())) {
        land(gone: _last is Reach && _last!.context?.mounted != true);
      }
    });
  }

  /// When the page changes under the remote, Flutter goes back to whatever it was on before, such as the menu.
  void _moved() {
    final n = _now, scope = n?.enclosingScope;
    if (_last is Reach && _last!.context?.mounted != true && scope == _lastScope && n is Reach) WidgetsBinding.instance.addPostFrameCallback((_) => land(gone: true));
    _last = n;
    _lastScope = scope;
  }

  @override
  void dispose() {
    _look?.cancel();
    app.toast.removeListener(_toast);
    FocusManager.instance.removeListener(_moved);
    super.dispose();
  }

  void _toast() {
    if (app.toast.value == null && toastScope.hasFocus) _back();
  }

  void _back() => _before?.context?.mounted != true ? FocusManager.instance.rootScope.requestFocus() : _before!.requestFocus();

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final n = _now, k = e.logicalKey, side = k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowRight;
    if (!isOk(k) && !side && k != LogicalKeyboardKey.arrowUp && k != LogicalKeyboardKey.arrowDown) return KeyEventResult.ignored;
    if (typing(n) || n is Hold && !n.free()) return KeyEventResult.ignored;
    if (n is! Reach) {
      land(any: true);
      return KeyEventResult.handled;
    }
    if (isOk(k)) {
      // Holding OK down counts once.
      if (e is KeyDownEvent) Actions.maybeInvoke(n.context!, const ActivateIntent());
      return KeyEventResult.handled;
    }
    if (toastScope.hasFocus) {
      if (k == LogicalKeyboardKey.arrowUp) _back();
      if (side) _aside(n, right: k == LogicalKeyboardKey.arrowRight);
      return KeyEventResult.handled;
    }
    final t = app.toast.value;
    if (k == LogicalKeyboardKey.arrowDown && t != null && (t.undo != null || t.file != null)) {
      _before = n;
      land(inside: toastScope);
      return KeyEventResult.handled;
    }
    if (side) {
      _aside(n, right: k == LogicalKeyboardKey.arrowRight);
    } else {
      _step(n, down: k == LogicalKeyboardKey.arrowDown);
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => isTv ? Focus(canRequestFocus: false, skipTraversal: true, onKeyEvent: _key, child: widget.child) : widget.child;
}

/// A text box the remote can pass over. OK starts typing, and the box is a [Reach] again afterwards.
class Typed extends StatefulWidget {
  const Typed({super.key, required this.spot, required this.box});

  /// Wraps the box in something with [Reach] focus that calls its argument when pressed.
  final Widget Function(FocusNode spot, VoidCallback open, Widget child) spot;
  final Widget Function(FocusNode typing, VoidCallback done, bool ring) box;
  @override
  State<Typed> createState() => _TypedState();
}

class _TypedState extends State<Typed> {
  final spot = Reach()..typed = true, typing = FocusNode();
  bool on = false, was = false;

  @override
  void initState() {
    super.initState();
    spot.addListener(_ring);
    typing
      ..addListener(_left)
      ..onKeyEvent = (_, e) {
        final k = e.logicalKey, up = k == LogicalKeyboardKey.arrowUp, down = k == LogicalKeyboardKey.arrowDown;
        if (!up && !down && k != LogicalKeyboardKey.goBack && k != LogicalKeyboardKey.escape) return KeyEventResult.ignored;
        if (e is KeyDownEvent) {
          done();
          if (up || down) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _step(spot, down: down) : null);
        }
        return KeyEventResult.handled;
      };
  }

  void _ring() => mounted ? setState(() {}) : null;

  void _left() {
    if (was && !typing.hasFocus && on && mounted) setState(() => on = false);
    was = typing.hasFocus;
  }

  void open() {
    setState(() => on = true);
    WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? typing.requestFocus() : null);
  }

  void done() => spot.requestFocus();

  @override
  void dispose() {
    spot.dispose();
    typing.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.spot(spot, open, ExcludeFocus(excluding: !on, child: IgnorePointer(ignoring: !on, child: widget.box(typing, done, spot.hasPrimaryFocus))));
}
