import 'package:flutter_test/flutter_test.dart';
import 'package:hyflix/cues.dart';

void main() {
  test('reads srt, vtt and ass', () {
    final srt = cuesIn('1\r\n00:00:01,500 --> 00:00:03,000\r\n<i>Hello</i>\r\nthere\r\n\r\n2\r\n00:01:00,000 --> 00:01:02,000\r\n你好\r\n');
    expect([for (final c in srt) (c.from, c.to, c.text)], [(1.5, 3.0, 'Hello\nthere'), (60.0, 62.0, '你好')]);
    expect(cuesIn('WEBVTT\n\n00:02.000 --> 00:04.000 align:start\nTom &amp; Li').single.text, 'Tom & Li');
    final ass = cuesIn('[Events]\nDialogue: 0,0:00:05.25,0:00:06.00,Default,,0,0,0,,{\\i1}Yes, sir\\Ngo\nDialogue: 0,0:00:05.25,0:00:06.00,Default,,0,0,0,,{\\p1}m 0 0 l 9 9');
    expect((ass.single.from, ass.single.text), (5.25, 'Yes, sir\ngo'));
  });
  test('shows a line from its start up to its end', () {
    const all = [Cue(1, 2, 'a'), Cue(1.5, 3, 'b')];
    expect([for (final t in [0.9, 1.0, 1.5, 2.0, 3.0]) cueAt(all, t)], ['', 'a', 'a\nb', 'b', '']);
  });

  test('reads a line stored in a video', () {
    expect(cueOf(1, 2, '<i>Hi</i>, you')!.text, 'Hi, you');
    expect(cueOf(1, 2, r'0,0,Default,,0,0,0,,{\an8}One, two\Nthree', ass: true)!.text, 'One, two\nthree');
    expect(cueOf(1, 2, r'0,0,Default,,0,0,0,,{\p1}m 0 0 l 9 9', ass: true), isNull);
  });
}
