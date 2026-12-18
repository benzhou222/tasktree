import 'package:flutter_test/flutter_test.dart';
import 'package:tasktree/app_state.dart';
import 'package:tasktree/models.dart';
import 'package:tasktree/storage.dart';

/// 测试用存储：不触碰平台插件（单元测试无 Binding，真实存储会报错）
class _NoOpStorage extends StorageService {
  @override
  Future<AppData> load() async => AppData.empty();

  @override
  Future<void> save(AppData data) async {}
}

void main() {
  group('TaskNode 进度计算', () {
    test('叶子任务：进度即状态来源（0=待办 / 1-99=进行中 / 100=已完成）', () {
      expect(TaskNode(title: 'a').progress, 0);
      expect(TaskNode(title: 'a').status, TaskStatus.todo);
      expect(TaskNode(title: 'a', progress: 30).progress, 30);
      expect(TaskNode(title: 'a', progress: 30).status, TaskStatus.doing);
      expect(TaskNode(title: 'a', progress: 100).progress, 100);
      expect(TaskNode(title: 'a', progress: 100).status, TaskStatus.done);
    });

    test('叶子任务：进度越界自动钳制到 0-100', () {
      expect(TaskNode(title: 'a', progress: -20).progress, 0);
      expect(TaskNode(title: 'a', progress: 150).progress, 100);
      final n = TaskNode(title: 'a');
      n.progress = 200;
      expect(n.progress, 100);
      n.progress = -5;
      expect(n.progress, 0);
    });

    test('状态完全由进度派生（statusFromProgress 容差与 isEffectivelyDone 一致）', () {
      expect(statusFromProgress(0), TaskStatus.todo);
      expect(statusFromProgress(0.5), TaskStatus.doing);
      expect(statusFromProgress(99.94), TaskStatus.doing);
      expect(statusFromProgress(99.95), TaskStatus.done);
      expect(statusFromProgress(100), TaskStatus.done);
    });

    test('父任务：进度 = 子任务进度平均值（自动汇总，自身设置被忽略）', () {
      final parent = TaskNode(
        title: 'p',
        children: [
          TaskNode(title: 'c1', progress: 100), // 100
          TaskNode(title: 'c2'), // 0
        ],
      );
      expect(parent.progress, 50);
      // 父任务设置进度不生效（汇总值由子任务决定）
      parent.progress = 10;
      expect(parent.progress, 50);
    });

    test('多级嵌套：进度逐层向上汇总', () {
      final tree = TaskNode(
        title: 'root',
        children: [
          TaskNode(title: 'a', progress: 100),
          TaskNode(
            title: 'b',
            children: [
              TaskNode(title: 'b1', progress: 100),
              TaskNode(title: 'b2'),
            ],
          ),
        ],
      );
      // a=100, b=(100+0)/2=50 → root=(100+50)/2=75
      expect(tree.progress, 75);
    });

    test('子树全部完成时父任务视为完成', () {
      final parent = TaskNode(
        title: 'p',
        children: [
          TaskNode(title: 'c1', progress: 100),
          TaskNode(title: 'c2', progress: 100),
        ],
      );
      expect(parent.isEffectivelyDone, true);
    });

    test('countSubtree / countSubtreeDone 统计正确', () {
      final tree = TaskNode(
        title: 'root',
        children: [
          TaskNode(title: 'a', progress: 100),
          TaskNode(
            title: 'b',
            children: [
              TaskNode(title: 'b1', progress: 100),
              TaskNode(title: 'b2'),
            ],
          ),
        ],
      );
      expect(tree.countSubtree(), 5); // root + a + b + b1 + b2
      expect(tree.countSubtreeDone(), 2); // a、b1
    });
  });

  group('逾期判定', () {
    test('按日期粒度比较：今天截止不算逾期', () {
      final now = DateTime(2026, 12, 17, 15, 30);
      expect(isOverdue(DateTime(2026, 12, 17), now: now), isFalse); // 今天
      expect(isOverdue(DateTime(2026, 12, 16), now: now), isTrue); // 昨天及更早
      expect(isOverdue(DateTime(2027, 1, 1), now: now), isFalse); // 未来
      expect(isOverdue(null, now: now), isFalse);
    });
  });

  group('序列化', () {
    test('TaskNode JSON 往返一致（叶子进度 / 父任务汇总）', () {
      final leaf = TaskNode(
        title: '任务',
        notes: '备注',
        progress: 40,
        dueDate: DateTime.utc(2026, 1, 15),
      );
      final restoredLeaf = TaskNode.fromJson(leaf.toJson());
      expect(restoredLeaf.id, leaf.id);
      expect(restoredLeaf.title, '任务');
      expect(restoredLeaf.notes, '备注');
      expect(restoredLeaf.progress, 40);
      expect(restoredLeaf.status, TaskStatus.doing);
      expect(restoredLeaf.dueDate, DateTime.utc(2026, 1, 15));

      final parent = TaskNode(
        title: '父',
        children: [
          TaskNode(title: 'c1', progress: 100),
          TaskNode(title: 'c2'), // 0
        ],
      );
      final restoredParent = TaskNode.fromJson(parent.toJson());
      expect(restoredParent.progress, 50); // 子任务汇总
      expect(restoredParent.status, TaskStatus.doing);
      expect(restoredParent.children[0].title, 'c1');
      expect(restoredParent.children[0].progress, 100);
      expect(restoredParent.children[0].status, TaskStatus.done);
    });

    test('宽容解析：progress 为浮点数时保留小数，不致整个文件报废', () {
      final n = TaskNode.fromJson({'title': 'a', 'progress': 50.7});
      expect(n.progress, 50.7);
      expect(n.status, TaskStatus.doing);
    });

    test('旧格式迁移：status + manualProgress → progress', () {
      // 手动进度优先（未完成状态）
      final a = TaskNode.fromJson({
        'title': 'a',
        'status': 'doing',
        'manualProgress': 30,
      });
      expect(a.progress, 30);
      expect(a.status, TaskStatus.doing);
      // 已完成状态忽略手动进度（复刻旧版语义）
      final b = TaskNode.fromJson({
        'title': 'b',
        'status': 'done',
        'manualProgress': 30,
      });
      expect(b.progress, 100);
      expect(b.status, TaskStatus.done);
      // 无手动进度 → 按状态推导
      final c = TaskNode.fromJson({'title': 'c', 'status': 'doing'});
      expect(c.progress, 50);
    });

    test('宽容解析：日期字段非字符串时置 null，不抛异常', () {
      final n = TaskNode.fromJson({
        'title': 'a',
        'dueDate': 123,
        'createdAt': 456,
      });
      expect(n.dueDate, isNull);
      expect(n.createdAt, isNotNull); // 解析失败回落为构造默认值
    });

    test('AppData JSON 往返一致', () {
      final data = AppData(
        projects: [
          Project(
            name: '项目1',
            description: 'desc',
            roots: [TaskNode(title: 't1', progress: 100)],
          ),
        ],
      );
      final restored = AppData.fromJson(data.toJson());
      expect(restored.projects.single.name, '项目1');
      expect(restored.projects.single.roots.single.status, TaskStatus.done);
      expect(restored.projects.single.taskCount, 1);
    });

    test('AppData themeMode 往返一致，旧数据缺省为跟随系统', () {
      final data = AppData(themeMode: ThemePreference.dark);
      expect(AppData.fromJson(data.toJson()).themeMode, ThemePreference.dark);
      // 旧版本数据没有 themeMode 字段 → 默认跟随系统
      final legacy = AppData.fromJson({'version': 1});
      expect(legacy.themeMode, ThemePreference.system);
    });

    test('AppData viewMode 往返一致，旧数据缺省为列表视图', () {
      final data = AppData(viewMode: TaskViewMode.tree);
      expect(AppData.fromJson(data.toJson()).viewMode, TaskViewMode.tree);
      // 旧版本数据没有 viewMode 字段 → 默认列表视图
      final legacy = AppData.fromJson({'version': 1});
      expect(legacy.viewMode, TaskViewMode.list);
    });
  });

  group('AppState 操作', () {
    late AppState state;

    setUp(() {
      state = AppState(storage: _NoOpStorage());
      addTearDown(state.dispose);
    });

    test('项目与任务的增删改', () {
      state.addProject(name: 'P');
      final pid = state.projects.single.id;
      final root = state.addTask(pid, title: '根任务');
      final child = state.addTask(pid, parentId: root.id, title: '子任务');

      expect(state.projects.single.roots.length, 1);
      expect(state.projects.single.roots.single.children.length, 1);

      state.updateTask(
        child.id,
        title: '子任务改',
        notes: '',
        progress: 100,
      );
      // 根任务只有一个子任务且已完成 → 汇总进度 100
      expect(state.projects.single.progress, 100);

      state.deleteTask(child.id);
      expect(state.projects.single.roots.single.children, isEmpty);

      state.deleteTask(root.id);
      expect(state.projects.single.roots, isEmpty);
    });

    test('cycleStatus 循环切换', () {
      state.addProject(name: 'P');
      final pid = state.projects.single.id;
      final t = state.addTask(pid, title: 't');
      expect(t.status, TaskStatus.todo);
      state.cycleStatus(t.id);
      expect(t.status, TaskStatus.doing);
      state.cycleStatus(t.id);
      expect(t.status, TaskStatus.done);
      state.cycleStatus(t.id);
      expect(t.status, TaskStatus.todo);
    });

    test('cycleStatus 按派生状态推进进度（任意进度都能进入循环）', () {
      state.addProject(name: 'P');
      final pid = state.projects.single.id;
      final t = state.addTask(pid, title: 't', progress: 30); // doing
      expect(t.status, TaskStatus.doing);
      state.cycleStatus(t.id); // doing → done
      expect(t.progress, 100);
      expect(t.status, TaskStatus.done);
      state.cycleStatus(t.id); // done → todo
      expect(t.progress, 0);
      expect(t.status, TaskStatus.todo);
      state.cycleStatus(t.id); // todo → doing
      expect(t.progress, 50);
      expect(t.status, TaskStatus.doing);
    });

    test('deleteTask 清理整棵子树的展开状态', () {
      state.addProject(name: 'P');
      final pid = state.projects.single.id;
      final root = state.addTask(pid, title: 'r');
      final child = state.addTask(pid, parentId: root.id, title: 'c');
      state.addTask(pid, parentId: child.id, title: 'g');
      // addTask 会自动展开父节点
      expect(state.expanded.contains(root.id), isTrue);
      expect(state.expanded.contains(child.id), isTrue);

      state.deleteTask(child.id);
      expect(state.expanded.contains(child.id), isFalse);
      expect(state.expanded.contains(root.id), isTrue); // 父节点保留

      state.deleteTask(root.id);
      expect(state.expanded.contains(root.id), isFalse);
    });

    test('setSubtreeStatus 作用于整棵子树', () {
      state.addProject(name: 'P');
      final pid = state.projects.single.id;
      final root = state.addTask(pid, title: 'r');
      state.addTask(pid, parentId: root.id, title: 'c1');
      state.addTask(pid, parentId: root.id, title: 'c2');
      state.setSubtreeStatus(root.id, TaskStatus.done);
      expect(state.projects.single.progress, 100);
      expect(root.children.every((c) => c.status == TaskStatus.done), true);
    });

    test('moveTask 同级移动', () {
      state.addProject(name: 'P');
      final pid = state.projects.single.id;
      final a = state.addTask(pid, title: 'a');
      final b = state.addTask(pid, title: 'b');
      final c = state.addTask(pid, title: 'c');
      state.moveTask(c.id, -1);
      expect(state.projects.single.roots.map((n) => n.title).toList(), [
        'a',
        'c',
        'b',
      ]);
      expect([a, b, c].map((n) => n.id).toSet().length, 3);
    });

    test('reorderTask 同级插入（前/后）', () {
      state.addProject(name: 'P');
      final pid = state.projects.single.id;
      final a = state.addTask(pid, title: 'a');
      final b = state.addTask(pid, title: 'b');
      final c = state.addTask(pid, title: 'c');
      // 把 c 移到 a 前面 → [c, a, b]
      state.reorderTask(c.id, a.id, intoChild: false, before: true);
      expect(state.projects.single.roots.map((n) => n.title).toList(), [
        'c',
        'a',
        'b',
      ]);
      // 把 c 移到 b 后面（列表末尾）→ [a, b, c]
      state.reorderTask(c.id, b.id, intoChild: false, before: false);
      expect(state.projects.single.roots.map((n) => n.title).toList(), [
        'a',
        'b',
        'c',
      ]);
    });

    test('reorderTask 跨级拖放：成为目标的同级（父级跟随目标）', () {
      state.addProject(name: 'P');
      final pid = state.projects.single.id;
      final parent = state.addTask(pid, title: 'p');
      final child = state.addTask(pid, parentId: parent.id, title: 'c');
      final other = state.addTask(pid, title: 'o');
      // c 是 p 的子任务；落在根任务 o 的边缘（同级模式）→ 成为 o 的同级
      state.reorderTask(child.id, other.id, intoChild: false, before: true);
      expect(state.projects.single.roots.map((n) => n.title).toList(), [
        'p',
        'c',
        'o',
      ]);
      expect(parent.children, isEmpty);
    });

    test('reorderTask intoChild 成为子任务（含防环）', () {
      state.addProject(name: 'P');
      final pid = state.projects.single.id;
      final parent = state.addTask(pid, title: 'p');
      final child = state.addTask(pid, title: 'c');
      // c 落在 p 上（into 模式）→ 成为 p 的子任务（追加到末尾）
      state.reorderTask(child.id, parent.id, intoChild: true);
      expect(state.projects.single.roots.length, 1);
      expect(parent.children.map((n) => n.title).toList(), ['c']);
      // 不能放入自己的子树（防止环）：c 有子任务 g，p 不能成为 g 的子任务
      final grand = state.addTask(pid, parentId: child.id, title: 'g');
      state.reorderTask(parent.id, grand.id, intoChild: true);
      expect(state.projects.single.roots.map((n) => n.title).toList(), ['p']);
      expect(parent.children.map((n) => n.title).toList(), ['c']);
      // isInSubtree：拖拽 UI 用它拒绝放入自己的子树
      expect(state.isInSubtree(parent.id, child.id), isTrue);
      expect(state.isInSubtree(child.id, parent.id), isFalse);
    });

    test('copyTask + pasteAsChild：独立副本且 id 全新', () {
      state.addProject(name: 'P');
      final pid = state.projects.single.id;
      final src = state.addTask(pid, title: 'src');
      final sub = state.addTask(pid, parentId: src.id, title: 'sub');
      final target = state.addTask(pid, title: 'target');
      expect(state.hasClipboard, isFalse);

      state.copyTask(src.id);
      expect(state.hasClipboard, isTrue);
      expect(state.clipboardTitle, 'src');

      // 粘贴为 target 的子任务 → 结构一致、id 全新
      state.pasteAsChild(target.id);
      expect(target.children.length, 1);
      final paste = target.children.single;
      expect(paste.title, 'src');
      expect(paste.id, isNot(src.id));
      expect(paste.children.single.title, 'sub');
      expect(paste.children.single.id, isNot(sub.id));

      // 剪贴板保留，可再次粘贴（第二次仍是独立副本）
      state.pasteAsChild(target.id);
      expect(target.children.length, 2);
      expect(target.children[1].id, isNot(paste.id));

      // 原任务不受影响
      expect(src.children.length, 1);
    });

    test('pasteAfter：插到目标后面成为同级', () {
      state.addProject(name: 'P');
      final pid = state.projects.single.id;
      final src = state.addTask(pid, title: 'src');
      state.addTask(pid, title: 'b');
      state.copyTask(src.id);
      // 粘贴到 b 后面 → [src, b, src副本]
      state.pasteAfter(state.projects.single.roots[1].id);
      expect(state.projects.single.roots.map((n) => n.title).toList(), [
        'src',
        'b',
        'src',
      ]);
      expect(state.projects.single.roots[2].id, isNot(src.id));
    });

    test('setThemeMode 切换主题偏好', () {
      expect(state.themeMode, ThemePreference.system); // 默认跟随系统
      state.setThemeMode(ThemePreference.dark);
      expect(state.themeMode, ThemePreference.dark);
      state.setThemeMode(ThemePreference.light);
      expect(state.themeMode, ThemePreference.light);
    });

    test('setViewMode 切换视图模式（默认列表）', () {
      expect(state.viewMode, TaskViewMode.list);
      state.setViewMode(TaskViewMode.tree);
      expect(state.viewMode, TaskViewMode.tree);
      state.setViewMode(TaskViewMode.list);
      expect(state.viewMode, TaskViewMode.list);
    });
  });
}
