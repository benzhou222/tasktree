import 'package:flutter/material.dart';

/// 强调色配色方案：用户可选的色相组合。
///
/// 结构性语言（粗边框 / 硬阴影 / 排版）不随方案变化；
/// 仅 primary / secondary / tertiary 强调色及其容器填充随方案切换。
/// 错误色（珊瑚红）为危险语义，保持恒定。
enum AccentPalette { pastel, sunset, ocean, berry, mono }

extension AccentPaletteX on AccentPalette {
  String get label {
    switch (this) {
      case AccentPalette.pastel:
        return '粉彩撞色';
      case AccentPalette.sunset:
        return '落日暖阳';
      case AccentPalette.ocean:
        return '海洋清风';
      case AccentPalette.berry:
        return '莓果紫雾';
      case AccentPalette.mono:
        return '水墨单色';
    }
  }
}

/// 每套方案的三个强调色（浅色模式的"深"值）。
/// 深色模式与容器粉彩通过明度位移推导，无需逐色手写。
const Map<AccentPalette, (Color, Color, Color)> schemeAccents = {
  AccentPalette.pastel: (
    Color(0xFF7C6BD9), // 薰衣草
    Color(0xFF2F9E6E), // 薄荷
    Color(0xFFD99A1E), // 奶油黄
  ),
  AccentPalette.sunset: (
    Color(0xFFE8834A), // 蜜桃
    Color(0xFFD65D8E), // 玫瑰
    Color(0xFFF2C14E), // 暖金
  ),
  AccentPalette.ocean: (
    Color(0xFF4A8BC2), // 天蓝
    Color(0xFF2F8F85), // 青绿
    Color(0xFFE9C46A), // 沙金
  ),
  AccentPalette.berry: (
    Color(0xFFD65D8E), // 玫瑰
    Color(0xFF845EC2), // 紫罗兰
    Color(0xFF37A08C), // 青碧
  ),
  AccentPalette.mono: (
    Color(0xFF52525B), // 石墨
    Color(0xFF71717A), // 中灰
    Color(0xFF9A9A9F), // 银灰
  ),
};

/// 按 HSL 明度位移取色：推导深色模式强调色与容器粉彩填充
Color atLightness(Color color, double lightness) =>
    HSLColor.fromColor(color).withLightness(lightness).toColor();

/// 按背景明度选文字色：浅底用墨色、深底用白色
Color contrastInk(Color background, Color ink) =>
    HSLColor.fromColor(background).lightness > 0.55 ? ink : Colors.white;

/// 硬阴影颜色：浅色 = 墨黑；深色 = "墨色"（奶油白）压到中灰明度——
/// 纯黑在深色背景上不可见，半透明白又偏白，不透明中灰最稳。
Color hardShadowColor(ThemeData theme) {
  if (theme.brightness == Brightness.light) return theme.colorScheme.outline;
  return HSLColor.fromColor(theme.colorScheme.outline)
      .withLightness(0.38)
      .toColor();
}

/// 背景基调：浅色/深色模式的底色与表面色族（用户可选）。
///
/// 强调色相与结构语言不变，只换"纸"的底色：
/// 暖纸（默认奶油系）/ 冷调（中性偏蓝灰）/ 纯黑（纯白 + 近黑 OLED 友好）。
enum BaseTone { warm, cool, black }

extension BaseToneX on BaseTone {
  String get label {
    switch (this) {
      case BaseTone.warm:
        return '暖纸调';
      case BaseTone.cool:
        return '冷调';
      case BaseTone.black:
        return '纯黑调';
    }
  }
}

/// 每套基调的底色族：
/// (浅背景, 浅表面, 浅次要文字, 深背景, 深表面, 深主文字, 深次要文字, 深边框)
/// 容器色阶由表面色明度位移推导，无需手写。
const Map<BaseTone, (Color, Color, Color, Color, Color, Color, Color, Color)>
baseTones = {
  BaseTone.warm: (
    Color(0xFFFAF6EE), // 暖米白背景
    Color(0xFFFFFDF7), // 暖纸表面
    Color(0xFF8A8578), // 暖灰次要文字
    Color(0xFF14110C), // 暖炭近黑背景（暗）
    Color(0xFF1D1913), // 暖炭表面（暗）
    Color(0xFFF0E9DC), // 暖奶油主文字
    Color(0xFFA69C8B), // 暖灰次要
    Color(0xFF918878), // 暖中灰边框（暗：边框/分隔线统一取色，勿过白）
  ),
  BaseTone.cool: (
    Color(0xFFE9EEF4), // 冷调浅灰蓝背景（与纯白明显区分）
    Color(0xFFF6F9FC), // 冷白表面
    Color(0xFF6E7781), // 冷灰次要文字
    Color(0xFF12151B), // 冷炭近黑背景（暗）
    Color(0xFF1C2129), // 冷石板表面（暗）
    Color(0xFFE8EBEF), // 冷白主文字
    Color(0xFF9AA3AD), // 冷灰次要
    Color(0xFF878D96), // 冷中灰边框（暗）
  ),
  BaseTone.black: (
    Color(0xFFFFFFFF), // 纯白背景
    Color(0xFFFFFFFF), // 纯白表面
    Color(0xFF7A7A7A), // 中性灰次要文字
    Color(0xFF0C0C0E), // 中性近黑背景（OLED 友好）
    Color(0xFF16161A), // 近黑表面
    Color(0xFFEAEAEA), // 中性白主文字
    Color(0xFF979797), // 中性灰次要
    Color(0xFF838383), // 中性灰边框（暗）
  ),
};