import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:hien/domain/film.dart';
import 'package:hien/l10n/en.dart';
import 'package:hien/l10n/tongues.dart';
import 'package:hien/ui/words.dart';

void main() {
  setUp(() {
    Film.say = tr;
    Words.use('en', const []);
  });
  tearDown(() => Words.use('vi', const []));

  test('English unless told otherwise', () {
    Words.use('xx', const []);
    expect(Words.tongue, 'en');
    Words.use('phone', const [Locale('sv'), Locale('vi')]);
    expect(Words.tongue, 'vi');
    expect(tr('Xong'), 'Xong');
    Words.use('phone', const [Locale('sv')]);
    expect(Words.tongue, 'en');
  });

  test('values, plurals, capitals and sentences in a row', () {
    expect(tr('Xóa 1 tấm?'), 'Delete 1 photo?');
    expect(tr('Xóa 3 tấm?'), 'Delete 3 photos?');
    expect(tr('ngày 3 tháng 12'), '12/3');
    expect(tr('đen trắng'), 'black and white');
    expect(tr('Tấm 2 trên 5. Giữ ứng dụng mở cho tới khi xong.'), "2 of 5. Keep the app open until it's done.");
    expect(tr('Ảnh 4'), 'Photo 4');
    expect(tr('#hiệnmưa'), '#hiệnmưa');
    expect(tr('Tiếng Việt'), 'Tiếng Việt', reason: 'a language is called by its own name');
    expect(Words.name('Thêm nắng'), 'Thêm nắng');
    expect(Words.name('Phố đêm'), 'City night');
    expect(tr('Sài Gòn'), 'Sài Gòn', reason: 'what a person typed stays as typed');
  });

  test('films speak the language of the app, everywhere at once', () {
    final f = Film.byId('via-he')!;
    expect(f.name, 'Sidewalk');
    expect(f.dip(Soak.push).title, 'Sidewalk, push');
    Words.use('vi', const []);
    expect(f.dip(Soak.push).title, 'Vỉa Hè, đẩy sáng');
    Words.use('en', const []);
    expect({for (final x in films) x.name}, hasLength(films.length), reason: 'no two films may share a name');
    expect(films.every((x) => en.containsKey(x.given) && en.containsKey(x.note)), isTrue);
  });

  test('the seventeen languages all say everything', () {
    expect(tongues, hasLength(17));
    final odd = RegExp('[ăĂđĐơƠưƯẠ-ỹ]');
    for (final l in tongues.keys.where((l) => l != 'vi')) {
      final w = wordsOf(l);
      expect(w.keys.toSet(), en.keys.toSet(), reason: l);
      for (final e in w.entries) {
        expect(e.value.trim(), isNotEmpty, reason: '$l: ${e.key}');
        expect(odd.hasMatch(e.value.replaceAll('RetroReel', '')), isFalse, reason: '$l kept Vietnamese: ${e.value}');
      }
      Words.use(l, const []);
      expect({for (final x in films) x.name}, hasLength(films.length), reason: '$l: no two films may share a name');
      for (final x in films) {
        x.dip(Soak.push).title;
        tr('${x.note} ISO ${x.iso}, hợp với ${x.family.label.toLowerCase()}.');
        tr('Phim ${x.name}, ISO ${x.iso}. ${x.note}');
      }
      expect(Words.missing, isEmpty, reason: l);
    }
  });

  test('each language keeps its own marks and letters', () {
    String two(String l) {
      Words.use(l, const []);
      return tr('Tấm 2 trên 5. Giữ ứng dụng mở cho tới khi xong.');
    }

    expect(two('ja'), allOf(contains('。'), isNot(contains('.')), isNot(contains('。。')), endsWith('。')));
    expect(two('zh'), allOf(isNot(contains('.')), isNot(contains('。。'))));
    expect(two('hi'), allOf(contains('। '), isNot(contains('.'))));
    expect(two('th'), isNot(contains('.')));
    expect(two('ar'), allOf(contains('2'), contains('5'), contains('. ')));
    Words.use('de', const []);
    expect(tr('đường phố'), isNotEmpty);
    expect(tr('phố'), 'Straße', reason: 'German nouns keep their capital');
    Words.use('tr', const []);
    expect(upper('film ışık'), 'FİLM IŞIK');
    expect(hashtag('İpek'), 'ipek');
  });

  test('hashtags carry letters and digits only', () => expect(hashtag("Grandma's Album film"), 'grandmasalbumfilm'));
}
