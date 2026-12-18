import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tasktree/app_state.dart';
import 'package:tasktree/models.dart';
import 'package:tasktree/motion.dart';
import 'package:tasktree/screens/home_screen.dart';
import 'package:tasktree/screens/project_screen.dart';
import 'package:tasktree/screens/task_editor.dart';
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

/// 各任务行树状连接线层（AnimatedOpacity）的当前目标透明度。
/// 连接线层常驻（列表视图时全透明），随视图切换淡入/淡出。
Iterable<double> _treeGuideOpacities(WidgetTester tester) => tester
    .widgetList<AnimatedOpacity>(
      find.ancestor(
        of: find.byKey(kTreeGuideKey),
        matching: find.byType(AnimatedOpacity),
      ),
    )
    .map((w) => w.opacity);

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

  group('任务行点击行为', () {
    // 注意：用 _wrapWithState 包装（含 ListenableBuilder），
    // 状态变化才会驱动重建——与 main.dart 顶层结构一致
    testWidgets('点击叶子任务行直接进入编辑页（占满屏幕）', (tester) async {
      final state = AppState(storage: _NoOpStorage());
      addTearDown(state.dispose);
      state.addProject(name: 'P');
      final pid = state.projects.single.id;
      state.addTask(pid, title: '叶子任务');
      await tester.pump(const Duration(milliseconds: 400));
      state.openProject(pid);

      await tester.pumpWidget(_wrapWithState(state));
      await tester.tap(find.text('叶子任务'));
      await tester.pumpAndSettle();
      expect(find.text('编辑任务'), findsOneWidget); // 对话框标题

      // 编辑页占满屏幕：测试屏 800×600，对话框四周留 12px 边距
      final surface = tester.getSize(find.byKey(kTaskEditorSurfaceKey));
      expect(surface.width, closeTo(776, 2));
      expect(surface.height, closeTo(576, 2));

      // 取消关闭对话框
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(find.text('编辑任务'), findsNothing);
      await tester.pump(const Duration(milliseconds: 400));
    });

    testWidgets('点击父任务行仍为展开/折叠（不进编辑页）', (tester) async {
      final state = AppState(storage: _NoOpStorage());
      addTearDown(state.dispose);
      state.addProject(name: 'P');
      final pid = state.projects.single.id;
      final parent = state.addTask(pid, title: '父任务');
      state.addTask(pid, parentId: parent.id, title: '子任务');
      await tester.pump(const Duration(milliseconds: 400));
      state.openProject(pid);

      await tester.pumpWidget(_wrapWithState(state));
      await tester.pumpAndSettle();
      // addTask 自动展开父任务 → 子任务行可见
      expect(find.text('子任务'), findsOneWidget);

      // 点击父任务行 → 折叠，编辑页不出现
      await tester.tap(find.text('父任务'));
      await tester.pumpAndSettle();
      expect(find.text('子任务'), findsNothing);
      expect(find.text('编辑任务'), findsNothing);

      // 再点 → 重新展开
      await tester.tap(find.text('父任务'));
      await tester.pumpAndSettle();
      expect(find.text('子任务'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 400));
    });

    testWidgets('编辑页标题为空时保存按钮禁用，输入后恢复', (tester) async {
      final state = AppState(storage: _NoOpStorage());
      addTearDown(state.dispose);
      state.addProject(name: 'P');
      final pid = state.projects.single.id;
      state.addTask(pid, title: '任务');
      await tester.pump(const Duration(milliseconds: 400));
      state.openProject(pid);

      await tester.pumpWidget(_wrapWithState(state));
      await tester.tap(find.text('任务'));
      await tester.pumpAndSettle();

      FilledButton saveButton() =>
          tester.widget<FilledButton>(find.widgetWithText(FilledButton, '保存'));

      // 清空标题 → 保存禁用
      await tester.enterText(find.byType(TextField).first, '');
      await tester.pump();
      expect(saveButton().onPressed, isNull);

      // 输入标题 → 恢复可用；保存后行标题更新
      await tester.enterText(find.byType(TextField).first, '新标题');
      await tester.pump();
      expect(saveButton().onPressed, isNotNull);
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(find.text('新标题'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 400));
    });
  });

  group('编辑页宽屏布局', () {
    testWidgets('双栏各自上下居中：左右列垂直中心重合', (tester) async {
      final state = AppState(storage: _NoOpStorage());
      addTearDown(state.dispose);
      state.addProject(name: 'P');
      final pid = state.projects.single.id;
      state.addTask(pid, title: '叶子任务');
      await tester.pump(const Duration(milliseconds: 400));
      state.openProject(pid);

      await tester.pumpWidget(_wrapWithState(state));
      await tester.tap(find.text('叶子任务'));
      await tester.pumpAndSettle();

      // 测试屏 800×600 → 宽屏双栏；全部限定在对话框内查找
      final dialog = find.byType(Dialog);
      final titleRect = tester.getRect(find.ancestor(
        of: find.descendant(of: dialog, matching: find.text('任务标题')),
        matching: find.byType(TextField),
      ));
      final notesRect = tester.getRect(find.ancestor(
        of: find.descendant(of: dialog, matching: find.text('备注（可选）')),
        matching: find.byType(TextField),
      ));
      final progressTop =
          tester.getRect(find.descendant(of: dialog, matching: find.text('进度')))
              .top;
      final dueBottom = tester
          .getRect(find.descendant(
            of: dialog,
            matching: find.widgetWithText(OutlinedButton, '设置截止日期'),
          ))
          .bottom;

      // 两栏均取自然高度、在 Row 内垂直居中 → 垂直中心重合
      final leftCenter = (titleRect.top + notesRect.bottom) / 2;
      final rightCenter = (progressTop + dueBottom) / 2;
      expect(leftCenter, closeTo(rightCenter, 0.5));

      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 400));
    });
  });

  group('删除流程', () {
    testWidgets('确认删除后任务消失并出现撤销 SnackBar（对话框退场 + 行退场）',
        (tester) async {
      final state = AppState(storage: _NoOpStorage());
      addTearDown(state.dispose);
      state.addProject(name: 'P');
      final pid = state.projects.single.id;
      state.addTask(pid, title: '任务A');
      await tester.pump(const Duration(milliseconds: 400));
      state.openProject(pid);

      await tester.pumpWidget(_wrapWithState(state));
      await tester.pumpAndSettle();

      // 行菜单 → 删除任务 → 确认对话框
      await tester.tap(find.byTooltip('更多操作').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除任务'));
      await tester.pumpAndSettle();

      // 点「删除」：对话框退场 + 行退场（收拢+淡出）均为有限时长动画，
      // settle 走完整个编排：对话框退场 → 行退场 → 删除 → SnackBar
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      expect(find.text('任务A'), findsNothing);
      expect(find.textContaining('已删除'), findsOneWidget);

      // 冲刷：SnackBar 自动消失（5s）+ 自动保存防抖（400ms）
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });

    testWidgets('撤销 SnackBar：5 秒后自动消失（真实结构 + 自动保存冲刷）',
        (tester) async {
      final state = AppState(storage: _NoOpStorage());
      addTearDown(state.dispose);
      state.addProject(name: 'P');
      final pid = state.projects.single.id;
      state.addTask(pid, title: '任务A');
      await tester.pump(const Duration(milliseconds: 400));
      state.openProject(pid);

      // 忠实复刻 main.dart 结构：ListenableBuilder 内包 ScaffoldMessenger
      // （GlobalKey 保活）+ MaterialApp，删除触发 notifyListeners 重建
      final messengerKey = GlobalKey<ScaffoldMessengerState>();
      await tester.pumpWidget(ListenableBuilder(
        listenable: state,
        builder: (context, _) => ScaffoldMessenger(
          key: messengerKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: ProjectScreen(state: state),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('更多操作').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除任务'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      expect(find.textContaining('已删除'), findsOneWidget);

      // 冲刷删除触发的自动保存（400ms 防抖 → save → 可能的 notifyListeners）
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.textContaining('已删除'), findsOneWidget);

      // 5 秒后自动消失
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.textContaining('已删除'), findsNothing);

      // 冲刷自动保存防抖（400ms）
      await tester.pump(const Duration(milliseconds: 400));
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
        progress: 100,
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
      // 把父任务自身进度设为 100（父任务 setter 被忽略，显示跟随子任务汇总）
      state.updateTask(p.id, title: 'p', notes: '', progress: 100);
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

      // 默认列表视图：连接线层常驻但全透明（淡出态）
      expect(find.byKey(kTreeGuideKey), findsNWidgets(2));
      expect(_treeGuideOpacities(tester), everyElement(0.0));

      // 切换到树状视图 → 每行（父 + 子）连接线层淡入至全不透明
      await tester.tap(find.byTooltip('切换为树状视图'));
      await tester.pumpAndSettle();
      expect(find.byKey(kTreeGuideKey), findsNWidgets(2));
      expect(_treeGuideOpacities(tester), everyElement(1.0));

      // 切换回列表视图 → 连接线层淡出至全透明
      await tester.tap(find.byTooltip('切换为列表视图'));
      await tester.pumpAndSettle();
      expect(find.byKey(kTreeGuideKey), findsNWidgets(2));
      expect(_treeGuideOpacities(tester), everyElement(0.0));

      // 冲刷视图切换触发的自动保存 Timer（400ms 防抖）
      await tester.pump(const Duration(milliseconds: 400));
    });
  });

  group('顶部统计栏位展开/折叠点击', () {
    testWidgets('点击顶部统计栏位（进度条/统计文字）在全部展开与全部折叠间切换',
        (tester) async {
      final state = AppState(storage: _NoOpStorage());
      addTearDown(state.dispose);
      state.addProject(name: 'P');
      final pid = state.projects.single.id;
      final p = state.addTask(pid, title: '父任务');
      state.addTask(pid, parentId: p.id, title: '子任务');
      await tester.pump(const Duration(milliseconds: 400));
      state.openProject(pid);

      await tester.pumpWidget(_wrapWithState(state));
      await tester.pumpAndSettle();

      // addTask 自动展开父任务 → 已全展开：进度栏提示折叠
      expect(find.text('子任务'), findsOneWidget);
      expect(find.byTooltip('全部折叠'), findsOneWidget);

      // 点击进度栏 → 全部折叠：子任务隐藏，提示变为展开
      await tester.tap(find.byTooltip('全部折叠'));
      await tester.pumpAndSettle();
      expect(find.text('子任务'), findsNothing);
      expect(find.byTooltip('全部展开'), findsOneWidget);

      // 再点 → 全部展开
      await tester.tap(find.byTooltip('全部展开'));
      await tester.pumpAndSettle();
      expect(find.text('子任务'), findsOneWidget);
      expect(find.byTooltip('全部折叠'), findsOneWidget);

      // 点击统计文字区域（统计栏位整体响应）同样切换
      await tester.tap(find.textContaining('个任务'));
      await tester.pumpAndSettle();
      expect(find.text('子任务'), findsNothing);
      await tester.tap(find.textContaining('个任务'));
      await tester.pumpAndSettle();
      expect(find.text('子任务'), findsOneWidget);

      // 进度条上方空白区（统计栏位内边距带）同样响应点击
      final tapAboveBar = tester
              .getRect(find.byType(LinearProgressIndicator))
              .center -
          const Offset(0, 12);
      await tester.tapAt(tapAboveBar);
      await tester.pumpAndSettle();
      expect(find.text('子任务'), findsNothing);
      await tester.tapAt(tapAboveBar);
      await tester.pumpAndSettle();
      expect(find.text('子任务'), findsOneWidget);
    });
  });

  group('动效', () {
    testWidgets('任务行进场：打开项目后播放一次，settle 后完全可见',
        (tester) async {
      final state = AppState(storage: _NoOpStorage());
      addTearDown(state.dispose);
      state.addProject(name: 'P');
      final pid = state.projects.single.id;
      state.addTask(pid, title: '任务A');
      await tester.pump(const Duration(milliseconds: 400));
      state.openProject(pid);

      await tester.pumpWidget(_wrapWithState(state));
      // 进场动画进行中（200ms）：行尚未完全不透明
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        tester.widget<Opacity>(find.byKey(kRowEnterKey).first).opacity,
        lessThan(1.0),
      );
      await tester.pumpAndSettle();
      expect(find.text('任务A'), findsOneWidget);
      // 进场动画结束：完全不透明
      expect(
        tester.widget<Opacity>(find.byKey(kRowEnterKey).first).opacity,
        1.0,
      );
      // 冲刷自动保存 Timer（400ms 防抖）
      await tester.pump(const Duration(milliseconds: 400));
    });

    testWidgets('进度条填充补间：进度变化后补间到目标值', (tester) async {
      final state = AppState(storage: _NoOpStorage());
      addTearDown(state.dispose);
      state.addProject(name: 'P');
      final pid = state.projects.single.id;
      final task = state.addTask(pid, title: '任务');
      await tester.pump(const Duration(milliseconds: 400));
      state.openProject(pid);

      await tester.pumpWidget(_wrapWithState(state));
      await tester.pumpAndSettle();

      final bar = find.byType(LinearProgressIndicator);
      // 初始待办 → 进度 0%
      expect(tester.widget<LinearProgressIndicator>(bar).value, 0.0);

      // 待办 → 进行中：进度 0% → 50%，进度条补间推进（非瞬变）
      state.cycleStatus(task.id);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        tester.widget<LinearProgressIndicator>(bar).value,
        lessThan(0.5),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<LinearProgressIndicator>(bar).value,
        closeTo(0.5, 0.001),
      );
      // 冲刷自动保存 Timer（400ms 防抖）
      await tester.pump(const Duration(milliseconds: 400));
    });

    testWidgets('对话框进场 pop：settle 后对话框完整可见可操作',
        (tester) async {
      final state = AppState(storage: _NoOpStorage());
      addTearDown(state.dispose);
      state.addProject(name: 'P');
      final pid = state.projects.single.id;
      state.addTask(pid, title: '叶子任务');
      await tester.pump(const Duration(milliseconds: 400));
      state.openProject(pid);

      await tester.pumpWidget(_wrapWithState(state));
      await tester.pumpAndSettle();

      // 点击叶子任务行 → 编辑对话框进场（pop：opacity 0→1 + scale 0.94→1）
      await tester.tap(find.text('叶子任务'));
      await tester.pump();
      final popScale = find.descendant(
        of: find.byType(PopIn),
        matching: find.byType(ScaleTransition),
      );
      expect(
        tester.widget<ScaleTransition>(popScale).animation.value,
        lessThan(1.0),
      );
      await tester.pumpAndSettle();
      expect(find.text('编辑任务'), findsOneWidget);
      expect(tester.widget<ScaleTransition>(popScale).animation.value, 1.0);

      // 取消关闭对话框
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(find.text('编辑任务'), findsNothing);
      // 冲刷自动保存 Timer（400ms 防抖）
      await tester.pump(const Duration(milliseconds: 400));
    });

    testWidgets('状态 chip 选中时左右扩张动效：补间到加宽终态', (tester) async {
      final state = AppState(storage: _NoOpStorage());
      addTearDown(state.dispose);
      state.addProject(name: 'P');
      final pid = state.projects.single.id;
      state.addTask(pid, title: '任务');
      await tester.pump(const Duration(milliseconds: 400));
      state.openProject(pid);

      await tester.pumpWidget(_wrapWithState(state));
      await tester.tap(find.text('任务'));
      await tester.pumpAndSettle();

      final todo = find.widgetWithText(ChoiceChip, '待处理');
      final doing = find.widgetWithText(ChoiceChip, '进行中');
      // 初始：待处理选中（扩张态）、进行中未选中（基础宽）
      final baseWidth = tester.getSize(doing).width;
      final expandedWidth = tester.getSize(todo).width;
      expect(expandedWidth, greaterThan(baseWidth));

      // 点击进行中 → 扩张补间开始（60ms 时处于中间态，非瞬变）
      await tester.tap(doing);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final midWidth = tester.getSize(doing).width;
      expect(midWidth, greaterThan(baseWidth));
      expect(midWidth, lessThan(expandedWidth));

      await tester.pumpAndSettle();
      // settle：进行中达扩张宽，待处理收回基础宽
      expect(tester.getSize(doing).width, closeTo(expandedWidth, 0.5));
      expect(tester.getSize(todo).width, closeTo(baseWidth, 0.5));

      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      // 冲刷自动保存 Timer（400ms 防抖）
      await tester.pump(const Duration(milliseconds: 400));
    });
  });
}
