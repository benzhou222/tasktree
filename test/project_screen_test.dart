import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tasktree/app_state.dart';
import 'package:tasktree/models.dart';
import 'package:tasktree/screens/home_screen.dart';
import 'package:tasktree/screens/project_screen.dart';
import 'package:tasktree/screens/task_tile.dart';
import 'package:tasktree/storage.dart';

/// 测试用存储：不触碰平台插件
class _NoOpStorage extends StorageService {
  @override
  Future<AppData> load() async => AppData.empty();

  @override
  Future<void> save(AppData data) async {}
}

/// 与 main.dart 一致的顶层结构：状态变化时切换页面
Widget _wrapWithState(AppState state) => ListenableBuilder(
  listenable: state,
  builder: (context, _) => MaterialApp(
    debugShowCheckedModeBanner: false,
    home: state.currentProjectId == null
        ? HomeScreen(state: state)
        : ProjectScreen(state: state),
  ),
);

/// 长按 [fromId] 任务行并拖放到 [toId] 任务行上。
/// [dyFraction] 为落点在目标行高度上的相对位置（0=顶部，1=底部）：
/// 上 1/4 → 插到前面；中 1/2 → 成为其子任务；下 1/4 → 插到后面。
Future<void> _dragTaskOnto(
  WidgetTester tester,
  String fromId,
  String toId,
  double dyFraction,
) async {
  final fromRect = tester.getRect(find.byKey(ValueKey(fromId)));
  final toRect = tester.getRect(find.byKey(ValueKey(toId)));
  final gesture = await tester.startGesture(
    Offset(fromRect.center.dx, fromRect.center.dy),
  );
  await tester.pump(const Duration(milliseconds: 300)); // 长按触发拖动
  await gesture.moveTo(
    Offset(toRect.center.dx, toRect.top + toRect.height * dyFraction),
  );
  await tester.pump();
  await gesture.up();
  await tester.pumpAndSettle();
  // 冲刷 reorderTask 触发的自动保存 Timer（400ms 防抖）
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  group('项目页导航', () {
    testWidgets('点击返回按钮回到首页', (tester) async {
      final state = AppState(storage: _NoOpStorage());
      addTearDown(state.dispose);
      state.addProject(name: 'P1');
      await tester.pump(const Duration(milliseconds: 400)); // 冲刷自动保存 Timer
      state.openProject(state.projects.single.id);

      await tester.pumpWidget(_wrapWithState(state));
      expect(find.text('P1'), findsOneWidget); // 项目页 AppBar 标题

      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();

      expect(state.currentProjectId, isNull);
      expect(find.text('TaskTree'), findsOneWidget); // 已回到首页
      expect(find.text('新建项目'), findsOneWidget);
    });
  });

  group('任务行拖拽（统一入口：位置调整 + 改变层级）', () {
    testWidgets('落在目标行上 1/4 → 插到其前面成为同级', (tester) async {
      final state = AppState(storage: _NoOpStorage());
      addTearDown(state.dispose);
      state.addProject(name: 'P');
      final pid = state.projects.single.id;
      final b = state.addTask(pid, title: 'b');
      final a = state.addTask(pid, title: 'a');
      await tester.pump(const Duration(milliseconds: 400));
      state.openProject(pid);

      await tester.pumpWidget(MaterialApp(home: ProjectScreen(state: state)));

      // 根顺序 [b, a]；从 a 行拖到 b 行上 1/4 → 插到 b 前面 → [a, b]
      await _dragTaskOnto(tester, a.id, b.id, 0.1);

      expect(state.projects.single.roots.map((n) => n.title).toList(), [
        'a',
        'b',
      ]);
      expect(b.children, isEmpty); // 边缘区只做位置调整，不改变层级
    });

    testWidgets('落在目标行下 1/4 → 插到其后面成为同级', (tester) async {
      final state = AppState(storage: _NoOpStorage());
      addTearDown(state.dispose);
      state.addProject(name: 'P');
      final pid = state.projects.single.id;
      final a = state.addTask(pid, title: 'a');
      final b = state.addTask(pid, title: 'b');
      await tester.pump(const Duration(milliseconds: 400));
      state.openProject(pid);

      await tester.pumpWidget(MaterialApp(home: ProjectScreen(state: state)));

      // 根顺序 [a, b]；从 a 行拖到 b 行下 1/4 → 插到 b 后面 → [b, a]
      await _dragTaskOnto(tester, a.id, b.id, 0.9);

      expect(state.projects.single.roots.map((n) => n.title).toList(), [
        'b',
        'a',
      ]);
    });

    testWidgets('落在目标行中 1/2 → 成为其子任务', (tester) async {
      final state = AppState(storage: _NoOpStorage());
      addTearDown(state.dispose);
      state.addProject(name: 'P');
      final pid = state.projects.single.id;
      final b = state.addTask(pid, title: 'b');
      final a = state.addTask(pid, title: 'a');
      await tester.pump(const Duration(milliseconds: 400));
      state.openProject(pid);

      await tester.pumpWidget(MaterialApp(home: ProjectScreen(state: state)));

      // 从 a 行拖到 b 行中部 → 成为 b 的子任务（追加到末尾）
      await _dragTaskOnto(tester, a.id, b.id, 0.5);

      expect(state.projects.single.roots.map((n) => n.title).toList(), ['b']);
      expect(b.children.map((n) => n.title).toList(), ['a']);
    });

    testWidgets('放入自己的子树被拒绝：任务保持原位', (tester) async {
      final state = AppState(storage: _NoOpStorage());
      addTearDown(state.dispose);
      state.addProject(name: 'P');
      final pid = state.projects.single.id;
      final parent = state.addTask(pid, title: 'parent');
      final child = state.addTask(pid, parentId: parent.id, title: 'child');
      await tester.pump(const Duration(milliseconds: 400));
      state.openProject(pid);

      await tester.pumpWidget(MaterialApp(home: ProjectScreen(state: state)));

      // 把父任务行拖到自己子任务行上 → 拒绝（防止环），原地不动
      await _dragTaskOnto(tester, parent.id, child.id, 0.5);

      expect(state.projects.single.roots.map((n) => n.title).toList(), [
        'parent',
      ]);
      expect(parent.children.map((n) => n.title).toList(), ['child']);
    });

    testWidgets('跨级落在目标行边缘 → 成为目标的同级', (tester) async {
      final state = AppState(storage: _NoOpStorage());
      addTearDown(state.dispose);
      state.addProject(name: 'P');
      final pid = state.projects.single.id;
      final parent = state.addTask(pid, title: 'parent');
      final c1 = state.addTask(pid, parentId: parent.id, title: 'c1');
      final other = state.addTask(pid, title: 'other');
      await tester.pump(const Duration(milliseconds: 400));
      state.openProject(pid);

      await tester.pumpWidget(MaterialApp(home: ProjectScreen(state: state)));

      // c1 是 parent 的子任务；落在根任务 other 上 1/4 → 成为 other 的同级（根级）
      await _dragTaskOnto(tester, c1.id, other.id, 0.1);

      expect(state.projects.single.roots.map((n) => n.title).toList(), [
        'parent',
        'c1',
        'other',
      ]);
      expect(parent.children, isEmpty);
    });
  });

  group('任务行菜单', () {
    testWidgets('上移/下移同级任务', (tester) async {
      final state = AppState(storage: _NoOpStorage());
      addTearDown(state.dispose);
      state.addProject(name: 'P');
      final pid = state.projects.single.id;
      state.addTask(pid, title: 'a');
      state.addTask(pid, title: 'b');
      await tester.pump(const Duration(milliseconds: 400));
      state.openProject(pid);

      await tester.pumpWidget(MaterialApp(home: ProjectScreen(state: state)));

      // 行顺序 [a, b]；打开 b 行的「更多操作」菜单 → 上移 → [b, a]
      await tester.tap(find.byTooltip('更多操作').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('上移'));
      await tester.pumpAndSettle();

      expect(state.projects.single.roots.map((n) => n.title).toList(), [
        'b',
        'a',
      ]);
      // 冲刷 moveTask 触发的自动保存 Timer（400ms 防抖）
      await tester.pump(const Duration(milliseconds: 400));
    });
    testWidgets('复制任务 → 粘贴为子任务（菜单完整流程）', (tester) async {
      final state = AppState(storage: _NoOpStorage());
      addTearDown(state.dispose);
      state.addProject(name: 'P');
      final pid = state.projects.single.id;
      final a = state.addTask(pid, title: 'a');
      final b = state.addTask(pid, title: 'b');
      await tester.pump(const Duration(milliseconds: 400));
      state.openProject(pid);

      await tester.pumpWidget(MaterialApp(home: ProjectScreen(state: state)));

      // 打开 a 行菜单 → 复制任务 → SnackBar 确认
      await tester.tap(find.byTooltip('更多操作').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('复制任务'));
      await tester.pumpAndSettle();
      expect(find.textContaining('已复制'), findsOneWidget);

      // 打开 b 行菜单 → 出现粘贴项 → 粘贴为子任务
      await tester.tap(find.byTooltip('更多操作').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('粘贴为子任务'));
      await tester.pumpAndSettle();

      expect(state.projects.single.roots.map((n) => n.title).toList(), [
        'a',
        'b',
      ]);
      expect(b.children.map((n) => n.title).toList(), ['a']);
      expect(b.children.single.id, isNot(a.id));

      // 冲刷：SnackBar 自动消失 Timer（2s）+ 自动保存防抖 Timer（400ms）
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
    });

    testWidgets('粘贴菜单项仅在剪贴板非空时出现', (tester) async {
      final state = AppState(storage: _NoOpStorage());
      addTearDown(state.dispose);
      state.addProject(name: 'P');
      final pid = state.projects.single.id;
      state.addTask(pid, title: 'a');
      await tester.pump(const Duration(milliseconds: 400));
      state.openProject(pid);

      await tester.pumpWidget(MaterialApp(home: ProjectScreen(state: state)));

      // 剪贴板为空 → 菜单中没有粘贴项
      await tester.tap(find.byTooltip('更多操作'));
      await tester.pumpAndSettle();
      expect(find.text('粘贴为子任务'), findsNothing);
      expect(find.text('粘贴到此任务之后'), findsNothing);

      // 关闭菜单 → 写入剪贴板 → 重新打开菜单 → 粘贴项出现
      await tester.tapAt(const Offset(10, 400));
      await tester.pumpAndSettle();
      state.copyTask(state.projects.single.roots.single.id);
      await tester.tap(find.byTooltip('更多操作'));
      await tester.pumpAndSettle();
      expect(find.text('粘贴为子任务'), findsOneWidget);
      expect(find.text('粘贴到此任务之后'), findsOneWidget);
    });

  });
  group('状态标示（父任务由子任务进度决定）', () {
    testWidgets('父任务进度决定标示：50% → 进行中图标', (tester) async {
      final state = AppState(storage: _NoOpStorage());
      addTearDown(state.dispose);
      state.addProject(name: 'P');
      final pid = state.projects.single.id;
      final p = state.addTask(pid, title: 'p');
      final cDone = state.addTask(
        pid,
        parentId: p.id,
        title: 'c-done',
        status: TaskStatus.done,
      );
      final cTodo = state.addTask(pid, parentId: p.id, title: 'c-todo');
      await tester.pump(const Duration(milliseconds: 400));
      state.openProject(pid);

      await tester.pumpWidget(MaterialApp(home: ProjectScreen(state: state)));

      // p 自身状态还是待办，但子任务进度 50% → 进行中图标（不再看自身状态）
      expect(
        find.descendant(
          of: find.byKey(ValueKey(p.id)),
          matching: find.byIcon(Icons.pending),
        ),
        findsOneWidget,
      );
      // 叶子任务仍按自身状态显示：c-done → 完成，c-todo → 待办
      expect(
        find.descendant(
          of: find.byKey(ValueKey(cDone.id)),
          matching: find.byIcon(Icons.check_circle),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(ValueKey(cTodo.id)),
          matching: find.byIcon(Icons.circle_outlined),
        ),
        findsOneWidget,
      );
    });

    testWidgets('父任务自身状态不再决定标示（子任务全待办 → 待办图标）',
        (tester) async {
      final state = AppState(storage: _NoOpStorage());
      addTearDown(state.dispose);
      state.addProject(name: 'P');
      final pid = state.projects.single.id;
      final p = state.addTask(pid, title: 'p');
      state.addTask(pid, parentId: p.id, title: 'c1');
      // 手动把父任务自身状态设为已完成（旧逻辑会据此显示完成图标）
      state.updateTask(p.id, title: 'p', notes: '', status: TaskStatus.done);
      await tester.pump(const Duration(milliseconds: 400));
      state.openProject(pid);

      await tester.pumpWidget(MaterialApp(home: ProjectScreen(state: state)));

      // 标示跟随子任务进度（0%）→ 待办图标，而不是自身的"已完成"
      expect(
        find.descendant(
          of: find.byKey(ValueKey(p.id)),
          matching: find.byIcon(Icons.circle_outlined),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(ValueKey(p.id)),
          matching: find.byIcon(Icons.check_circle),
        ),
        findsNothing,
      );
    });
  });

  group('视图切换', () {
    testWidgets('树状视图显示层级连接线，可切换回列表视图', (tester) async {
      final state = AppState(storage: _NoOpStorage());
      addTearDown(state.dispose);
      state.addProject(name: 'P');
      final pid = state.projects.single.id;
      state.addTask(pid, title: 'parent');
      state.addTask(
        pid,
        parentId: state.projects.single.roots.single.id,
        title: 'child',
      );
      await tester.pump(const Duration(milliseconds: 400));
      state.openProject(pid);

      await tester.pumpWidget(_wrapWithState(state));

      // 默认列表视图：无连接线绘制层
      expect(find.byKey(kTreeGuideKey), findsNothing);

      // 切换到树状视图 → 每行（父 + 子）都有连接线绘制层
      await tester.tap(find.byTooltip('切换为树状视图'));
      await tester.pumpAndSettle();
      expect(find.byKey(kTreeGuideKey), findsNWidgets(2));

      // 切换回列表视图 → 连接线消失
      await tester.tap(find.byTooltip('切换为列表视图'));
      await tester.pumpAndSettle();
      expect(find.byKey(kTreeGuideKey), findsNothing);

      // 冲刷视图切换触发的自动保存 Timer（400ms 防抖）
      await tester.pump(const Duration(milliseconds: 400));
    });
  });
}
