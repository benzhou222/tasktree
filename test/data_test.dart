import 'package:flutter_test/flutter_test.dart';
import 'package:tasktree/app_state.dart';
import 'package:tasktree/models.dart';
import 'package:tasktree/storage.dart';

/// 测试用存储：不触碰平台插件
class _NoOpStorage extends StorageService {
  @override
  Future<AppData> load() async => AppData.empty();

  @override
  Future<void> save(AppData data) async {}
}

/// 保存必定失败的存储：验证 saveError 显性化
class _FailingStorage extends StorageService {
  @override
  Future<AppData> load() async => AppData.empty();

  @override
  Future<void> save(AppData data) async => throw StateError('disk full');
}

void main() {
  test('撤销恢复被删任务子树；撤销为单层', () {
    final state = AppState(storage: _NoOpStorage());
    addTearDown(state.dispose);
    state.addProject(name: 'P');
    final pid = state.projects.single.id;
    final parent = state.addTask(pid, title: '父');
    state.addTask(pid, parentId: parent.id, title: '子');

    state.deleteTask(parent.id);
    expect(state.projectById(pid)!.roots, isEmpty);

    state.performUndo();
    final restored = state.projectById(pid)!.roots.single;
    expect(restored.title, '父');
    expect(restored.children.single.title, '子');

    // 单层撤销：恢复后再撤销不改变数据
    state.performUndo();
    expect(state.projectById(pid)!.roots.single.title, '父');
  });

  test('performUndo 不清空剪贴板', () {
    final state = AppState(storage: _NoOpStorage());
    addTearDown(state.dispose);
    state.addProject(name: 'P');
    final pid = state.projects.single.id;
    final a = state.addTask(pid, title: 'a');
    final b = state.addTask(pid, title: 'b');
    state.copyTask(a.id);
    state.deleteTask(b.id);
    state.performUndo();
    // 剪贴板是游离深拷贝，与删除无关：撤销后仍可粘贴
    expect(state.hasClipboard, isTrue);
    expect(state.clipboardTitle, 'a');
  });

  test('importJson 清空撤销快照（旧快照不得回滚导入数据）', () {
    final state = AppState(storage: _NoOpStorage());
    addTearDown(state.dispose);
    state.addProject(name: 'P');
    final pid = state.projects.single.id;
    state.addTask(pid, title: 't');
    final json = state.exportJson();
    state.deleteTask(state.projectById(pid)!.roots.single.id);
    expect(state.hasUndo, isTrue);
    expect(state.importJson(json), isTrue);
    expect(state.hasUndo, isFalse);
    expect(state.projectById(pid)!.roots, hasLength(1));
  });

  test('撤销恢复被删项目', () {
    final state = AppState(storage: _NoOpStorage());
    addTearDown(state.dispose);
    state.addProject(name: 'A');
    state.addProject(name: 'B');
    state.deleteProject(state.projects.first.id);
    expect(state.projects.length, 1);
    state.performUndo();
    expect(state.projects.length, 2);
  });

  test('exportJson / importJson 往返一致', () {
    final state = AppState(storage: _NoOpStorage());
    addTearDown(state.dispose);
    state.addProject(name: 'P', description: 'd');
    final pid = state.projects.single.id;
    state.addTask(pid, title: 't', progress: 50);
    final json = state.exportJson();

    final other = AppState(storage: _NoOpStorage());
    addTearDown(other.dispose);
    expect(other.importJson(json), isTrue);
    final imported = other.projectById(other.projects.single.id)!;
    expect(imported.name, 'P');
    expect(imported.roots.single.title, 't');
    expect(imported.roots.single.status, TaskStatus.doing);
  });

  test('importJson 拒绝畸形数据且不改动当前数据', () {
    final state = AppState(storage: _NoOpStorage());
    addTearDown(state.dispose);
    state.addProject(name: 'P');

    expect(state.importJson('not json'), isFalse);
    expect(state.importJson('[]'), isFalse);
    expect(state.importJson('{"projects": 42}'), isFalse);
    expect(state.projects.single.name, 'P');
  });

  testWidgets('保存失败置 saveError、成功后清除', (tester) async {
    final failing = AppState(storage: _FailingStorage());
    addTearDown(failing.dispose);
    failing.addProject(name: 'P');
    // 推进过 400ms 防抖窗口，再冲刷微任务让异步保存完成
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(failing.saveError, contains('保存失败'));

    final ok = AppState(storage: _NoOpStorage());
    addTearDown(ok.dispose);
    ok.addProject(name: 'P');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(ok.saveError, isNull);
  });
}