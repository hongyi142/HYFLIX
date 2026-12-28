/// Reads subtitle files, for browsers. The app's own player does this by itself.
library;

class Cue {
  const Cue(this.from, this.to, this.text);
  final double from, to;
  final String text;
}

final _time = RegExp(r'(?:(\d+):)?(\d{1,2}):(\d{1,2})[.,](\d{1,3})');
double _secs(Match m) => int.parse(m[1] ?? '0') * 3600 + int.parse(m[2]!) * 60 + int.parse(m[3]!) + int.parse(m[4]!.padRight(3, '0')) / 1000;

String _plain(String s) => s.replaceAll(RegExp(r'\{[^}]*\}|</?[a-zA-Z][^>]*>'), '').replaceAll('&nbsp;', ' ').replaceAll('&lt;', '<').replaceAll('&gt;', '>').replaceAll('&amp;', '&').trim();

/// One line as it is stored in a video. In ass it comes after eight other things.
Cue? cueOf(double from, double to, String text, {bool ass = false}) {
  if (ass) {
    if (RegExp(r'\{[^}]*\\p[1-9]').hasMatch(text)) return null;
    text = text.split(',').skip(8).join(',').replaceAll(RegExp(r'\\[Nn]'), '\n').replaceAll(r'\h', ' ');
  }
  final t = _plain(text.replaceAll('\r', ''));
  return t.isEmpty ? null : Cue(from, to, t);
}

/// Takes srt, vtt and ass. Gives every line with when it shows, in order.
List<Cue> cuesIn(String file) {
  final out = <Cue>[], lines = file.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
  void add(Match a, Match b, String text) {
    final t = _plain(text);
    if (t.isNotEmpty) out.add(Cue(_secs(a), _secs(b), t));
  }

  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    if (l.startsWith(RegExp('^dialogue:', caseSensitive: false))) {
      // Layer, start, end, style, name, three margins, effect, then the text, which may hold commas.
      final p = l.split(',');
      if (p.length < 10) continue;
      final a = _time.firstMatch(p[1]), b = _time.firstMatch(p[2]);
      final text = p.skip(9).join(',');
      // Drawings are shapes, not words.
      if (a != null && b != null && !RegExp(r'\{[^}]*\\p[1-9]').hasMatch(text)) add(a, b, text.replaceAll(RegExp(r'\\[Nn]'), '\n').replaceAll(r'\h', ' '));
    } else if (l.contains('-->')) {
      final t = _time.allMatches(l).toList();
      if (t.length < 2) continue;
      final text = <String>[];
      while (i + 1 < lines.length && lines[i + 1].trim().isNotEmpty) {
        text.add(lines[++i]);
      }
      add(t[0], t[1], text.join('\n'));
    }
  }
  return out..sort((a, b) => a.from.compareTo(b.from));
}

/// What shows at [t].
String cueAt(List<Cue> all, double t) => [for (final c in all) if (t >= c.from && t < c.to) c.text].join('\n');
