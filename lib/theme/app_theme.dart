import 'package:flutter/material.dart';

/// 元宝「小金库」绘本暖色设计系统（V2.6 精致层次升级版）
class AppColors {
  const AppColors._();

  // 画布与文字
  static const Color outerBg = Color(0xFFF3EFE8);
  static const Color creamCard = Color(0xFFFFF9F2);
  static const Color softTrack = Color(0xFFECE5DA);
  static const Color inkSlate = Color(0xFF2B3A55);
  static const Color inkMuted = Color(0xFF6B788E);
  static const Color dashLine = Color(0x2E2B3A55);

  // 主视觉渐变
  static const Color coralStart = Color(0xFFFF9254);
  static const Color coralMid = Color(0xFFFF7A59);
  static const Color coralEnd = Color(0xFFFF666B);
  static const Color parentSlate = Color(0xFF2B3A55);
  static const Color parentSlateLight = Color(0xFF3B4F73);

  // 暖黄待确认卡
  static const Color pendingBg = Color(0xFFFFF5D1);
  static const Color pendingBorder = Color(0xFFFFE49A);
  static const Color pendingInk = Color(0xFF7A5200);

  // 固定资产语义色
  static const Color cashBg = Color(0xFFFFF1DE);
  static const Color cashIcon = Color(0xFFD9772B);
  static const Color stockBg = Color(0xFFFFE8E8);
  static const Color stockIcon = Color(0xFFD45D5D);
  static const Color etfBg = Color(0xFFE5F4FF);
  static const Color etfIcon = Color(0xFF2B7AB8);
  static const Color goalBg = Color(0xFFE7F8F0);
  static const Color goalIcon = Color(0xFF0E8A6D);

  // 柔和马卡龙年报底色
  static const Color macaronPeach = Color(0xFFFFEFE3);
  static const Color macaronMint = Color(0xFFE7F7F0);
  static const Color macaronSky = Color(0xFFE7F2FF);
  static const Color macaronLavender = Color(0xFFF2ECFF);

  // 柔和成长与收益色（无刺眼金融红绿）
  static const Color growTeal = Color(0xFF0E8A6D);
  static const Color growOrange = Color(0xFFE67E45);

  static const LinearGradient kidsHeroGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    stops: [0.0, 0.52, 1.0],
    colors: [coralStart, coralMid, coralEnd],
  );

  static const LinearGradient parentHeroGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [parentSlate, parentSlateLight],
  );

  static const LinearGradient progressGradient = LinearGradient(
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
    colors: [Color(0xFFFF9254), Color(0xFF24A184)],
  );

  static const LinearGradient assetGoalGradient = LinearGradient(
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
    colors: [Color(0xFF3E95E5), Color(0xFF24A184)],
  );

  static const LinearGradient cashIconGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFFFD194), Color(0xFFFFB463)],
  );

  static const LinearGradient stockIconGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFFFB4B4), Color(0xFFFF8E8E)],
  );

  static const LinearGradient etfIconGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFA9D8FF), Color(0xFF72B6F2)],
  );

  static const LinearGradient custodyBannerGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFE8F8F0), Color(0xFFE8F3FF)],
  );

  static const List<BoxShadow> softShadow = [
    BoxShadow(
      color: Color(0x102B3A55),
      blurRadius: 18,
      offset: Offset(0, 6),
    ),
    BoxShadow(
      color: Color(0x062B3A55),
      blurRadius: 4,
      offset: Offset(0, 1),
    ),
  ];

  static const List<BoxShadow> heroShadow = [
    BoxShadow(
      color: Color(0x42FF7058),
      blurRadius: 22,
      offset: Offset(0, 10),
    ),
  ];

  static const List<BoxShadow> parentHeroShadow = [
    BoxShadow(
      color: Color(0x302B3A55),
      blurRadius: 20,
      offset: Offset(0, 8),
    ),
  ];

  static const List<BoxShadow> fabShadow = [
    BoxShadow(
      color: Color(0x4DFF7659),
      blurRadius: 16,
      offset: Offset(0, 7),
    ),
  ];

  static Color parseHex(String hex, [Color fallback = coralStart]) {
    final cleaned = hex.replaceAll('#', '');
    if (cleaned.length != 6) return fallback;
    final val = int.tryParse('FF$cleaned', radix: 16);
    return val == null ? fallback : Color(val);
  }
}

class AppTheme {
  const AppTheme._();

  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.coralStart,
      brightness: Brightness.light,
      surface: AppColors.outerBg,
      onSurface: AppColors.inkSlate,
      primary: AppColors.coralStart,
      onPrimary: Colors.white,
      secondary: AppColors.growTeal,
      onSecondary: Colors.white,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: AppColors.outerBg,
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.outerBg,
        foregroundColor: AppColors.inkSlate,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      textTheme: const TextTheme(
        headlineSmall: TextStyle(fontSize: 22, fontWeight: FontWeight.w600, color: AppColors.inkSlate),
        titleMedium: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.inkSlate),
        bodyMedium: TextStyle(fontSize: 14, height: 1.45, color: AppColors.inkSlate),
        bodySmall: TextStyle(fontSize: 12, height: 1.4, color: AppColors.inkMuted),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.outerBg,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: AppColors.coralStart, width: 1.5),
        ),
      ),
    );
  }
}
