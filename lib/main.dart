import 'package:flutter/material.dart';

import 'accent_schemes.dart';
import 'app_state.dart';
import 'models.dart';
import 'screens/home_screen.dart';
import 'screens/project_screen.dart';

void main() {
  runApp(const TaskTreeApp());
}

class TaskTreeApp extends StatefulWidget {
  const TaskTreeApp({super.key});

  @override
  State<TaskTreeApp> createState() => _TaskTreeAppState();
}

class _TaskTreeAppState extends State<TaskTreeApp>
    with WidgetsBindingObserver {
  final AppState _state = AppState();
  final GlobalKey<ScaffoldMessengerState> _scaffoldMessengerKey =
      GlobalKey<ScaffoldMessengerState>();
  /// 已提示过的保存错误（避免重复弹 SnackBar）
  String? _lastSaveError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _state.init().then((_) {
      // 数据损坏/读取失败时明确提示用户（而不是静默当作空数据）
      final error = _state.loadError;
      if (error == null) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _scaffoldMessengerKey.currentState?.showSnackBar(
          SnackBar(
            content: Text('数据加载问题：$error'),
            duration: const Duration(seconds: 6),
          ),
        );
      });
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 切后台/失焦时立即冲刷防抖保存，避免最后一次修改丢失
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      _state.flushPendingSave();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _state.dispose();
    super.dispose();
  }

  /// 全局主题：见顶层 [buildTaskTreeTheme]（应用与测试共用）
  ThemeData _theme(Brightness brightness) => buildTaskTreeTheme(
    brightness,
    palette: _state.accentPalette,
    base: _state.baseTone,
  );

  /// 用户保存的主题偏好 → Flutter 的 ThemeMode
  ThemeMode _themeMode() {
    switch (_state.themeMode) {
      case ThemePreference.system:
        return ThemeMode.system;
      case ThemePreference.light:
        return ThemeMode.light;
      case ThemePreference.dark:
        return ThemeMode.dark;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _state,
      builder: (context, _) {
        // 保存失败显性提示（与加载错误同一入口）
        final saveErr = _state.saveError;
        if (saveErr == null) {
          // 保存成功：清除标记，下次失败（哪怕文案相同）仍能提示
          _lastSaveError = null;
        } else if (saveErr != _lastSaveError) {
          _lastSaveError = saveErr;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            _scaffoldMessengerKey.currentState?.showSnackBar(
              SnackBar(
                content: Text(saveErr),
                duration: const Duration(seconds: 6),
              ),
            );
          });
        }
        // 加载中的过渡页也应用同一主题，避免启动瞬间颜色跳变
        final home = _state.loading
            ? const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              )
            : (_state.currentProjectId == null
                ? HomeScreen(state: _state)
                : ProjectScreen(state: _state));
        return ScaffoldMessenger(
          key: _scaffoldMessengerKey,
          child: MaterialApp(
            title: 'TaskTree',
            debugShowCheckedModeBanner: false,
            theme: _theme(Brightness.light),
            darkTheme: _theme(Brightness.dark),
            themeMode: _themeMode(),
            home: home,
          ),
        );
      },
    );
  }
}

/// 构建 TaskTree 全局主题（柔和粉彩新粗野主义）。
///
/// 顶层函数：应用与部件测试共用，保证测试跑在真实主题上。
/// - 配色：暖米白背景 + 墨色粗边框 + 硬偏移阴影（无模糊）；
///   强调色相由 [palette] 方案决定（见 [schemeAccents]）
/// - 组件：粗边框按钮/卡片/输入框/对话框/菜单，小圆角，扁平 AppBar
/// - 排版：标题更重、字距更紧，层级更清晰
ThemeData buildTaskTreeTheme(
  Brightness brightness, {
  AccentPalette palette = AccentPalette.pastel,
  BaseTone base = BaseTone.warm,
}) {
  final light = brightness == Brightness.light;
  final scheme = buildTaskTreeColorScheme(light, palette, base);
  final ink = scheme.outline;
  final tones = baseTones[base]!;
  final baseTheme = ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    brightness: brightness,
    scaffoldBackgroundColor: light ? tones.$1 : tones.$4,
  );
  return baseTheme.copyWith(
    // 排版：标题加重、字距收紧，让层级一目了然
    textTheme: baseTheme.textTheme.copyWith(
      titleLarge: baseTheme.textTheme.titleLarge?.copyWith(
        fontWeight: FontWeight.w800,
        letterSpacing: -0.5,
      ),
      titleMedium: baseTheme.textTheme.titleMedium?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
      ),
      titleSmall: baseTheme.textTheme.titleSmall?.copyWith(
        fontWeight: FontWeight.w700,
      ),
    ),
    // 顶栏：扁平无阴影（2px 墨色底边线由各页面 body 顶部绘制）
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      foregroundColor: scheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontSize: 19,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.4,
        color: scheme.onSurface,
      ),
    ),
    // 卡片：粗边框 + 小圆角（硬阴影由各卡片的 Container 实现）
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surface,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: ink, width: 2.5),
      ),
    ),
    // 悬浮按钮：粗边框 + 小圆角
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: scheme.primary,
      foregroundColor: scheme.onPrimary,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(6),
        side: BorderSide(color: ink, width: 2),
      ),
    ),
    // 按钮：粗边框 + 小圆角 + 加粗文字
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: BorderSide(color: ink, width: 2),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: scheme.onSurface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: scheme.onSurface,
        side: BorderSide(color: ink, width: 2),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    // 输入框：填充式 + 粗边框
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surface,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: BorderSide(color: ink, width: 2),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: BorderSide(color: ink, width: 2),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: BorderSide(color: scheme.primary, width: 2.5),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    ),
    // 对话框：粗边框 + 中圆角
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: ink, width: 2.5),
      ),
      titleTextStyle: TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.4,
        color: scheme.onSurface,
      ),
    ),
    // 分隔线：墨色粗线
    dividerTheme: DividerThemeData(
      color: ink,
      thickness: 2,
      space: 2,
    ),
    // 弹出菜单：粗边框 + 小圆角
    popupMenuTheme: PopupMenuThemeData(
      color: scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(6),
        side: BorderSide(color: ink, width: 2),
      ),
    ),
    // SnackBar：浮动 + 粗边框，表面色底
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: scheme.surface,
      contentTextStyle: TextStyle(
        color: scheme.onSurface,
        fontWeight: FontWeight.w600,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(6),
        side: BorderSide(color: ink, width: 2),
      ),
    ),
    // 进度条：薄荷（进度/完成语义色）
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: scheme.secondary,
    ),
  );
}

/// 粗野主义调色板：手工构造 ColorScheme（种子色无法精确控制粉彩组合）。
/// ink = outline（边框/阴影/主文字）；container 角色承载粉彩填充色。
/// 强调色相来自 [palette] 方案；浅色/深色与容器填充通过明度位移推导。
ColorScheme buildTaskTreeColorScheme(
  bool light,
  AccentPalette palette,
  BaseTone base,
) {
  final seed = ColorScheme.fromSeed(
    seedColor: const Color(0xFF7C6BD9),
    brightness: light ? Brightness.light : Brightness.dark,
  );
  final (accentP, accentS, accentT) = schemeAccents[palette]!;
  final (
    lightBg,
    lightSurface,
    lightOsv,
    darkBg,
    darkSurface,
    darkOs,
    darkOsv,
    darkOutline,
  ) =
      baseTones[base]!;
  const ink = Color(0xFF1A1A1A);
  const darkInk = Color(0xFF221E18);
  const errorLight = Color(0xFFE05252); // 珊瑚红 = 危险语义，不随方案变化
  const errorDark = Color(0xFFE89A94);
  if (light) {
    // 容器色阶：由表面明度逐步压深（低→高 = 浅→深）
    final sL = HSLColor.fromColor(lightSurface).lightness;
    return seed.copyWith(
      primary: accentP,
      onPrimary: contrastInk(accentP, ink),
      secondary: accentS,
      onSecondary: contrastInk(accentS, ink),
      tertiary: accentT,
      onTertiary: contrastInk(accentT, ink),
      error: errorLight,
      onError: contrastInk(errorLight, ink),
      // 容器 = 强调色提明度至粉彩填充
      primaryContainer: atLightness(accentP, 0.80),
      onPrimaryContainer: ink,
      secondaryContainer: atLightness(accentS, 0.80),
      onSecondaryContainer: ink,
      tertiaryContainer: atLightness(accentT, 0.80),
      onTertiaryContainer: ink,
      errorContainer: atLightness(errorLight, 0.80),
      onErrorContainer: ink,
      surface: lightSurface,
      onSurface: ink,
      onSurfaceVariant: lightOsv,
      outline: ink, // 墨黑
      outlineVariant: ink,
      surfaceContainerLowest: lightSurface,
      surfaceContainerLow: lightSurface,
      surfaceContainer: atLightness(lightSurface, sL - 0.05),
      surfaceContainerHigh: atLightness(lightSurface, sL - 0.09),
      surfaceContainerHighest: atLightness(lightSurface, sL - 0.13),
    );
  }
  // 深色模式：强调色提明度、容器降明度（柔和 muted）；
  // 容器色阶由表面明度逐步提亮
  final dL = HSLColor.fromColor(darkSurface).lightness;
  return seed.copyWith(
    primary: atLightness(accentP, 0.75),
    onPrimary: darkInk,
    secondary: atLightness(accentS, 0.75),
    onSecondary: darkInk,
    tertiary: atLightness(accentT, 0.75),
    onTertiary: darkInk,
    error: errorDark,
    onError: darkInk,
    primaryContainer: atLightness(accentP, 0.28),
    onPrimaryContainer: atLightness(accentP, 0.85),
    secondaryContainer: atLightness(accentS, 0.28),
    onSecondaryContainer: atLightness(accentS, 0.85),
    tertiaryContainer: atLightness(accentT, 0.28),
    onTertiaryContainer: atLightness(accentT, 0.85),
    errorContainer: atLightness(errorDark, 0.28),
    onErrorContainer: atLightness(errorDark, 0.85),
    surface: darkSurface,
    onSurface: darkOs,
    onSurfaceVariant: darkOsv,
    outline: darkOutline, // 粗野主义有力描边
    outlineVariant: darkOutline,
    surfaceContainerLowest: darkBg,
    surfaceContainerLow: darkSurface,
    surfaceContainer: atLightness(darkSurface, dL + 0.02),
    surfaceContainerHigh: atLightness(darkSurface, dL + 0.045),
    surfaceContainerHighest: atLightness(darkSurface, dL + 0.065),
  );
}