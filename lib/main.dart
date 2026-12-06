import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/app_release.dart';
import 'core/appearance.dart';
import 'core/loader.dart';
import 'core/api_client.dart';
import 'core/brand.dart';
import 'core/i18n.dart';
import 'core/keyboard.dart';
import 'core/session.dart';
import 'features/auth/change_pin_screen.dart';
import 'features/auth/pin_screen.dart';
import 'features/home/home_screen.dart';

/// Lets non-widget code (like the session listener below) control navigation.
final navigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // The language this phone showed last time, before the first screen draws.
  await lang.load();
  // Text size and font chosen on this phone (v0.50), before the first screen draws.
  await appearance.load();
  // v0.59.3 Android: draw behind clear status and navigation bars (iPhone does
  // already), so the top and bottom of the screen aren't grey strips.
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarIconBrightness: Brightness.dark,
    systemNavigationBarContrastEnforced: false,
  ));

  // One ApiClient and one Session for the whole app. They are created here,
  // once, and passed down to the screens that need them (no global variables).
  final session = Session(ApiClient());

  // If the user is signed out while deep inside the app (token expired),
  // close every open screen so the PIN screen underneath is visible.
  session.addListener(() {
    if (!session.isLoggedIn) {
      navigatorKey.currentState?.popUntil((route) => route.isFirst);
    }
  });

  // Kiswahili ⇄ English: close every open screen and draw home again, so
  // every text on screen is redrawn in the new language.
  lang.addListener(() => navigatorKey.currentState?.popUntil((route) => route.isFirst));

  runApp(AfyaNjiaApp(session: session));
  session.restore();
}

class AfyaNjiaApp extends StatelessWidget {
  const AfyaNjiaApp({super.key, required this.session});

  final Session session;

  @override
  Widget build(BuildContext context) {
    // Maandishi (v0.50): a new size or font redraws every screen as it is, with no restart.
    return ListenableBuilder(listenable: appearance, builder: (context, _) => _app());
  }

  Widget _app() {
    return MaterialApp(
      title: 'Afya Njia',
      navigatorKey: navigatorKey,
      debugShowCheckedModeBanner: false,
      // Tap anywhere outside a text box to close the keyboard, on every screen.
      // (iPhone number keyboards have no "Done" key, so without this the only
      // way out was the back button.) Buttons still get their taps: the
      // innermost widget wins the tap, this only sees taps on empty space.
      // (v0.46.1: a raw-finger listener, so buttons and rows under the finger
      // no longer swallow the tap; see core/keyboard.dart.)
      builder: (context, child) => MediaQuery(
        // The app's own text size, not the phone's (unless "Fuata simu" is chosen).
        data: MediaQuery.of(context).copyWith(textScaler: appearance.scaler(MediaQuery.of(context).textScaler)),
        child: KeyboardDismisser(
          // The loading bar and the Afya Njia loader, over every screen.
          // v0.58 a version too old to work: "Sasisha Afya Njia" over everything.
          child: ActivityLayer(child: UpdateGate(child: child ?? const SizedBox())),
        ),
      ),
      // Coming back to a screen never reopens its keyboard.
      navigatorObservers: [keyboardObserver],
      // v0.59.3 the same calm look on Android as on iPhone: bouncing scroll,
      // sliding pages, soft ripples, flat bars (see cleanTheme notes below).
      scrollBehavior: const _CalmScroll(),
      theme: ThemeData(
        useMaterial3: true,
        fontFamily: appearance.fontFamily,
        colorScheme: ColorScheme.fromSeed(seedColor: brandGreen, primary: brandGreen, surfaceTint: Colors.transparent),
        scaffoldBackgroundColor: pageBackground,
        // Android's defaults are what made it look busier than the iPhone:
        //  - pages zoomed in → now they slide, like iPhone (and swipe back works);
        //  - the sparkle ripple on every tap → a soft plain ripple;
        //  - bars and sheets tinted green when scrolled under (Material 3) → flat;
        //  - titles on the left → centred, like iPhone.
        pageTransitionsTheme: const PageTransitionsTheme(builders: {
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        }),
        splashFactory: InkRipple.splashFactory,
        appBarTheme: const AppBarTheme(
          centerTitle: true,
          elevation: 0,
          scrolledUnderElevation: 0,
          surfaceTintColor: Colors.transparent,
          backgroundColor: pageBackground,
          foregroundColor: Color(0xFF16231F),
          systemOverlayStyle: SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: Brightness.dark,
            statusBarBrightness: Brightness.light,
            systemNavigationBarColor: pageBackground,
            systemNavigationBarIconBrightness: Brightness.dark,
            systemNavigationBarDividerColor: Colors.transparent,
          ),
        ),
        bottomSheetTheme: const BottomSheetThemeData(surfaceTintColor: Colors.transparent, backgroundColor: Colors.white),
        cardTheme: const CardThemeData(surfaceTintColor: Colors.transparent, elevation: 0),
        popupMenuTheme: const PopupMenuThemeData(surfaceTintColor: Colors.transparent, color: Colors.white),
        navigationBarTheme: const NavigationBarThemeData(surfaceTintColor: Colors.transparent, elevation: 0),
        snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
        // Every dialog: a readable title, not the 24pt headline that a long
        // product name turned into a wall of text (v0.46.1).
        dialogTheme: DialogThemeData(
          surfaceTintColor: Colors.transparent,
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          titleTextStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Color(0xFF16231F), height: 1.25),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      // The "gate": ListenableBuilder rebuilds whenever Session (or the
      // language) calls notifyListeners(), so logging in or out swaps the whole screen.
      home: ListenableBuilder(
        listenable: Listenable.merge([session, lang]),
        builder: (context, _) => KeyedSubtree(
          // Signed in: a new key when the language changes, so every screen starts
          // fresh in the new language (some screens keep texts they made earlier).
          // Signed out (v0.59.13): the same key, so the sign-in screen stays where it
          // is and only its words change: no reload, no flash (T listens to lang).
          key: session.isLoggedIn ? ValueKey(lang.code) : const ValueKey('sign-in'),
          child: _gate(),
        ),
      ),
    );
  }

  /// Which screen: loading, sign-in, choose-your-own-PIN, or home.
  Widget _gate() {
    if (!session.restored) {
      return const Scaffold(body: Center(child: AfyaLoader()));
    }
    if (!session.isLoggedIn) return PinScreen(session: session);
    // A PIN someone else set (new staff, owner reset) is only for getting
    // in once: choose your own before anything else. The server refuses
    // everything else too, so this can't be skipped.
    if (session.user!.mustChangePin) return ChangePinScreen(session: session, forced: true);
    return HomeScreen(session: session);
  }
}

/// v0.59.3 The same scroll feel on every phone: a soft bounce at the ends
/// (iPhone's), instead of Android's stretch. Pull-to-refresh still works.
class _CalmScroll extends MaterialScrollBehavior {
  const _CalmScroll();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) => const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());
}
