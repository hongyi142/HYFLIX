import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'ui.dart';

/// The HYFLIX penguin, for when something went wrong. Its play button slips, it looks down at it, then up at you.
/// Fills the height it is given. The body goes on below, so put it against an edge.
class Penguin extends StatefulWidget {
  const Penguin({super.key});
  @override
  State<Penguin> createState() => _PenguinState();
}

class _PenguinState extends State<Penguin> with TickerProviderStateMixin {
  late final arrive = AnimationController(vsync: this, duration: const Duration(milliseconds: 3200));
  late final idle = AnimationController(vsync: this, duration: const Duration(milliseconds: 3600));
  Timer? rest;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (still(context)) {
      rest?.cancel();
      idle.value = 0;
      arrive.value = 1;
    } else if (arrive.value == 0 && !arrive.isAnimating) {
      // Nothing is drawn again between looks, which matters on a slow TV.
      arrive.forward().whenComplete(() => rest = Timer.periodic(const Duration(seconds: 6), (_) => idle.forward(from: 0)));
    }
  }

  @override
  void dispose() {
    rest?.cancel();
    arrive.dispose();
    idle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: AspectRatio(aspectRatio: 1180 / 1194, child: CustomPaint(painter: _Drawing(arrive, idle))),
    ),
  );
}

class _Drawing extends CustomPainter {
  _Drawing(this.arrive, this.idle) : super(repaint: Listenable.merge([arrive, idle]));
  final Animation<double> arrive, idle;

  // All in the drawing's own units: 1180 across, 1194 down.
  static final top = Path()..moveTo(306, 722)..lineTo(306, 712)..cubicTo(306, 662, 340, 639, 385, 639)..lineTo(735, 639)..cubicTo(780, 639, 810, 672, 810, 712)..lineTo(810, 722)..close();
  static final hood = Path()..moveTo(84, 722)..cubicTo(24, 664, 5, 584, 6, 500)..cubicTo(10, 262, 212, 85, 470, 85)..cubicTo(728, 85, 877, 292, 877, 505)..cubicTo(877, 584, 850, 652, 800, 712)..lineTo(640, 800)..lineTo(200, 800)..close();
  static final body = Path()..moveTo(130, 684)..cubicTo(40, 738, -60, 890, -60, 1100)..lineTo(-60, 1700)..lineTo(930, 1700)..lineTo(930, 1254)..cubicTo(936, 1180, 926, 1110, 908, 1065)..cubicTo(924, 950, 880, 832, 806, 730)..lineTo(560, 690)..close();
  static final face = Path()..moveTo(88, 578)..cubicTo(88, 470, 172, 320, 290, 320)..cubicTo(400, 320, 425, 430, 437, 510)..cubicTo(443, 560, 455, 606, 517, 606)..cubicTo(575, 606, 584, 560, 578, 512)..cubicTo(568, 442, 562, 400, 575, 360)..cubicTo(595, 304, 645, 285, 686, 285)..cubicTo(790, 285, 853, 430, 853, 530)..cubicTo(853, 600, 832, 650, 800, 690)..cubicTo(760, 735, 640, 760, 520, 760)..cubicTo(440, 760, 370, 742, 300, 733)..cubicTo(200, 728, 90, 690, 88, 578)..close();
  static final beak = Path()..moveTo(472, 550)..cubicTo(474, 528, 505, 522, 530, 523)..cubicTo(552, 524, 567, 533, 566, 548)..cubicTo(564, 570, 545, 583, 518, 583)..cubicTo(492, 582, 471, 570, 472, 550)..close();
  static final board = Path()..moveTo(306, 716)..lineTo(811, 716)..lineTo(811, 1101)..quadraticBezierTo(811, 1107, 805, 1107)..lineTo(312, 1107)..quadraticBezierTo(306, 1107, 306, 1101)..close();
  static final leg = Path()..moveTo(421.5, 1023)..lineTo(421.5, 779)..cubicTo(421.5, 769, 426, 762, 431, 756)..lineTo(470, 780)..lineTo(514.5, 840)..lineTo(514.5, 1023)..arcToPoint(const Offset(421.5, 1023), radius: const Radius.circular(46.5))..close();
  static final foot = Path()..moveTo(685, 949)..lineTo(578, 1016)..cubicTo(560, 1026, 542, 1014, 538, 1000)..cubicTo(533, 980, 534, 955, 548, 943)..lineTo(615, 903)..lineTo(662, 930)..cubicTo(672, 936, 680, 942, 685, 949)..close();
  static final fold = Path()..moveTo(431, 756)..cubicTo(436, 800, 478, 811, 516, 828)..lineTo(516, 848)..cubicTo(487, 832, 438, 812, 431, 756)..close();
  static final band = Path()..moveTo(515, 749)..lineTo(697, 851)..lineTo(650, 900)..lineTo(585, 885.5)..lineTo(515, 847.5)..close();
  static final brow = Path()..moveTo(431, 756)..cubicTo(439, 742, 455, 734.5, 472, 734.5)..cubicTo(484, 734.5, 494, 737, 503, 742)..lineTo(516, 749.5)..lineTo(516, 829)..cubicTo(478, 812, 436, 800, 431, 756)..close();
  static final tip = Path()..moveTo(584.5, 885.5)..lineTo(641, 849)..cubicTo(652, 842, 680, 842, 697, 851)..cubicTo(712, 860, 722, 876, 722, 897)..cubicTo(722, 920, 708, 936, 685, 949)..cubicTo(680, 942, 672, 936, 662, 930)..close();
  static final stripes = Path()..moveTo(462, 639)..lineTo(563, 639)..lineTo(494, 722)..lineTo(394, 722)..close()..moveTo(658, 639)..lineTo(759, 639)..lineTo(691, 722)..lineTo(592, 722)..close();
  static final left = Path()..moveTo(205, 897)..cubicTo(272, 900, 406, 1000, 406, 1082)..cubicTo(406, 1130, 365, 1145, 320, 1145)..cubicTo(220, 1145, 138, 1070, 143, 985)..cubicTo(146, 930, 165, 896, 205, 897)..close();
  static final right = Path()..moveTo(855, 920)..cubicTo(900, 920, 920, 965, 920, 1020)..cubicTo(920, 1100, 820, 1160, 730, 1160)..cubicTo(670, 1160, 622, 1135, 622, 1090)..cubicTo(622, 1030, 690, 997, 750, 965)..cubicTo(800, 936, 825, 920, 855, 920)..close();

  static Paint _flat(int c) => Paint()..color = Color(c);
  static Paint _blend(Offset a, Offset b, List<int> c, [List<double>? at]) => Paint()..shader = ui.Gradient.linear(a, b, [for (final x in c) Color(x)], at ?? const [0, 1]);
  static final dark = _flat(0xff2e2e37), cream = _flat(0xfff3e8df), eye = _flat(0xff25232a), nose = _flat(0xff666065), slate = _flat(0xff29272b), stripe = _flat(0xffc9ccd0), wing = _flat(0xff928b90);
  static final light = _flat(0xffff4441), under = _flat(0xffb00626);
  static final seam = _flat(0xff17151a)..strokeWidth = 3;
  static final shadow = Paint()
    ..color = const Color(0x471b1418)
    ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 16);
  static final grey = _blend(const Offset(0, 690), const Offset(0, 1254), [0xff989096, 0xff857e83]);
  static final legRed = _blend(const Offset(0, 735), const Offset(0, 1070), [0xffe80a30, 0xffff1a38, 0xffff2b3a, 0xffff5c3e], [0, .25, .65, 1]);
  static final bandRed = _blend(const Offset(516, 800), const Offset(650, 872), [0xffb50727, 0xfff2082a, 0xfff5082a], [0, .65, 1]);
  static final footRed = _blend(const Offset(660, 925), const Offset(545, 1000), [0xfff20528, 0xffbd0228, 0xffd40231], [0, .5, 1]);

  /// Goes from one value to the next, each move starting at its own second.
  static double _go(double t, double from, List<(double, double)> moves, [double takes = .5]) {
    var v = from;
    for (final (at, to) in moves) {
      if (t > at) v += (to - v) * Curves.easeInOut.transform(((t - at) / takes).clamp(0, 1));
    }
    return v;
  }

  static void _about(Canvas c, double x, double y, double degrees) => c
    ..translate(x, y)
    ..rotate(degrees * math.pi / 180)
    ..translate(-x, -y);

  @override
  void paint(Canvas c, Size size) {
    final t = arrive.value * 3.2, i = idle.value * 3.6;
    final rise = 1 - Curves.easeOutCubic.transform((t / .8).clamp(0, 1)), slip = (t - .9) / 1.6;
    final tilt = slip <= 0 ? 0.0 : -13 * const ElasticOutCurve(.32).transform(slip.clamp(0, 1));
    final x = _go(t, 0, [(1.1, 3), (2.4, 0)], .35) + _go(i, 0, [(0, 15), (1.9, 2), (3.1, 0)], .35);
    final y = _go(t, 0, [(1.1, 17), (2.4, 0)], .35) + _go(i, 0, [(0, 2), (1.9, 16), (3.1, 0)], .35);
    final turn = _go(t, 0, [(1.1, 3), (2.4, -3)]) + _go(i, 0, [(0, 4), (1.9, 0)]), nod = _go(t, 0, [(1.1, 12), (2.4, 4)]);
    double shut(double at) => (1 - ((at - .09).abs() / .1)).clamp(0, 1);
    final open = 1 - .92 * math.max(shut(t - 2.15), shut(i - 1.3));

    void head(VoidCallback draw) {
      c
        ..save()
        ..translate(0, nod);
      _about(c, 440, 720, turn);
      draw();
      c.restore();
    }

    c
      ..save()
      ..scale(size.height / 1194)
      ..translate(130, -60 + 1250 * rise);
    head(() => c.drawPath(hood, dark));
    c.drawPath(body, grey);
    head(() {
      c.drawPath(face, cream);
      c.drawOval(Rect.fromCenter(center: Offset(335 + x, 513 + y), width: 56, height: 78 * open), eye);
      c.drawOval(Rect.fromCenter(center: Offset(663.5 + x, 483 + y), width: 54, height: 76 * open), eye);
      c.drawPath(beak, nose);
    });
    c
      ..drawPath(board, slate)
      ..drawPath(top, slate)
      ..save()
      ..clipPath(top)
      ..drawPath(stripes, stripe)
      ..restore()
      ..drawLine(const Offset(306, 723), const Offset(811, 723), seam)
      ..save();
    // Hangs from its right-hand corner, small enough that the wings never cover it.
    _about(c, 660, 892, tilt);
    c
      ..translate(79.8, 120.4)
      ..scale(.86)
      ..drawPath(leg, legRed)
      ..drawPath(foot, footRed)
      ..drawPath(fold, under)
      ..drawPath(band, bandRed)
      ..drawPath(brow, light)
      ..drawPath(tip, light)
      ..restore();
    for (final w in [left, right]) {
      c
        ..drawPath(w.shift(const Offset(0, 14)), shadow)
        ..drawPath(w, wing);
    }
    c.restore();
  }

  @override
  bool shouldRepaint(_Drawing old) => false;
}
