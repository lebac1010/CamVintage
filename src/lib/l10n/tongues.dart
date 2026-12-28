import 'ar.dart';
import 'de.dart';
import 'en.dart';
import 'es.dart';
import 'fr.dart';
import 'hi.dart';
import 'id.dart';
import 'it.dart';
import 'ja.dart';
import 'ko.dart';
import 'my.dart';
import 'pt.dart';
import 'ru.dart';
import 'th.dart';
import 'tr.dart';
import 'zh.dart';

/// Every language the app speaks, each called by its own name.
const tongues = {
  'en': 'English',
  'vi': 'Tiếng Việt',
  'ar': 'العربية',
  'de': 'Deutsch',
  'es': 'Español',
  'fr': 'Français',
  'hi': 'हिन्दी',
  'id': 'Bahasa Indonesia',
  'it': 'Italiano',
  'ja': '日本語',
  'ko': '한국어',
  'my': 'မြန်မာ',
  'pt': 'Português',
  'ru': 'Русский',
  'th': 'ไทย',
  'tr': 'Türkçe',
  'zh': '简体中文',
};

Map<String, String> wordsOf(String code) => switch (code) {
      'ar' => ar,
      'de' => de,
      'en' => en,
      'es' => es,
      'fr' => fr,
      'hi' => hi,
      'id' => id,
      'it' => it,
      'ja' => ja,
      'ko' => ko,
      'my' => my,
      'pt' => pt,
      'ru' => ru,
      'th' => th,
      'tr' => tr,
      'zh' => zh,
      _ => const {},
    };
