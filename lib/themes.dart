import 'package:flutter/material.dart';

class AppColorTheme {
  final String name;
  final Color c1, c2; // main gradient
  final Color bgA; // light background tint
  const AppColorTheme(this.name, this.c1, this.c2, this.bgA);
  LinearGradient get grad =>
      LinearGradient(colors: [c1, c2], begin: Alignment.topLeft, end: Alignment.bottomRight);
}

const colorThemes = <AppColorTheme>[
  AppColorTheme('Teal', Color(0xFF009688), Color(0xFF26C6DA), Color(0xFFF1FAF8)),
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
  return ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(seedColor: a.c1, brightness: b),
    scaffoldBackgroundColor: dark ? const Color(0xFF12141C) : a.bgA,
  );
}
