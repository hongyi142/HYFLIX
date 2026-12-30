import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyflix/words.dart';

/// Meant to stay as they are: brands, sample names, and words that are never drawn.
const _keep = {
  'HYFLIX', 'TorBox', 'Bangumi', 'Hana Lin', 'Inter', 'PingFang SC', 'Microsoft YaHei', 'Noto Sans CJK SC', 'Malgun Gothic', 'Yu Gothic', //
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec', 'A-Z',
  'Dolby Vision', '2160p|4k|uhd', 'dv|dolby vision',
  'KEYFORMAT="identity"', 'vietnamese|tiếng việt|越南语',
  // The updater's own words, for Windows and the release notes.
  'Update: ', 'cut short', 'SystemRoot', 'Stop', 'Bypass',
  // The pretend subtitles.
  'That lantern was lit for me.',
};

void main() {
  test('every word on screen has a Chinese version', () {
    final missing = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (f.path.endsWith('words.dart') || f.path.endsWith('icons.dart') || !f.path.endsWith('.dart')) continue;
      for (final (i, line) in f.readAsLinesSync().indexed) {
        if (RegExp(r'^\s*(//|import|export)').hasMatch(line)) continue;
        // tx() already holds both languages.
        for (final m in RegExp(r"(?<![\w}])'((?:[^'\\$]|\\.)*)'").allMatches(line.contains('tx(') ? line.replaceAll(RegExp(r'tx\(.*?[\u4e00-\u9fff][^,]*?\)'), '') : line)) {
          final s = m[1]!, reads = RegExp('^[A-Z0-9][^_/]*[a-z]').hasMatch(s) || RegExp('[a-z]{2} [a-z]').hasMatch(s);
          if (reads && !RegExp(r'^[\d.]+[px]$|hasMatch').hasMatch(s) && !words.containsKey(s) && !_keep.contains(s)) missing.add('${f.path}:${i + 1} $s');
        }
      }
    }
    expect(missing, isEmpty);
  });
}
