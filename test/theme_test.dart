import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tasktree/accent_schemes.dart';
import 'package:tasktree/app_state.dart';
import 'package:tasktree/main.dart';
import 'package:tasktree/models.dart';
import 'package:tasktree/screens/home_screen.dart';
import 'package:tasktree/screens/project_screen.dart';
import 'package:tasktree/storage.dart';

/// 测试用存储：不触碰平台插件
class _NoOpStorage extends StorageService {
  @override
  Future<AppData> load() async => AppData.empty();

  @override
  Future<void> save(AppData data) async {}
}

/// 与 main.dart 一致的顶层结构：状态变化时切换页面，并套用真实主题
Widget _wrapWithTheme(AppState state, ThemeMode mode) => ListenableBuilder(
  listenable: state,
  builder: (context, _) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildTaskTreeTheme(Brightness.light),
    darkTheme: buildTaskTreeTheme(Brightness.dark),
    themeMode: mode,
    home: state.currentProjectId == null
        ? HomeScreen(state: state)
        : ProjectScreen(state: state),
  ),
);

void main() {
  testWidgets('真实主题下首页与项目页正常渲染（明暗双主题）', (tester) async {
    final state = AppState(storage: _NoOpStorage());
    addTearDown(state.dispose);
    state.addProject(name: '测试项目', description: '描述');
    final pid = state.projects.single.id;
    state.addTask(pid, title: '任务一');
    final parent = state.addTask(pid, title: '父任务');
    state.addTask(
      pid,
      parentId: parent.id,
      title: '子任务',
      status: TaskStatus.doing,
    );
    await tester.pump(const Duration(milliseconds: 400));

    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      // 每轮从首页开始（上一轮结尾已 closeProject 回到首页）
      await tester.pumpWidget(_wrapWithTheme(state, mode));
      await tester.pumpAndSettle();

      // 首页：项目卡片渲染
      expect(find.text('测试项目'), findsOneWidget);
      expect(find.text('新建项目'), findsOneWidget);

      // 进入项目页：任务行渲染
      await tester.tap(find.text('测试项目'));
      await tester.pumpAndSettle();
      expect(find.text('任务一'), findsOneWidget);

      // 展开父任务 → 子任务行出现（closeProject 不清空展开状态，
      // 第二轮可能已展开，此时再点会折叠，故按需点击）
      if (find.text('子任务').evaluate().isEmpty) {
        await tester.tap(find.text('父任务'));
        await tester.pumpAndSettle();
      }
      expect(find.text('子任务'), findsOneWidget);

      state.closeProject();
      await tester.pumpAndSettle();
    }

    // 冲刷自动保存 Timer（400ms 防抖）
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets('每套强调色方案 × 背景基调下首页均正常渲染', (tester) async {
    final state = AppState(storage: _NoOpStorage());
    addTearDown(state.dispose);
    state.addProject(name: '测试项目');
    await tester.pump(const Duration(milliseconds: 400));

    for (final palette in AccentPalette.values) {
      for (final base in BaseTone.values) {
        await tester.pumpWidget(MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildTaskTreeTheme(
            Brightness.light,
            palette: palette,
            base: base,
          ),
          home: HomeScreen(state: state),
        ));
        await tester.pumpAndSettle();
        expect(find.text('TaskTree'), findsOneWidget);
        expect(find.text('测试项目'), findsOneWidget);
      }
    }

    await tester.pump(const Duration(milliseconds: 400));
  });
}