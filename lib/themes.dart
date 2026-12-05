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
  AppColorTheme('Mono', Color(0xFF111111), Color(0xFF3A3A3A), Color(0xFFFFFFFF)),
];

final ValueNotifier<int> appColor = ValueNotifier<int>(0);

AppColorTheme get curColor => colorThemes[appColor.value.clamp(0, colorThemes.length - 1).toInt()];

ThemeData buildTheme(Brightness b) {
  final a = curColor;
  final dark = b == Brightness.dark;
  final pc = dark ? Colors.white : a.c1;
  final on = dark ? Colors.black : Colors.white;
  final scheme = ColorScheme.fromSeed(seedColor: pc, brightness: b)
      .copyWith(primary: pc, onPrimary: on, surfaceTint: Colors.transparent);
  final base = ThemeData(useMaterial3: true, colorScheme: scheme);
  final text = GoogleFonts.interTextTheme(base.textTheme)
      .apply(fontFamilyFallback: [GoogleFonts.notoSansBengali().fontFamily!]);
  final bg = dark ? Colors.black : Colors.white;
  final card = dark ? const Color(0xFF141414) : Colors.white;
  final field = dark ? const Color(0xFF1F1F1F) : Colors.white;
  final hint = dark ? Colors.white54 : const Color(0xFF8A8A8A);
  return base.copyWith(
    textTheme: text,
    scaffoldBackgroundColor: bg,
    dividerTheme: DividerThemeData(color: dark ? Colors.white12 : const Color(0x14000000), space: 1),
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: text.titleLarge?.copyWith(
          fontWeight: FontWeight.w800, letterSpacing: -.3, color: dark ? Colors.white : const Color(0xFF111111)),
    ),
    listTileTheme: ListTileThemeData(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      titleTextStyle: text.titleMedium?.copyWith(fontWeight: FontWeight.w700, color: dark ? Colors.white : const Color(0xFF111111)),
      subtitleTextStyle: text.bodyMedium?.copyWith(color: hint),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: field,
      hintStyle: TextStyle(color: hint),
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24),
          borderSide: BorderSide(color: dark ? Colors.white10 : const Color(0x14000000))),
      focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24), borderSide: BorderSide(color: pc, width: 1.6)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: pc,
        foregroundColor: on,
        minimumSize: const Size(64, 50),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: pc,
        foregroundColor: on,
        elevation: 0,
        minimumSize: const Size(64, 50),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: pc,
        side: BorderSide(color: pc.withAlpha(120)),
        minimumSize: const Size(64, 46),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: card,
      surfaceTintColor: Colors.transparent,
      shadowColor: pc.withAlpha(60),
      elevation: 8,
      indicatorColor: pc.withAlpha(dark ? 80 : 34),
      indicatorShape: const StadiumBorder(),
      height: 68,
      labelTextStyle: WidgetStatePropertyAll(TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: hint)),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: pc,
      foregroundColor: on,
      elevation: 6,
      highlightElevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: card,
      surfaceTintColor: Colors.transparent,
      elevation: 10,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    chipTheme: ChipThemeData(
      shape: const StadiumBorder(),
      side: BorderSide.none,
      backgroundColor: dark ? const Color(0xFF1F1F1F) : pc.withAlpha(22),
      selectedColor: pc.withAlpha(60),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: card,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    ),
    // সব ছোট বার্তা (SnackBar) ভাসমান, গোলাকার
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: const Color(0xFF111111),
      contentTextStyle: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w500),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: pc.withAlpha(180), width: 1.2)),
      elevation: 8,
      insetPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      showCloseIcon: true,
      closeIconColor: Colors.white,
    ),
  );
}
