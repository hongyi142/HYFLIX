import 'package:flutter_test/flutter_test.dart';
import 'package:hyflix/data.dart';
import 'package:hyflix/engine.dart';
import 'package:hyflix/sound.dart';

void main() {
  test('says which language a subtitle is in', () {
    String of(String title, [String lang = '']) => writtenIn(Track('1', lang: lang, title: title));
    expect([of('', 'eng'), of('日本語', 'eng'), of('Japanese (Eng)', 'jpn'), of('Full', 'ja'), of('')], ['en', 'ja', 'ja', 'ja', '']);
    expect([of('简体'), of('CHT'), of('中英双语'), of('[ENG]'), of('Chinese', 'und')], ['zh', 'zh', 'zh', 'en', 'zh']);
    // A file next to the video.
    expect([of('The Italian Job.srt'), of('The Italian Job.en.srt'), of('Show.S01E01.chs.ass'), of('Russian Doll.srt', 'en')], ['', 'en', 'zh', 'en']);
  });

  const ru = Track('1', lang: 'rus', main: true), ko = Track('2', lang: 'kor'), en = Track('3', title: 'English 5.1'), talk = Track('4', lang: 'kor', title: 'Commentary');
  test('tells languages apart by code, then by title', () {
    expect([ru, ko, en, const Track('5', lang: 'chi', title: '粤语'), const Track('6', lang: 'zh-CN'), const Track('7', lang: 'und')].map(tongueOf), ['ru', 'ko', 'en', 'yue', 'zh', '']);
  });
  test('plays the language the show was made in, not the file’s default', () {
    final home = homeTongues(Title({'k': 't1', 'kind': 'show', 'places': ['South Korea']}));
    expect(soundFor([ru, talk, ko, en], home: home), ko);
    expect(soundFor([ru, talk, ko, en], home: home, dub: true), en);
    expect(soundFor([ru, talk, ko, en], home: home, picked: ru), ru);
    // The next episode's file has them in another order.
    expect(soundFor(const [Track('1', lang: 'kor'), Track('2', lang: 'rus', title: 'DUB')], home: home, picked: ru)?.id, '2');
    // Nothing fits, so the file decides.
    expect(soundFor([en, ru], home: home), ru);
    expect(soundFor([], home: home), null);
  });
}
