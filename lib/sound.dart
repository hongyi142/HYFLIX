/// Which sound and subtitle tracks a video has, what they are called, and which sound to play.
library;

import 'data.dart';
import 'engine.dart';
import 'words.dart';

/// Language codes as files write them, and words that give it away in a track's title.
const _tongues = [
  ('yue', 'yue', 'cantonese|粤|粵|广东话|廣東話'),
  ('zh', 'zh|zho|chi|cmn|chs|cht', 'chinese|mandarin|中文|国语|國語|普通话|汉语'),
  ('en', 'en|eng', 'english|英语|英文|英語'),
  ('ko', 'ko|kor', 'korean|한국어|韩语|韓語'),
  ('ja', 'ja|jpn|jp', 'japanese|日本語|日语|日語'),
  ('th', 'th|tha', 'thai|泰语|ไทย'),
  ('vi', 'vi|vie', 'vietnamese|tiếng việt|越南语'),
  ('id', 'id|ind', 'indonesia'),
  ('ms', 'ms|may|msa', 'malay|melayu'),
  ('fil', 'fil|tl|tgl', 'filipino|tagalog'),
  ('hi', 'hi|hin', 'hindi'),
  ('ta', 'ta|tam', 'tamil'),
  ('te', 'te|tel', 'telugu'),
  ('fr', 'fr|fre|fra', 'french|français'),
  ('de', 'de|ger|deu', 'german|deutsch'),
  ('es', 'es|spa', 'spanish|español|castellano|latino'),
  ('pt', 'pt|por', 'portugu'),
  ('it', 'it|ita', 'italian'),
  ('ru', 'ru|rus', 'russian|русск'),
  ('uk', 'uk|ukr', 'ukrain|україн'),
  ('pl', 'pl|pol', 'polish|polski'),
  ('tr', 'tr|tur', 'turkish|türkçe'),
  ('ar', 'ar|ara', 'arabic|العربية'),
];

/// The language of a track, or empty when it doesn't say.
String tongueOf(Track x) {
  bool says(String words) => RegExp(words, caseSensitive: false).hasMatch(x.title);
  final code = x.lang.toLowerCase().split(RegExp('[-_]')).first;
  final id = _tongues.where((t) => t.$2.split('|').contains(code)).firstOrNull?.$1;
  // Cantonese is often filed as plain Chinese, with only the title telling.
  if (id == 'zh' && says(_tongues.first.$3)) return 'yue';
  return id ?? _tongues.where((t) => says(t.$3)).firstOrNull?.$1 ?? '';
}

final _old = RegExp('繁|tradit|cht|hant|[-_]tw|[-_]hk|(^|[^a-z])tc([^a-z]|\$)', caseSensitive: false), _simple = RegExp('简|simplif|chs|hans|[-_]cn|(^|[^a-z])sc([^a-z]|\$)', caseSensitive: false);

/// The language of a subtitle, or empty when it doesn't say. Many files call every track English,
/// so a title that names one language counts for more than the code.
String writtenIn(Track x) {
  // A file next to the video has its own name for a title. Only its ending tells: "The Italian Job.en.srt".
  final file = RegExp(r'\.(srt|ass|ssa|vtt|sub|sup)$', caseSensitive: false).hasMatch(x.title);
  final title = file ? x.title.split('.').reversed.elementAt(1) : x.title;
  if (!file || x.title.split('.').length > 2) {
    final named = {for (final t in _tongues) if (RegExp(t.$3, caseSensitive: false).hasMatch(title)) t.$1};
    if (named.length == 1) return named.first;
  }
  final code = tongueOf(Track(x.id, lang: x.lang));
  if (code.isNotEmpty) return code;
  if (file && x.title.split('.').length < 3) return '';
  if (RegExp('中').hasMatch(title) || _old.hasMatch('$title ${x.lang}') || _simple.hasMatch('$title ${x.lang}')) return 'zh';
  for (final (id, codes) in const [('zh', 'zh|chi|zho'), ('en', 'en|eng'), ('ja', 'ja|jp|jpn'), ('ko', 'kor')]) {
    if (RegExp('(^|[^a-z])($codes)([^a-z]|\$)', caseSensitive: false).hasMatch(title)) return id;
  }
  return '';
}

/// What to call the subtitle at [i] in a list.
String writtenName(Track x, int i) => switch (writtenIn(x)) {
  'zh' when _old.hasMatch('${x.title} ${x.lang}') => tx('Traditional Chinese', '繁体中文'),
  'zh' when _simple.hasMatch('${x.title} ${x.lang}') => tx('Simplified Chinese', '简体中文'),
  final id => _named(id) ?? tx('Subtitles ${i + 1}', '字幕 ${i + 1}'),
};

String? _named(String id) => switch (id) {
  'yue' => tx('Cantonese', '粤语'),
  'zh' => tx('Chinese', '中文'),
  'en' => tx('English', '英语'),
  'ko' => tx('Korean', '韩语'),
  'ja' => tx('Japanese', '日语'),
  'th' => tx('Thai', '泰语'),
  'vi' => tx('Vietnamese', '越南语'),
  'id' => tx('Indonesian', '印尼语'),
  'ms' => tx('Malay', '马来语'),
  'fil' => tx('Filipino', '菲律宾语'),
  'hi' => tx('Hindi', '印地语'),
  'ta' => tx('Tamil', '泰米尔语'),
  'te' => tx('Telugu', '泰卢固语'),
  'fr' => tx('French', '法语'),
  'de' => tx('German', '德语'),
  'es' => tx('Spanish', '西班牙语'),
  'pt' => tx('Portuguese', '葡萄牙语'),
  'it' => tx('Italian', '意大利语'),
  'ru' => tx('Russian', '俄语'),
  'uk' => tx('Ukrainian', '乌克兰语'),
  'pl' => tx('Polish', '波兰语'),
  'tr' => tx('Turkish', '土耳其语'),
  'ar' => tx('Arabic', '阿拉伯语'),
  _ => null,
};

/// What to call the track at [i] in a list.
String soundName(Track x, int i) => _named(tongueOf(x)) ?? tx('Track ${i + 1}', '音轨 ${i + 1}');

/// The languages spoken where a title was made, likeliest first.
List<String> homeTongues(Title t) => [
  for (final p in t.places)
    ...switch (p) {
      'South Korea' => const ['ko'],
      'Japan' => const ['ja'],
      'Mainland China' || 'Taiwan' => const ['zh'],
      'Hong Kong' => const ['yue', 'zh'],
      'United States' || 'United Kingdom' => const ['en'],
      'Thailand' => const ['th'],
      'France' => const ['fr'],
      'Germany' => const ['de'],
      'Italy' => const ['it'],
      'Spain' => const ['es'],
      'India' => const ['hi'],
      'Russia' => const ['ru'],
      _ => const <String>[],
    },
];

/// The track to play: the one [picked] for this show, else English for [dub], else one in a [home]
/// language, else what the file itself puts first.
Track? soundFor(List<Track> all, {Track? picked, bool dub = false, List<String> home = const []}) {
  if (picked != null) {
    final same = all.where((x) => x.lang == picked.lang && x.title == picked.title).toList(), id = tongueOf(picked);
    final hit = same.where((x) => x.id == picked.id).firstOrNull ?? same.firstOrNull ?? (id.isEmpty ? null : all.where((x) => tongueOf(x) == id).firstOrNull);
    if (hit != null) return hit;
  }
  final plain = all.where((x) => !RegExp('comment|descri|解说|评论', caseSensitive: false).hasMatch(x.title)).toList();
  for (final id in [if (dub) 'en', ...home]) {
    final hits = plain.where((x) => tongueOf(x) == id);
    if (hits.isNotEmpty) return hits.where((x) => x.main).firstOrNull ?? hits.first;
  }
  return plain.where((x) => x.main).firstOrNull ?? plain.firstOrNull ?? all.firstOrNull;
}
