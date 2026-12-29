import 'package:flutter/widgets.dart' as w;

import '../l10n/tongues.dart';

/// The app is written in Vietnamese; every sentence passes through here on its way to the screen.
/// A sentence with values in it is matched by its shape: "Xóa {} tấm?" also answers for "Xóa 3 tấm?".
abstract final class Words {
  static String tongue = 'vi';
  static Map<String, String> _words = const {};
  static List<(RegExp, String)> _shapes = const [];
  static final _seen = <String, String>{};

  /// How each language ends a sentence, and how it separates a list. The rest do it the English way.
  static const _marks = {'ja': ('。', '、'), 'zh': ('。', '，'), 'hi': ('। ', ', '), 'my': ('။ ', '၊ '), 'th': (' ', ' '), 'ar': ('. ', '، ')};
  static String get _stop => _marks[tongue]?.$1 ?? '. ';
  static String get _comma => _marks[tongue]?.$2 ?? ', ';
  static final _ending = RegExp(r'[.。।။]?\s*$');
  static bool get rtl => tongue == 'ar';

  /// Scripts with marks above and below the letters need taller lines than Latin.
  static double get tallest => const {'th': 1.25, 'hi': 1.25, 'ar': 1.25, 'my': 1.45}[tongue] ?? 0;

  /// Fonts to fall back on. Phones bring their own; the tests have to name some.
  static List<String>? fonts;

  /// Sentences nobody translated; the tests keep this empty.
  static final missing = <String>{};

  /// [want] is a code from [tongues], or 'phone' for whatever the phone speaks. The app's own language is English.
  static void use(String want, Iterable<w.Locale> phone) {
    final next = tongues.containsKey(want) ? want : phone.map((l) => l.languageCode).where(tongues.containsKey).firstOrNull ?? 'en';
    if (next == tongue) return;
    tongue = next;
    _seen.clear();
    missing.clear();
    _words = wordsOf(next);
    _shapes = [
      for (final e in _words.entries)
        if (e.key.contains('{}') && _letters.hasMatch(e.key.replaceAll('{}', '')))
          (RegExp('^${_bare(e.key).split('{}').map(RegExp.escape).join(e.key.endsWith('. ') ? r'(\d+)' : '(.+?)')}\$', dotAll: true), _bare(e.value)),
    ]..sort((a, b) => b.$1.pattern.length.compareTo(a.$1.pattern.length));
  }

  /// "Tấm 1 trên 5. " is written to be followed by another sentence.
  static String _bare(String s) => s.endsWith(' ') ? s.replaceFirst(_ending, '') : s;

  /// Half a second is 0,5 s in some places and 0.5 s in others.
  static String dec(num v, [int digits = 1]) {
    final s = v.toStringAsFixed(digits);
    return const {'vi', 'de', 'es', 'fr', 'id', 'it', 'pt', 'ru', 'tr'}.contains(tongue) ? s.replaceFirst('.', ',') : s;
  }

  static final _letters = RegExp(r'\p{L}{2}', unicode: true);
  static final _counted = RegExp(r'^(.+) (\d+)$');
  static final _viet = RegExp('[ăĂđĐơƠưƯẠ-ỹ]');

  static String of(String s) {
    if (tongue == 'vi' || s.isEmpty || s.startsWith('#') || s == 'RetroReel' || tongues.containsValue(s)) return s;
    if (_seen[s] case final t?) return t;
    if (_seen.length > 800) _seen.clear();
    var t = _find(s);
    if (t == null && _viet.hasMatch(s.replaceAll('RetroReel', ''))) {
      missing.add(s);
    }
    return _seen[s] = t ?? s;
  }

  /// For names people give: a ready-made one is translated, whatever they typed stays as it is.
  static String name(String s) => _words[s] ?? switch (_counted.firstMatch(s)) { final m? when _words.containsKey(m[1]) => '${_words[m[1]]} ${m[2]}', _ => s };

  static String _join(String cut) => cut == '. ' ? _stop : (cut == ', ' ? _comma : cut);

  static String? _find(String s) {
    if (s.isEmpty) return null;
    if (_words[s] case final t?) return t;
    if (s.startsWith('~')) return _find(s.substring(1));
    if (s.endsWith('.')) {
      if (_words[s.substring(0, s.length - 1)] case final t?) return '$t$_stop'.trimRight();
    }
    if (_counted.firstMatch(s) case final m?) {
      if (_words[m[1]!] case final t?) return '$t ${m[2]}';
    }
    // "phố" inside a sentence is the "Phố" of the shelf.
    final up = s[0].toUpperCase() + s.substring(1);
    if (up != s) {
      if (_words[up] case final t?) return t.isEmpty || tongue == 'de' ? t : lower(t[0]) + t.substring(1);
    }
    for (final cut in const ['\n\n', '. ', ', ']) {
      if (!s.contains(cut)) continue;
      final parts = s.split(cut), got = [for (final p in parts) _words[p] ?? (cut == '. ' && !p.endsWith('.') ? _words['$p.']?.replaceFirst(_ending, '') : null)];
      if (got.every((x) => x != null)) return got.join(_join(cut));
    }
    for (final (shape, to) in _shapes) {
      final m = shape.firstMatch(s);
      if (m == null) continue;
      var i = 0;
      return to.replaceAllMapped(RegExp(r'\{(\d?)\}'), (h) {
        final n = h[1]!.isEmpty ? ++i : int.parse(h[1]!);
        return of(m[n]!);
      }).replaceAllMapped(RegExp(r'\[([^|\]]*)\|([^\]]*)\]'), (h) => h[m[1] == '1' ? 1 : 2]!);
    }
    for (final cut in const ['\n\n', '. ', ', ']) {
      if (!s.contains(cut)) continue;
      return s.split(cut).map((p) => _words['$p.']?.replaceFirst(_ending, '') ?? of(p)).join(_join(cut));
    }
    return null;
  }
}

/// Turkish has a dotted and a dotless i, each with its own capital.
String upper(String s) => (Words.tongue == 'tr' ? s.replaceAll('i', 'İ') : s).toUpperCase();
String lower(String s) => (Words.tongue == 'tr' ? s.replaceAll('İ', 'i').replaceAll('I', 'ı') : s).toLowerCase();

String tr(String s) => Words.of(s);
String dec(num v, [int digits = 1]) => Words.dec(v, digits);

/// Letters and digits only, the way social networks want it.
String hashtag(String s) => lower(s).replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}]', unicode: true), '');

/// For widgets that speak through something other than [Text], and so must be told when the language changes.
String trIn(w.BuildContext c, String s) {
  w.Localizations.maybeLocaleOf(c);
  return tr(s);
}

final _letter = RegExp(r'\p{L}', unicode: true);

/// One line that shrinks rather than wraps, for places as narrow as a tab.
class Snug extends w.StatelessWidget {
  const Snug(this.data, {super.key, this.style, this.centered = false});
  final String data;
  final w.TextStyle? style;
  final bool centered;
  @override
  w.Widget build(w.BuildContext context) => w.FittedBox(fit: w.BoxFit.scaleDown, alignment: centered ? w.Alignment.center : w.AlignmentDirectional.centerStart, child: Text(data, style: style, maxLines: 1, softWrap: false));
}

/// Takes the place of Flutter's own Text, so no screen can forget to translate.
class Text extends w.StatelessWidget {
  const Text(this.data, {super.key, this.style, this.textAlign, this.maxLines, this.overflow, this.softWrap, this.semanticsLabel, this.textScaler, this.typed = false});
  final String data;
  final w.TextStyle? style;
  final w.TextAlign? textAlign;
  final int? maxLines;
  final w.TextOverflow? overflow;
  final bool? softWrap;
  final String? semanticsLabel;
  final w.TextScaler? textScaler;

  /// The words are a person's own, not ours.
  final bool typed;
  @override
  w.Widget build(w.BuildContext context) {
    w.Localizations.maybeLocaleOf(context); // A const Text is only drawn again when something it leans on changes.
    final said = typed ? Words.name(data) : tr(data);
    var st = style;
    if (Words.tallest > 0 && (st?.height ?? 9) < Words.tallest) st = st!.copyWith(height: Words.tallest);
    if (Words.fonts != null) st = (st ?? const w.TextStyle()).copyWith(fontFamilyFallback: Words.fonts);
    // "+12" would turn into "12+" in a line that runs from the right.
    final numeric = Words.rtl && !_letter.hasMatch(said);
    return w.Text(said, textDirection: numeric ? w.TextDirection.ltr : null, style: st, textAlign: textAlign, maxLines: maxLines, overflow: overflow, softWrap: softWrap, textScaler: textScaler, semanticsLabel: semanticsLabel == null ? null : tr(semanticsLabel!));
  }
}
