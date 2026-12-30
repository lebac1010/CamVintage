import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:path_provider/path_provider.dart';

import 'data/lens.dart';
import 'data/library.dart';
import 'engine/lab.dart';
import 'services/analytics.dart';
import 'services/growth.dart';
import 'ui/arrivals.dart';
import 'ui/scope.dart';
import 'ui/screens/board_room.dart';
import 'ui/screens/camera.dart';
import 'ui/screens/home.dart';
import 'ui/screens/publish.dart';
import 'ui/screens/settings.dart';
import 'ui/screens/shelf.dart';
import 'ui/screens/welcome.dart';
import 'ui/theme.dart';
import 'ui/widgets/parts.dart';
import 'domain/film.dart';
import 'l10n/tongues.dart';
import 'ui/words.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  // On iOS the app itself decides (AppDelegate): an opened iPhone Duo turns, other iPhones stay upright.
  if (Platform.isAndroid) await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  if (Platform.isIOS) Lens.watchScreen();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(['Manrope'], await rootBundle.loadString('assets/fonts/OFL-Manrope.txt'));
    yield LicenseEntryWithLineBreaks(['Be Vietnam Pro'], await rootBundle.loadString('assets/fonts/OFL-BeVietnamPro.txt'));
    yield LicenseEntryWithLineBreaks(['Saira Extra Condensed'], await rootBundle.loadString('assets/fonts/OFL-Saira.txt'));
  });
  final dir = Directory('${(await getApplicationSupportDirectory()).path}/hien');
  // Files handed to other apps last time are no longer needed.
  Directory('${Directory.systemTemp.path}/hien_export').delete(recursive: true).ignore();
  // Nor is the sound of a film that was never finished.
  Directory.systemTemp.list().where((f) => f is Directory && RegExp(r'/hien_(cut|snd)[^/]*/?$').hasMatch(f.path)).forEach((f) => f.delete(recursive: true).ignore()).ignore();
  final library = Library(dir);
  await Future.wait([Lab.load(), library.load()]);
  Feel.on = library.prefs.haptics;
  const disableServices = bool.fromEnvironment('DISABLE_SERVICES', defaultValue: false);
  final analytics = disableServices ? AnalyticsService.noop : FirebaseAnalyticsService();
  final growth = disableServices ? GrowthCoordinator.noop(library) : GrowthCoordinator(library: library, analytics: analytics);
  if (!disableServices) {
    analytics.init().ignore();
    growth.start();
  }
  runApp(HienApp(library: library, analytics: analytics, growth: growth));
}

class HienApp extends StatelessWidget {
  const HienApp({super.key, required this.library, this.analytics, this.growth});
  final Library library;
  final AnalyticsService? analytics;
  final GrowthCoordinator? growth;
  @override
  Widget build(BuildContext context) {
    final a = analytics ?? AnalyticsService.noop;
    final g = growth ?? GrowthCoordinator.noop(library);
    return Scope(
      library: library,
      analytics: a,
      growth: g,
      child: ListenableBuilder(
          listenable: library,
          builder: (context, _) {
            final p = library.prefs;
            Words.use(p.tongue, WidgetsBinding.instance.platformDispatcher.locales);
            Film.say = tr;
            Film.big = upper;
            Finish.locale = Locale(Words.tongue);
            return MaterialApp(
                title: 'RetroReel',
                locale: Locale(Words.tongue),
                supportedLocales: [for (final t in tongues.keys) Locale(t)],
                localizationsDelegates: GlobalMaterialLocalizations.delegates,
                debugShowCheckedModeBanner: false,
                navigatorObservers: [_ScreenObserver(a, g, library)],
                theme: hienTheme(dark: p.light == 0),
                darkTheme: hienTheme(),
                themeMode: const [ThemeMode.dark, ThemeMode.light, ThemeMode.system][p.light],
                builder: (c, child) => MediaQuery(
                    data: MediaQuery.of(c).copyWith(disableAnimations: MediaQuery.of(c).disableAnimations || p.calm, textScaler: MediaQuery.textScalerOf(c).clamp(maxScaleFactor: 1.35)), child: child!),
                home: const Hub());
          }));
  }
}

class _ScreenObserver extends NavigatorObserver {
  _ScreenObserver(this.analytics, this.growth, this.library);
  final AnalyticsService analytics;
  final GrowthCoordinator growth;
  final Library library;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    growth.setHubTop(route.isFirst);
    final name = route.settings.name;
    if (name != null && name.isNotEmpty && name != '/') {
      analytics.logScreen(name);
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    final backToHub = previousRoute?.isFirst == true;
    growth.setHubTop(backToHub);
    if (backToHub && library.prefs.welcomed) {
      analytics.logScreen(_HubState.currentTabName);
      Future.delayed(const Duration(milliseconds: 450), () {
        growth.onSafeHub(welcomed: library.prefs.welcomed);
      });
    }
  }
}

class Hub extends StatefulWidget {
  const Hub({super.key});
  @override
  State<Hub> createState() => _HubState();
}

class _HubState extends State<Hub> with WidgetsBindingObserver {
  int _tab = 0;
  final _seen = {0};
  final _home = GlobalKey<HomeState>();

  static const _tabNames = ['home', 'shelf', 'publish', 'settings'];
  static String currentTabName = 'home';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Tilt.I.start();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final p = context.library.prefs;
      currentTabName = _tabNames[_tab];
      context.analytics.logScreen(p.welcomed ? currentTabName : 'welcome');
      Arrivals.listen(_arrive);
      offerBoard(context).then((_) => _arrive()).then((came) {
        if (!mounted) return;
        if (!came && p.welcomed && p.cameraFirst) {
          Navigator.push(context, Lift(const CameraRoom()));
        } else if (!came && p.welcomed) {
          context.growth.onSafeHub(welcomed: true);
        }
      });
    });
  }

  void _go(int i) {
    setState(() {
      _seen.add(i);
      _tab = i;
    });
    currentTabName = _tabNames[i];
    context.analytics.logScreen(currentTabName);
    context.growth.onSafeHub(welcomed: context.library.prefs.welcomed);
  }

  /// Waits for the welcome to finish: the reason stays on the native side until taken.
  Future<bool> _arrive() async {
    if (!context.library.prefs.welcomed) return false;
    final a = await Arrivals.take();
    if (a == null || !mounted) return false;
    await Arrivals.open(context, a, tab: _go, import: () => _home.currentState?.import());
    return true;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeLocales(List<Locale>? locales) => context.library.touch();

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    context.growth.setResumed(s == AppLifecycleState.resumed);
    if (s == AppLifecycleState.resumed) {
      Tilt.I.start();
      context.growth.onSafeHub(welcomed: context.library.prefs.welcomed);
    } else if (s == AppLifecycleState.paused) {
      Tilt.I.stop();
      context.library.save().ignore();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!context.library.prefs.welcomed) {
      return bars(
          true,
          Welcome(done: () {
            context.library.firstPages();
            context.analytics.logOnboardingCompleted();
            context.analytics.logScreen(_tabNames[_tab]);
            setState(() {});
            WidgetsBinding.instance.addPostFrameCallback((_) => _arrive());
          }));
    }
    final dark = Theme.of(context).brightness == Brightness.dark || _tab == 0;
    return bars(
        dark,
        PopScope(
            canPop: _tab == 0,
            onPopInvokedWithResult: (did, _) => did || _tab == 0 ? null : _go(0),
            child: Scaffold(
            extendBody: true,
            body: Stack(fit: StackFit.expand, children: [
              for (var i = 0; i < 4; i++)
                if (_seen.contains(i))
                  Offstage(
                      offstage: i != _tab,
                      child: TickerMode(
                          enabled: i == _tab,
                          child: switch (i) { 0 => Home(key: _home), 1 => Shelf(visible: _tab == 1), 2 => const Outside(), _ => const Settings() })),
            ]),
            bottomNavigationBar: _Dock(_tab, _go))));
  }
}

/// The rail: four places and one shutter.
class _Dock extends StatelessWidget {
  const _Dock(this.tab, this.onTap);
  final int tab;
  final ValueChanged<int> onTap;
  @override
  Widget build(BuildContext context) {
    Widget item(int i, IconData icon, String t) => Expanded(
        child: Press(
            label: t,
            selected: tab == i,
            onTap: () => onTap(i),
            child: SizedBox(
                height: 64,
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(icon, size: 23, color: tab == i ? C.red : const Color(0xCCF4EFE7)),
                  const SizedBox(height: 5),
                  Snug(t, centered: true, style: T.label.copyWith(fontSize: 12, color: tab == i ? C.paper : const Color(0xB3F4EFE7))),
                ]))));
    // The clock an iPhone Duo keeps at the side is far above: the rail may use the whole width.
    return SafeArea(
        left: false,
        right: false,
        minimum: const EdgeInsets.fromLTRB(12, 0, 12, 10),
        child: Container(
            height: 68,
            decoration: BoxDecoration(color: const Color(0xF51B1412), borderRadius: BorderRadius.circular(20), boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 26, offset: Offset(0, 10))]),
            child: Row(children: [
              item(0, Icons.view_comfy_alt_outlined, 'Bàn soi'),
              item(1, Icons.camera_roll_outlined, 'Kệ phim'),
              Press(
                  label: 'Mở máy ảnh',
                  onTap: () => Navigator.push(context, Lift(const CameraRoom())),
                  child: SizedBox(
                      width: 78,
                      height: 68,
                      child: Center(
                          child: Container(
                              width: 56,
                              height: 56,
                              padding: const EdgeInsets.all(4),
                              decoration: const BoxDecoration(shape: BoxShape.circle, gradient: SweepGradient(colors: [Color(0xFF6E6B68), Color(0xFFF1EDE6), Color(0xFF55524F), Color(0xFFD8D3CB), Color(0xFF6E6B68)])),
                              child: const DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(center: Alignment(-.35, -.45), colors: [Color(0xFFFF7A61), Color(0xFFD9200A)]))))))),
              item(2, Icons.send_outlined, 'Đăng'),
              item(3, Icons.person_outline_rounded, 'Tôi'),
            ])));
  }
}
