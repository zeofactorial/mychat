import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class AppColorTheme {
  final String name;
  final Color c1, c2; // main gradient
  final Color bgA; // light background tint
  const AppColorTheme(this.name, this.c1, this.c2, this.bgA);
  LinearGradient get grad =>
      LinearGradient(colors: [c1, c2], begin: Alignment.topLeft, end: Alignment.bottomRight);
}

const colorThemes = <AppColorTheme>[
  AppColorTheme('Teal', Color(0xFF0B8F63), Color(0xFF22B988), Color(0xFFEAF8F2)),
  AppColorTheme('Messenger', Color(0xFF0084FF), Color(0xFFA033FF), Color(0xFFEFF5FF)),
  AppColorTheme('Sunset', Color(0xFFFF7A18), Color(0xFFFF2E93), Color(0xFFFFF4EA)),
  AppColorTheme('Ocean', Color(0xFF00B4DB), Color(0xFF0066FF), Color(0xFFE9F9FF)),
  AppColorTheme('Forest', Color(0xFF11998E), Color(0xFF38EF7D), Color(0xFFEAFAF4)),
  AppColorTheme('Berry', Color(0xFF8E2DE2), Color(0xFFFF4E9B), Color(0xFFF6EEFF)),
  AppColorTheme('Candy', Color(0xFFFF6FD8), Color(0xFF3813C2), Color(0xFFFFEFFB)),
];

final ValueNotifier<int> appColor = ValueNotifier<int>(0);

AppColorTheme get curColor => colorThemes[appColor.value.clamp(0, colorThemes.length - 1).toInt()];

ThemeData buildTheme(Brightness b) {
  final a = curColor;
  final dark = b == Brightness.dark;
  final scheme = ColorScheme.fromSeed(seedColor: a.c1, brightness: b).copyWith(primary: a.c1);
  final base = ThemeData(useMaterial3: true, colorScheme: scheme);
  final text = GoogleFonts.interTextTheme(base.textTheme)
      .apply(fontFamilyFallback: [GoogleFonts.notoSansBengali().fontFamily!]);
  final card = dark ? const Color(0xFF1A2623) : Colors.white;
  return base.copyWith(
    textTheme: text,
    scaffoldBackgroundColor: dark ? const Color(0xFF0F1715) : a.bgA,
    appBarTheme: AppBarTheme(
      backgroundColor: dark ? const Color(0xFF0F1715) : a.bgA,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: text.titleLarge?.copyWith(fontWeight: FontWeight.w600),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: card,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      indicatorColor: a.c1.withAlpha(dark ? 70 : 40),
      indicatorShape: const StadiumBorder(),
      height: 66,
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: a.c1,
      foregroundColor: Colors.white,
      elevation: 0,
      shape: const CircleBorder(),
    ),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: card, surfaceTintColor: Colors.transparent),
    // সব ছোট বার্তা (SnackBar) পপআপ কার্ডের স্টাইলে: ভাসমান, গোলাকার, রঙিন বর্ডার, ✕ বাটন
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: const Color(0xFF14123A),
      contentTextStyle: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w500),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: a.c1, width: 1.4)),
      elevation: 8,
      insetPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      showCloseIcon: true,
      closeIconColor: Colors.white,
    ),
  );
}
