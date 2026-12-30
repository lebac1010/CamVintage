import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'words.dart';

/// Two lights: the red safelight for wandering, the neutral light for judging colour.
abstract final class C {
  static const red = Color(0xFFFF3A20);
  static const redDeep = Color(0xFF7A0F0A);
  static const dark = Color(0xFF140506);
  static const dark2 = Color(0xFF260A0B);
  static const paper = Color(0xFFF4EFE7);
  static const ink = Color(0xFF1B1412);
  static const booth = Color(0xFF151515);
  static const booth2 = Color(0xFF232323);
  static const mute = Color(0xFFA9A19A);
}

/// No colours here: text takes the light of whatever room it stands in.
abstract final class T {
  static const display = TextStyle(fontFamily: 'Manrope', fontWeight: FontWeight.w600, fontSize: 44, height: 1.08);
  static const title = TextStyle(fontFamily: 'Manrope', fontWeight: FontWeight.w600, fontSize: 25, height: 1.18);
  static const dial = TextStyle(fontFamily: 'Manrope', fontWeight: FontWeight.w500, fontSize: 24, height: 1.1, fontFeatures: [FontFeature.tabularFigures()]);
  static const body = TextStyle(fontFamily: 'Manrope', fontSize: 15, height: 1.45);
  static const label = TextStyle(fontFamily: 'Manrope', fontWeight: FontWeight.w500, fontSize: 13.5, height: 1.25);
  static const strong = TextStyle(fontFamily: 'Manrope', fontWeight: FontWeight.w600, fontSize: 15, height: 1.3);
}

extension Room on BuildContext {
  ColorScheme get room => Theme.of(this).colorScheme;
  Color get fg => room.onSurface;
  Color get soft => room.onSurface.withValues(alpha: .68);
  Color get line => room.onSurface.withValues(alpha: .13);
  Color get well => room.onSurface.withValues(alpha: .075);
}

/// With large type a button's words take two lines; both stand in the middle.
Widget _middle(BuildContext _, Set<WidgetState> _, Widget? child) => DefaultTextStyle.merge(textAlign: TextAlign.center, child: child ?? const SizedBox());

/// [booth] is the neutral grey room where colour is judged; it never changes with the setting.
ThemeData hienTheme({bool dark = true, bool booth = false}) {
  final fg = dark ? C.paper : C.ink, bg = booth ? C.booth : (dark ? C.dark : C.paper), bg2 = booth ? C.booth2 : (dark ? C.dark2 : const Color(0xFFFFFDF8));
  final red = dark ? C.red : const Color(0xFFC8230E);
  final base = ThemeData(useMaterial3: true, brightness: dark ? Brightness.dark : Brightness.light, fontFamily: 'Manrope');
  return base.copyWith(
    scaffoldBackgroundColor: bg,
    canvasColor: bg,
    colorScheme: (dark ? const ColorScheme.dark() : const ColorScheme.light())
        .copyWith(primary: red, onPrimary: dark ? C.dark : Colors.white, secondary: fg, onSecondary: bg, surface: bg2, onSurface: fg, error: dark ? const Color(0xFFFFB4A6) : const Color(0xFFA31400)),
    textTheme: base.textTheme.apply(bodyColor: fg, displayColor: fg),
    iconTheme: IconThemeData(color: fg),
    appBarTheme: AppBarTheme(systemOverlayStyle: dark ? _onDark : _onLight, backgroundColor: bg, foregroundColor: fg, elevation: 0, scrolledUnderElevation: 0, centerTitle: false, titleTextStyle: T.title.copyWith(color: fg, fontSize: 22)),
    filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(foregroundBuilder: _middle, 
            backgroundColor: red,
            foregroundColor: dark ? C.dark : Colors.white,
            minimumSize: const Size(56, 52),
            padding: const EdgeInsets.symmetric(horizontal: 24),
            textStyle: T.strong,
            shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(14))))),
    outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(foregroundBuilder: _middle, 
            foregroundColor: fg, minimumSize: const Size(56, 52), side: BorderSide(color: fg.withValues(alpha: .3)), textStyle: T.strong, shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(14))))),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundBuilder: _middle, foregroundColor: fg, minimumSize: const Size(48, 48), textStyle: T.strong)),
    inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: fg.withValues(alpha: .08),
        hintStyle: TextStyle(color: fg.withValues(alpha: .6)),
        labelStyle: TextStyle(color: fg.withValues(alpha: .7)),
        border: const OutlineInputBorder(borderSide: BorderSide.none, borderRadius: BorderRadius.all(Radius.circular(12)))),
    snackBarTheme: SnackBarThemeData(backgroundColor: fg, actionTextColor: bg, contentTextStyle: TextStyle(fontFamily: 'Manrope', color: bg, fontSize: 14.5), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: BorderSide(color: dark ? C.ink : C.paper, width: 1.5)), behavior: SnackBarBehavior.floating),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: bg2, surfaceTintColor: Colors.transparent, showDragHandle: true, dragHandleColor: fg.withValues(alpha: .3)),
    dialogTheme: DialogThemeData(backgroundColor: bg2, surfaceTintColor: Colors.transparent),
    popupMenuTheme: PopupMenuThemeData(color: bg2, surfaceTintColor: Colors.transparent),
    dividerTheme: DividerThemeData(color: fg.withValues(alpha: .13), space: 1, thickness: 1),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: red, linearTrackColor: fg.withValues(alpha: .12)),
    switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? (dark ? C.dark : Colors.white) : fg.withValues(alpha: .7)),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
        trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? red : fg.withValues(alpha: .16))),
  );
}

abstract final class Feel {
  static bool on = true;
  static void tick() => on ? HapticFeedback.selectionClick() : null;
  static void tap() => on ? HapticFeedback.lightImpact() : null;
  static void clunk() => on ? HapticFeedback.heavyImpact() : null;
}

bool calmOf(BuildContext c) => MediaQuery.maybeDisableAnimationsOf(c) ?? false;

/// A screen that always sits in neutral grey light, sheets and dialogs included.
abstract interface class Booth {}

Widget booth(Widget child) => bars(true, Theme(data: _booth, child: child));
final _booth = hienTheme(booth: true);

/// The picture runs under the system bars, which only change their ink to stay readable on a [dark] or light room.
Widget bars(bool dark, Widget child) => AnnotatedRegion<SystemUiOverlayStyle>(value: dark ? _onDark : _onLight, child: child);
SystemUiOverlayStyle _clear(SystemUiOverlayStyle s) =>
    s.copyWith(statusBarColor: Colors.transparent, systemStatusBarContrastEnforced: false, systemNavigationBarColor: Colors.transparent, systemNavigationBarContrastEnforced: false);
final _onDark = _clear(SystemUiOverlayStyle.light), _onLight = _clear(SystemUiOverlayStyle.dark);

/// iPad hangs its share sheet from a spot on screen and refuses to open without one.
Rect shareSpot(BuildContext c) {
  final s = MediaQuery.sizeOf(c);
  return Rect.fromCenter(center: Offset(s.width / 2, s.height * .8), width: 2, height: 2);
}

void say(BuildContext c, String t) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(t), duration: const Duration(seconds: 3)));

/// Runs work that ends on disk, and says so when it could not.
Future<bool> attempt(BuildContext c, Future<void> Function() f) async {
  try {
    await f();
    return true;
  } catch (e) {
    debugPrint('attempt: $e');
    if (c.mounted) say(c, 'Chưa lưu được. Thử lại nhé.');
    return false;
  }
}

/// Screens arrive the way a print is lifted toward you: from slightly below and behind.
class Lift<X> extends PageRouteBuilder<X> {
  Lift(Widget page, {String? name})
      : super(
            settings: RouteSettings(name: name ?? page.runtimeType.toString()),
            transitionDuration: const Duration(milliseconds: 420),
            reverseTransitionDuration: const Duration(milliseconds: 280),
            pageBuilder: (c, _, _) => page is Booth ? booth(page) : bars(Theme.of(c).brightness == Brightness.dark, page),
            transitionsBuilder: (c, a, b, child) {
              if (calmOf(c)) return FadeTransition(opacity: a, child: child);
              return AnimatedBuilder(
                  animation: a,
                  child: child,
                  builder: (_, child) {
                    final t = (a.status == AnimationStatus.reverse ? Curves.easeInCubic : Curves.easeOutCubic).transform(a.value);
                    return Opacity(
                      opacity: Curves.easeOut.transform((t * 1.6).clamp(0, 1)),
                      child: Transform(
                          alignment: Alignment.bottomCenter,
                          transform: Matrix4.identity()
                            ..setEntry(3, 2, .0011)
                            ..translateByDouble(0, 70 * (1 - t), 0, 1)
                            ..rotateX(-.16 * (1 - t)),
                          child: child));
                  });
            });
}

/// Closes the room [c] stands in, and only that one: work that ends after the person already
/// walked out must not close whatever room they are in now.
void closeRoom(BuildContext c, [Object? result]) {
  final r = ModalRoute.of(c);
  if (r == null || !r.isActive || r.isFirst) return;
  r.isCurrent ? Navigator.of(c).pop(result) : Navigator.of(c).removeRoute(r, result);
}

Future<X?> sheet<X>(BuildContext c, Widget Function(BuildContext) b, {bool tall = false, bool drag = true}) => showModalBottomSheet<X>(
    context: c,
    isScrollControlled: true,
    enableDrag: drag,
    showDragHandle: drag ? null : false,
    useSafeArea: true,
    builder: (c) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
        child: tall ? FractionallySizedBox(heightFactor: .88, child: b(c)) : SafeArea(top: false, child: SingleChildScrollView(child: b(c)))));

Future<bool> sure(BuildContext c, String title, String body, String yes) async => await ask(c, title, body, yes) ?? false;

/// Null when the person walked away from the question.
Future<bool?> ask(BuildContext c, String title, String body, String yes) => showDialog<bool>(
        context: c,
        builder: (c) => AlertDialog(scrollable: true, title: Text(title, style: T.title.copyWith(fontSize: 22)), content: Text(body, style: T.body), actions: [
              TextButton(onPressed: () => closeRoom(c, false), child: const Text('Thôi')),
              FilledButton(onPressed: () => closeRoom(c, true), child: Text(yes)),
            ]));

Future<String?> askText(BuildContext c, String title, {String initial = '', String hint = '', int max = 60, String yes = 'Lưu', int lines = 1, bool secret = false}) {
  final t = TextEditingController(text: initial);
  return showDialog<String>(
      context: c,
      builder: (c) => AlertDialog(
              scrollable: true, // The keyboard leaves little room on a small phone.
              title: Text(title, style: T.title.copyWith(fontSize: 22)),
              content: TextField(controller: t, autofocus: true, obscureText: secret, enableSuggestions: !secret, autocorrect: !secret, maxLength: secret ? null : max, maxLines: lines, minLines: 1, decoration: InputDecoration(hintText: tr(hint)), onSubmitted: lines > 1 ? null : (v) => closeRoom(c, v.trim())),
              actions: [
                TextButton(onPressed: () => closeRoom(c), child: const Text('Thôi')),
                FilledButton(onPressed: () => closeRoom(c, t.text.trim()), child: Text(yes)),
              ]));
}

/// One line in a list of actions.
class Act extends StatelessWidget {
  const Act(this.icon, this.text, this.onTap, {super.key, this.note, this.trailing, this.danger = false});
  final IconData icon;
  final String text;
  final String? note;
  final VoidCallback? onTap;
  final Widget? trailing;
  final bool danger;
  @override
  Widget build(BuildContext context) => ListTile(
      minTileHeight: 54,
      enabled: onTap != null,
      leading: Icon(icon, size: 22, color: danger ? context.room.error : (onTap == null ? context.soft : context.fg)),
      title: Text(text, style: T.strong.copyWith(fontWeight: FontWeight.w500, color: danger ? context.room.error : null)),
      subtitle: note == null ? null : Text(note!, style: T.label.copyWith(fontWeight: FontWeight.w400, color: context.soft)),
      trailing: trailing,
      onTap: onTap);
}
