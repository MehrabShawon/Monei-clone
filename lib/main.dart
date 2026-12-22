import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'voice_entry.dart';
import 'pages_accounts.dart';
import 'pages_home.dart';
import 'pages_transactions.dart';
import 'pages_settings.dart';
import 'state.dart';
import 'icons.dart';
import 'widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await XFonts.loadSaved();
  runApp(const MoneiApp());
}

ThemeData xTheme(Brightness b) {
  final dark = b == Brightness.dark;
  final cs = dark
      ? ColorScheme.dark(
          primary: XColors.periwinkle, onPrimary: XColors.onPeriwinkle,
          secondary: XColors.deepBlue, onSecondary: Colors.white,
          surface: Colors.black, onSurface: Colors.white,
          surfaceContainer: XColors.cardGrey,
          surfaceContainerHigh: XColors.cardGrey,
          surfaceContainerHighest: XColors.cardGrey,
          outline: XColors.inputBorder, error: const Color(0xFFFF8A80))
      : ColorScheme.light(
          primary: XColors.lightCardBlue, onPrimary: Colors.white,
          secondary: XColors.lightFab, onSecondary: XColors.onPeriwinkle,
          surface: Colors.white, onSurface: const Color(0xFF0C1B38),
          surfaceContainer: const Color(0xFFF0F2F8),
          outline: const Color(0xFFB9C4DC));
  return ThemeData(useMaterial3: true, colorScheme: cs, fontFamily: XFonts.base,
    scaffoldBackgroundColor: dark ? Colors.black : Colors.white,
    appBarTheme: AppBarTheme(
      backgroundColor: dark ? Colors.black : Colors.white,
      foregroundColor: dark ? Colors.white : XColors.headerNavy,
      elevation: 0, scrolledUnderElevation: 0, centerTitle: false,
      titleTextStyle: TextStyle(fontFamily: XFonts.heading, fontFamilyFallback: [XFonts.base], fontSize: 18, fontWeight: FontWeight.w500,
          color: dark ? XColors.labelBlue : XColors.headerNavy)),
    bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: dark ? const Color(0xFF0A0F1E) : Colors.white),
    dialogTheme: DialogThemeData(
        backgroundColor: dark ? const Color(0xFF0A0F1E) : Colors.white),
    snackBarTheme: const SnackBarThemeData(backgroundColor: XColors.headerNavy,
        contentTextStyle: TextStyle(color: Colors.white)),
    chipTheme: ChipThemeData(
      backgroundColor: dark ? XColors.iconCircle : const Color(0xFFDCE6FF),
      labelStyle: TextStyle(color: dark ? XColors.periwinkle : XColors.onPeriwinkle),
      side: BorderSide.none, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20))),
    dividerColor: dark ? const Color(0xFF2A2E3A) : const Color(0xFFD5DBEA),
  );
}


class MoneiApp extends StatefulWidget {
  const MoneiApp({super.key});
  @override State<MoneiApp> createState() => _MoneiAppState();
}
class _MoneiAppState extends State<MoneiApp> {
  final state = AppState();
  bool _precached = false;
  @override void initState() { super.initState(); state.init(); }
  @override Widget build(BuildContext context) {
    return AnimatedBuilder(animation: Listenable.merge([state, XFonts.rev]), builder: (context, _) {
      if (state.loaded && !_precached) {
        _precached = true;
        precacheSvgIcons([
          for (final c in state.categories) c.icon,
          for (final a in state.accounts) a.icon,
          'wallet', 'profile-circle',
        ]);
      }
      final themeName = state.user?.theme ?? 'system';
      return MaterialApp(title: 'Monei', debugShowCheckedModeBanner: false,
        theme: xTheme(Brightness.light), darkTheme: xTheme(Brightness.dark),
        themeMode: themeName == 'light' ? ThemeMode.light
            : themeName == 'dark' ? ThemeMode.dark : ThemeMode.system,
        home: !state.loaded
            ? const MoneiSplash()
            : state.needsSetup ? OnboardingPage(state) : HomeShell(state));
    });
  }
}

class HomeShell extends StatefulWidget {
  final AppState state; const HomeShell(this.state, {super.key});
  @override State<HomeShell> createState() => _HomeShellState();
}
class _HomeShellState extends State<HomeShell> {
  int index = 0;
  static const _widgetChannel = MethodChannel('com.shawon.xpense/widget');
  @override void initState() {
    super.initState();
    _widgetChannel.setMethodCallHandler((call) async {
      if (call.method == 'openAction' && mounted) {
        _widgetAction(call.arguments as String?);
      }
    });
    _widgetChannel.invokeMethod<String>('initialAction').then((v) {
      if (v != null && mounted) _widgetAction(v);
    }).catchError((_) => null);
  }
  void _widgetAction(String? action) {
    final s = widget.state;
    switch (action) {
      case 'voice':
        startVoiceEntry(context, s);
      case 'expense':
        Navigator.push(context, MaterialPageRoute(
            builder: (_) => AddTransactionPage(s, presetType: 'expense')));
      case 'income':
        Navigator.push(context, MaterialPageRoute(
            builder: (_) => AddTransactionPage(s, presetType: 'income')));
      case 'food':
        Navigator.push(context, MaterialPageRoute(
            builder: (_) => AddTransactionPage(s, presetType: 'expense',
                presetDescription: 'Food', presetCategory: 'Food')));
      case 'rickshaw':
        Navigator.push(context, MaterialPageRoute(
            builder: (_) => AddTransactionPage(s, presetType: 'expense',
                presetDescription: 'Rickshaw',
                presetCategory: 'Transportation')));
    }
  }
  @override Widget build(BuildContext context) {
    final s = widget.state;
    // Bottom nav (Shawon Dec 14: budget tab removed):
    // home, statistics, accounts, settings
    final pages = [DashboardPage(s), ReportsPage(s), AccountsPage(s), SettingsPage(s)];
    // Nav icons (Shawon Dec 14 v1.0.3): Home/Statistics restored to the
    // original simple outline house / bar-chart look (the SVG home/chart
    // glyphs changed them); Accounts uses wallet.svg instead of bank.
    final icons = <Widget Function(Color)>[
      (c) => Icon(Icons.home_outlined, size: 24, color: c),
      (c) => Icon(Icons.bar_chart, size: 24, color: c),
      (c) => XIcon('wallet', size: 24, color: c),
      (c) => XIcon('profile-circle', size: 24, color: c),
    ];
    final dark = xDark(context);
    return Scaffold(
      body: AnimatedBuilder(animation: s, builder: (_, __) => pages[index]),
      bottomNavigationBar: Container(
        color: dark ? Colors.black : Colors.white,
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).padding.bottom),
        child: SizedBox(height: 50, child: Row(children: [
          for (int i = 0; i < icons.length; i++)
            Expanded(child: InkWell(onTap: () => setState(() => index = i),
              child: Center(child: icons[i](index == i
                  ? (dark ? XColors.periwinkle : XColors.deepBlue)
                  : XColors.navInactive)))),
        ]))),
    );
  }
}


/// Redesigned interactive starting page (Monei v1.0.0).
class MoneiSplash extends StatefulWidget {
  const MoneiSplash({super.key});
  @override State<MoneiSplash> createState() => _MoneiSplashState();
}
class _MoneiSplashState extends State<MoneiSplash> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat(reverse: true);
  bool _tapped = false;
  @override void dispose() { _c.dispose(); super.dispose(); }
  @override Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(body: GestureDetector(
      onTap: () => setState(() => _tapped = !_tapped),
      child: Container(
        decoration: BoxDecoration(gradient: LinearGradient(
          begin: Alignment.topLeft, end: Alignment.bottomRight,
          colors: dark ? const [Color(0xFF07142E), Color(0xFF000000)] : const [Color(0xFFEAF1F8), Color(0xFFFFFFFF)])),
        child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
          ScaleTransition(scale: Tween(begin: .92, end: 1.05).animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut)),
            child: Container(width: 112, height: 112,
              decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0xFF1A3A5C),
                boxShadow: [BoxShadow(color: const Color(0xFF4D7CFE).withOpacity(.45), blurRadius: 32)]),
              child: const Center(child: Text('M', style: TextStyle(fontSize: 56, fontWeight: FontWeight.w800, color: Colors.white))))),
          const SizedBox(height: 24),
          const Text('Monei', style: TextStyle(fontSize: 40, fontWeight: FontWeight.w800, letterSpacing: 1.2)),
          const SizedBox(height: 8),
          Text(_tapped ? 'Your money, clearly tracked.' : 'Tap the coin. Track with calm.',
            style: const TextStyle(fontSize: 16)),
          const SizedBox(height: 28),
          const SizedBox(width: 180, child: LinearProgressIndicator()),
        ])),
      ),
    ));
  }
}
