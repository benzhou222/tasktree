import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tasktree/app_state.dart';
import 'package:tasktree/models.dart';
import 'package:tasktree/screens/home_screen.dart';
import 'package:tasktree/storage.dart';

/// 测试用存储：不触碰平台插件
class _NoOpStorage extends StorageService {
  @override
  Future<AppData> load() async => AppData.empty();

  @override
  Future<void> save(AppData data) async {}
}

void main() {
  testWidgets('首页渲染项目卡片并显示进度', (tester) async {
    final state = AppState(storage: _NoOpStorage());
    addTearDown(state.dispose);
    state.addProject(name: '测试项目', description: '描述');
    await tester.pump(const Duration(milliseconds: 400)); // 冲刷自动保存 Timer

    await tester.pumpWidget(MaterialApp(home: HomeScreen(state: state)));

    expect(find.text('测试项目'), findsOneWidget);
    expect(find.text('0 个子任务 · 0 个已完成'), findsOneWidget);
    expect(find.text('新建项目'), findsOneWidget);
  });

  testWidgets('空状态提示', (tester) async {
    final state = AppState(storage: _NoOpStorage());
    addTearDown(state.dispose);

    await tester.pumpWidget(MaterialApp(home: HomeScreen(state: state)));

    expect(find.text('还没有项目'), findsOneWidget);
  });

  testWidgets('首页可切换主题模式', (tester) async {
    final state = AppState(storage: _NoOpStorage());
    addTearDown(state.dispose);
    state.addProject(name: '测试项目');
    await tester.pump(const Duration(milliseconds: 400)); // 冲刷自动保存 Timer

    await tester.pumpWidget(MaterialApp(home: HomeScreen(state: state)));

    // 打开主题菜单 → 选择「深色」
    await tester.tap(find.byTooltip('主题模式'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('深色'));
    await tester.pumpAndSettle();

    expect(state.themeMode, ThemePreference.dark);
    // 冲刷 setThemeMode 触发的自动保存 Timer（400ms 防抖）
    await tester.pump(const Duration(milliseconds: 400));
  });
}
