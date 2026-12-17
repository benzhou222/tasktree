import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tasktree/app_state.dart';
import 'package:tasktree/models.dart';
import 'package:tasktree/screens/project_screen.dart';
import 'package:tasktree/storage.dart';

class _NoOpStorage extends StorageService {
  @override
  Future<AppData> load() async => AppData.empty();

  @override
  Future<void> save(AppData data) async {}
}

void main() {
  testWidgets('行内「新任务」入口与任务行逐列对齐', (tester) async {
    final state = AppState(storage: _NoOpStorage());
    addTearDown(state.dispose);
    state.addProject(name: 'P');
    final pid = state.projects.single.id;
    state.addTask(pid, title: 'task1'); // todo 叶子任务 → circle_outlined
    await tester.pump(const Duration(milliseconds: 400));
    state.openProject(pid);
    await tester.pumpWidget(MaterialApp(home: ProjectScreen(state: state)));
    await tester.pumpAndSettle();

    // 状态列：任务行的状态标示与「新任务」行的「+」应落在同一竖列
    final statusC = tester.getCenter(find.byIcon(Icons.circle_outlined));
    final newRowAddIcon = find.descendant(
      of: find.ancestor(
        of: find.text('新任务'),
        matching: find.byType(InkWell),
      ),
      matching: find.byIcon(Icons.add),
    );
    final addC = tester.getCenter(newRowAddIcon);
    expect(addC.dx, closeTo(statusC.dx, 2));

    // 标题列：任务标题与「新任务」文字应落在同一竖列
    final titleTL = tester.getTopLeft(find.text('task1'));
    final newTL = tester.getTopLeft(find.text('新任务'));
    expect(newTL.dx, closeTo(titleTL.dx, 2));

    await tester.pump(const Duration(milliseconds: 400)); // 冲刷自动保存 Timer
  });
}