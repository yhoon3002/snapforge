import 'package:flutter/material.dart';

class AppColors {
  // 스탯
  static const attack = Color(0xFFD85A30); // 공격
  static const health = Color(0xFF1D9E75); // 체력
  static const speed = Color(0xFF378ADD); // 속도
  static const special = Color(0xFF7F77DD); // 특수
  // 강조
  static const gold = Color(0xFFEF9F27);
  static const trophy = Color(0xFFFAC775);
  // 레어도
  static const common = Color(0xFF888780);
  static const rare = Color(0xFF378ADD);
  static const epic = Color(0xFF7F77DD);
  static const legendary = Color(0xFFEF9F27);
  // 배경(다크 주얼톤)
  static const bg = Color(0xFF13151C);
  static const surface = Color(0xFF1B1E28);
}

ThemeData buildAppTheme() {
  final colorScheme = ColorScheme.fromSeed(
    seedColor: AppColors.special,
    brightness: Brightness.dark,
  ).copyWith(surface: AppColors.bg);

  return ThemeData(
    useMaterial3: true,
    colorScheme: colorScheme,
    scaffoldBackgroundColor: AppColors.bg,
    navigationBarTheme: const NavigationBarThemeData(
      backgroundColor: AppColors.surface,
      indicatorColor: Color(0xFF2A2750),
    ),
  );
}
