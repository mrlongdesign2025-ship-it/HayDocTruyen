import 'package:flutter/material.dart';

abstract final class C {
  static const yellow = Color(0xFFF5D03C);
  static const ink = Color(0xFF1B1B1D);
  static const ink2 = Color(0xFF2B2B2E);
  static const paper = Color(0xFFF4F3F6);
  static const muted = Color(0xFF66656C);
  static const olive = Color(0xFF4A4415);
}

const wideLayout = 720.0;
bool isWide(BuildContext c) => MediaQuery.sizeOf(c).width >= wideLayout;

ThemeData appTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: C.yellow).copyWith(
    primary: C.ink,
    onPrimary: Colors.white,
    secondary: C.yellow,
    onSecondary: C.ink,
    secondaryContainer: C.yellow,
    onSecondaryContainer: C.ink,
    surface: C.paper,
    onSurface: C.ink,
    onSurfaceVariant: C.muted,
    outlineVariant: const Color(0xFFDDDBE2),
  );
  final base = ThemeData(colorScheme: scheme, fontFamily: 'BeVietnamPro', scaffoldBackgroundColor: C.paper);
  const pill = StadiumBorder();
  return base.copyWith(
    appBarTheme: const AppBarTheme(
      backgroundColor: C.paper,
      foregroundColor: C.ink,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      titleTextStyle: TextStyle(fontFamily: 'BeVietnamPro', fontSize: 20, fontWeight: FontWeight.w700, color: C.ink),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(shape: pill, minimumSize: const Size(48, 52), textStyle: const TextStyle(fontFamily: 'BeVietnamPro', fontWeight: FontWeight.w600, fontSize: 15)),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(shape: pill, minimumSize: const Size(48, 48), foregroundColor: C.ink),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: C.ink)),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: const BorderSide(color: C.ink, width: 1.5),
      ),
    ),
    sliderTheme: const SliderThemeData(
      activeTrackColor: C.yellow,
      inactiveTrackColor: Color(0xFFDDDBE2),
      thumbColor: C.ink,
      overlayColor: Color(0x331B1B1D),
      trackHeight: 5,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      constraints: BoxConstraints(maxWidth: 640),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    ),
    dialogTheme: const DialogThemeData(backgroundColor: Colors.white, surfaceTintColor: Colors.transparent),
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: C.ink,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(16))),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: C.yellow, linearTrackColor: Color(0xFFE3E1E8)),
  );
}
