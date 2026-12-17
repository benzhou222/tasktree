import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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
Widget _wrap(AppState state) => ListenableBuilder(
  listenable: state,
  builder: (context, _) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildTaskTreeTheme(Brightness.light),
    darkTheme: buildTaskTreeTheme(Brightness.dark),
    home: state.currentProjectId == null
        ? HomeScreen(state: state)
        : ProjectScreen(state: state),
  ),
);

/// 交互压力测试：连续执行各类操作（切换页面/菜单/撤销/对话框），
/// 不应触发任何框架断言（如 InheritedElement dependents 泄漏）。
void main() {
  testWidgets('连续交互不触发框架断言', (tester) async {
    final state = AppState(storage: _NoOpStorage());
    addTearDown(state.dispose);
    state.addProject(name: 'P');
    final pid = state.projects.single.id;
    final parent = state.addTask(pid, title: '父');
    final child = state.addTask(pid, parentId: parent.id, title: '子');
    state.addTask(pid, title: '独立任务');
    await tester.pump(const Duration(milliseconds: 400));

    await tester.pumpWidget(_wrap(state));
    await tester.pumpAndSettle();

    // 进入项目页 + 展开 + 切换状态 + 切换视图
    await tester.tap(find.text('P').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('父'));
    await tester.pumpAndSettle();
    state.cycleStatus(child.id);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('切换为树状视图'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('切换为列表视图'));
    await tester.pumpAndSettle();

    // 首页顶栏各菜单连续切换（配色/基调/主题）
    state.closeProject();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('配色方案'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('落日暖阳'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('背景基调'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('冷调'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('主题模式'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('深色'));
    await tester.pumpAndSettle();

    // 删除 + 撤销（SnackBar 存活期间切换页面）
    final task = state.projectById(pid)!.roots.last;
    state.deleteTask(task.id);
    await tester.pumpAndSettle();
    // 撤销 SnackBar 出现后立刻切页面再撤销
    state.openProject(pid);
    await tester.pumpAndSettle();
    state.performUndo();
    await tester.pumpAndSettle();

    // 打开编辑器对话框再取消
    await tester.tap(find.byTooltip('编辑任务').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    // 删除项目（在项目页内）+ 撤销
    state.closeProject();
    await tester.pumpAndSettle();
    state.deleteProject(pid);
    await tester.pumpAndSettle();
    state.performUndo();
    await tester.pumpAndSettle();

    // 冲刷防抖 Timer
    await tester.pump(const Duration(milliseconds: 400));
  });
}