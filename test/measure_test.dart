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
  testWidgets('行内「新建任务」入口图标与文字整体居中', (tester) async {
    final state = AppState(storage: _NoOpStorage());
    addTearDown(state.dispose);
    state.addProject(name: 'P');
    final pid = state.projects.single.id;
    state.addTask(pid, title: 'task1');
    await tester.pump(const Duration(milliseconds: 400));
    state.openProject(pid);
    await tester.pumpWidget(MaterialApp(home: ProjectScreen(state: state)));
    await tester.pumpAndSettle();

    // 「+」图标与「新建任务」文字作为整体在按钮盒内水平居中
    final inkFinder = find.ancestor(
      of: find.text('新建任务'),
      matching: find.byType(InkWell),
    );
    final btnRect = tester.getRect(inkFinder);
    final iconRect = tester.getRect(
      find.descendant(of: inkFinder, matching: find.byIcon(Icons.add)),
    );
    final textRect = tester.getRect(find.text('新建任务'));
    final contentCenter = (iconRect.left + textRect.right) / 2;
    expect(contentCenter, closeTo(btnRect.center.dx, 2));

    await tester.pump(const Duration(milliseconds: 400)); // 冲刷自动保存 Timer
  });
}