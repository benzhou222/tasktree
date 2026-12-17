import 'dart:async';

import 'package:flutter/foundation.dart';

import 'models.dart';
import 'storage.dart';

/// 全局状态：项目列表、任务树操作、展开状态、过滤、自动保存。
class AppState extends ChangeNotifier {
  AppState({StorageService? storage}) : _storage = storage ?? StorageService();

  final StorageService _storage;
  AppData _data = AppData.empty();
  bool _loading = true;
  String? _currentProjectId;
  String _filter = '';
  final Set<String> _expanded = <String>{};
  Timer? _saveTimer;

  bool get loading => _loading;
  List<Project> get projects => List.unmodifiable(_data.projects);

  /// 最近一次数据加载的错误信息（null = 正常）
  String? get loadError => _storage.loadError;
  String? get currentProjectId => _currentProjectId;
  String get filter => _filter;
  Set<String> get expanded => _expanded;

  Project? projectById(String id) {
    for (final p in _data.projects) {
      if (p.id == id) return p;
    }
    return null;
  }

  Project? get currentProject =>
      _currentProjectId == null ? null : projectById(_currentProjectId!);

  Future<void> init() async {
    _data = await _storage.load();
    _loading = false;
    notifyListeners();
  }

  @override
  void dispose() {
    flushPendingSave();
    _saveTimer?.cancel();
    _saveTimer = null;
    super.dispose();
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 400), () {
      _saveTimer = null;
      _storage.save(_data).catchError((Object e) {
        debugPrint('TaskTree: 保存失败: $e');
      });
    });
  }

  /// 立即执行尚未触发的防抖保存。
  ///
  /// 应用退出/切后台时调用，避免最后一次修改停留在 400ms 防抖窗口内丢失。
  void flushPendingSave() {
    final timer = _saveTimer;
    if (timer == null) return;
    timer.cancel();
    _saveTimer = null;
    _storage.save(_data).catchError((Object e) {
      debugPrint('TaskTree: 保存失败: $e');
    });
  }

  // ---------- 项目 ----------

  void addProject({required String name, String description = ''}) {
    _data.projects.add(Project(name: name, description: description));
    notifyListeners();
    _scheduleSave();
  }

  void updateProject(
    String id, {
    required String name,
    String description = '',
  }) {
    final p = projectById(id);
    if (p == null) return;
    p.name = name;
    p.description = description;
    notifyListeners();
    _scheduleSave();
  }

  void deleteProject(String id) {
    _data.projects.removeWhere((p) => p.id == id);
    if (_currentProjectId == id) _currentProjectId = null;
    notifyListeners();
    _scheduleSave();
  }

  void openProject(String id) {
    _currentProjectId = id;
    _filter = '';
    notifyListeners();
  }

  void closeProject() {
    _currentProjectId = null;
    _filter = '';
    notifyListeners();
  }

  // ---------- 任务 ----------

  ({Project project, TaskNode node})? _locate(String id) {
    for (final p in _data.projects) {
      final n = p.findTask(id);
      if (n != null) return (project: p, node: n);
    }
    return null;
  }

  /// 新增任务。parentId 为 null 时作为根任务。返回新建节点。
  TaskNode addTask(
    String projectId, {
    String? parentId,
    required String title,
    String notes = '',
    TaskStatus status = TaskStatus.todo,
    int? manualProgress,
    DateTime? dueDate,
  }) {
    final p = projectById(projectId);
    if (p == null) {
      throw StateError('项目不存在: $projectId');
    }
    final node = TaskNode(
      title: title,
      notes: notes,
      status: status,
      manualProgress: manualProgress,
      dueDate: dueDate,
    );
    if (parentId == null) {
      p.roots.add(node);
    } else {
      final parent = p.findTask(parentId);
      if (parent == null) {
        throw StateError('父任务不存在: $parentId');
      }
      parent.children.add(node);
      _expanded.add(parentId);
    }
    notifyListeners();
    _scheduleSave();
    return node;
  }

  /// 整体替换任务的可编辑字段
  void updateTask(
    String id, {
    required String title,
    required String notes,
    required TaskStatus status,
    int? manualProgress,
    DateTime? dueDate,
  }) {
    final loc = _locate(id);
    if (loc == null) return;
    final n = loc.node;
    n.title = title;
    n.notes = notes;
    n.status = status;
    n.manualProgress = manualProgress;
    n.dueDate = dueDate;
    n.updatedAt = DateTime.now();
    notifyListeners();
    _scheduleSave();
  }

  void deleteTask(String id) {
    final loc = _locate(id);
    if (loc == null) return;
    // 删除前收集整棵子树的 id，删除后一并清理展开状态（避免残留）
    final subtreeIds = <String>{};
    _collectSubtreeIds(loc.node, subtreeIds);
    final project = loc.project;
    final idx = project.roots.indexWhere((n) => n.id == id);
    if (idx >= 0) {
      project.roots.removeAt(idx);
    } else {
      _removeFromChildren(project, id);
    }
    _expanded.removeAll(subtreeIds);
    notifyListeners();
    _scheduleSave();
  }

  void _collectSubtreeIds(TaskNode node, Set<String> ids) {
    ids.add(node.id);
    for (final c in node.children) {
      _collectSubtreeIds(c, ids);
    }
  }

  bool _removeFromChildren(Project p, String id) {
    for (final root in p.roots) {
      if (_removeFromChildrenOf(root, id)) return true;
    }
    return false;
  }

  bool _removeFromChildrenOf(TaskNode parent, String id) {
    final idx = parent.children.indexWhere((n) => n.id == id);
    if (idx >= 0) {
      parent.children.removeAt(idx);
      return true;
    }
    for (final c in parent.children) {
      if (_removeFromChildrenOf(c, id)) return true;
    }
    return false;
  }

  /// 循环切换状态：待办 → 进行中 → 已完成 → 待办
  ///
  /// 任意切换都会清除手动进度，回归状态驱动（行为对称）。
  void cycleStatus(String id) {
    final loc = _locate(id);
    if (loc == null) return;
    final n = loc.node;
    switch (n.status) {
      case TaskStatus.todo:
        n.status = TaskStatus.doing;
      case TaskStatus.doing:
        n.status = TaskStatus.done;
      case TaskStatus.done:
        n.status = TaskStatus.todo;
    }
    n.manualProgress = null;
    n.updatedAt = DateTime.now();
    notifyListeners();
    _scheduleSave();
  }

  /// 把整棵子树设为指定状态
  void setSubtreeStatus(String id, TaskStatus status) {
    final loc = _locate(id);
    if (loc == null) return;
    loc.node.applySubtreeStatus(status);
    notifyListeners();
    _scheduleSave();
  }

  /// 在同级中上移/下移（delta = -1 / +1）
  void moveTask(String id, int delta) {
    final list = _siblingListOf(id);
    if (list == null) return;
    final idx = list.indexWhere((n) => n.id == id);
    if (idx < 0) return;
    final target = idx + delta;
    if (target < 0 || target >= list.length) return;
    final node = list.removeAt(idx);
    list.insert(target, node);
    notifyListeners();
    _scheduleSave();
  }

  /// 拖动移动任务（统一入口：改变层级与位置调整都通过拖拽完成）。
  ///
  /// 两种放置模式（由 UI 的落点区域决定）：
  /// - [intoChild] = true：把 [taskId] 变成 [targetId] 的子任务（追加到末尾，自动展开目标）
  /// - [intoChild] = false：把 [taskId] 变成 [targetId] 的同级任务，插到其前（[before]=true）
  ///   或后（[before]=false）；父级跟随目标（跨级拖放 = 成为目标的同级）
  ///
  /// 拖到自己子树内会被忽略（防止环）。
  void reorderTask(
    String taskId,
    String targetId, {
    required bool intoChild,
    bool before = false,
  }) {
    if (taskId == targetId) return;
    final loc = _locate(taskId);
    if (loc == null) return;
    final project = loc.project;
    final target = project.findTask(targetId);
    if (target == null) return;
    // 禁止拖入自己的子树
    if (loc.node.findTask(targetId) != null) return;

    final oldList = _siblingListOf(taskId);
    if (oldList == null) return;
    // 摘除原位置
    final node = oldList.firstWhere((n) => n.id == taskId);
    oldList.remove(node);

    if (intoChild) {
      // 成为目标的子任务（追加到末尾）
      target.children.add(node);
      _expanded.add(targetId); // 自动展开新父任务，便于看到结果
    } else {
      // 成为目标的同级：取其所在的兄弟列表（父级跟随目标）
      final dest = _siblingListOf(targetId) ?? project.roots;
      var pos = dest.indexWhere((n) => n.id == targetId);
      if (pos < 0) pos = dest.length;
      if (!before) pos += 1;
      pos = pos.clamp(0, dest.length);
      dest.insert(pos, node);
    }
    node.updatedAt = DateTime.now();
    notifyListeners();
    _scheduleSave();
  }

  /// [nodeId] 是否位于 [ancestorId] 的子树内（含 [ancestorId] 本身）。
  ///
  /// 拖动用它拒绝"放入自己的子树"（防止环）：此时 UI 不显示任何指示。
  bool isInSubtree(String ancestorId, String nodeId) {
    final loc = _locate(ancestorId);
    return loc != null && loc.node.findTask(nodeId) != null;
  }

  // ---------- 复制粘贴 ----------

  /// 应用内剪贴板：任务（含子树）的游离深拷贝。
  ///
  /// 仅会话内有效（不写入磁盘，重启后清空）；可跨项目使用。
  TaskNode? _clipboard;

  /// 剪贴板中是否有可粘贴的内容
  bool get hasClipboard => _clipboard != null;

  /// 剪贴板中任务的标题（用于界面提示）
  String? get clipboardTitle => _clipboard?.title;

  /// 复制任务：把该任务及其整棵子树深拷贝进剪贴板
  void copyTask(String id) {
    final loc = _locate(id);
    if (loc == null) return;
    _clipboard = loc.node.deepClone();
    notifyListeners();
  }

  /// 粘贴：把剪贴板内容变为 [parentId] 的子任务（追加到末尾，自动展开目标）。
  ///
  /// 每次粘贴都生成 id 全新的独立副本，剪贴板保留、可多次粘贴。
  /// 剪贴板是游离副本，粘贴到任何位置（包括原任务内部）都不会成环。
  void pasteAsChild(String parentId) {
    final clone = _clipboard;
    if (clone == null) return;
    final loc = _locate(parentId);
    if (loc == null) return;
    loc.node.children.add(clone.deepClone());
    _expanded.add(parentId); // 自动展开目标任务，便于看到粘贴结果
    notifyListeners();
    _scheduleSave();
  }

  /// 粘贴：把剪贴板内容插到 [targetId] 后面成为同级（父级跟随目标）。
  void pasteAfter(String targetId) {
    final clone = _clipboard;
    if (clone == null) return;
    final dest = _siblingListOf(targetId);
    if (dest == null) return;
    final pos = dest.indexWhere((n) => n.id == targetId);
    dest.insert(pos < 0 ? dest.length : pos + 1, clone.deepClone());
    notifyListeners();
    _scheduleSave();
  }

  List<TaskNode>? _siblingListOf(String id) {
    for (final p in _data.projects) {
      if (p.roots.any((n) => n.id == id)) return p.roots;
      for (final root in p.roots) {
        final r = _findSiblingList(root, id);
        if (r != null) return r;
      }
    }
    return null;
  }

  List<TaskNode>? _findSiblingList(TaskNode parent, String id) {
    if (parent.children.any((c) => c.id == id)) return parent.children;
    for (final c in parent.children) {
      final r = _findSiblingList(c, id);
      if (r != null) return r;
    }
    return null;
  }

  /// 数据存储位置说明（用于界面提示）
  Future<String?> storageLocation() => _storage.describeLocation();

  // ---------- 设置 ----------

  /// 主题模式偏好（浅色/深色/跟随系统）
  ThemePreference get themeMode => _data.themeMode;

  void setThemeMode(ThemePreference mode) {
    if (_data.themeMode == mode) return;
    _data.themeMode = mode;
    notifyListeners();
    _scheduleSave();
  }

  /// 任务视图模式（列表平铺 / 树状连接线）
  TaskViewMode get viewMode => _data.viewMode;

  void setViewMode(TaskViewMode mode) {
    if (_data.viewMode == mode) return;
    _data.viewMode = mode;
    notifyListeners();
    _scheduleSave();
  }

  // ---------- 视图状态 ----------

  void toggleExpanded(String id) {
    if (!_expanded.remove(id)) _expanded.add(id);
    notifyListeners();
  }

  void expandAll(bool expand) {
    if (expand) {
      for (final p in _data.projects) {
        if (p.id != _currentProjectId) continue;
        _collectIds(p.roots);
      }
    } else {
      _expanded.clear();
    }
    notifyListeners();
  }

  void _collectIds(List<TaskNode> nodes) {
    for (final n in nodes) {
      if (n.hasChildren) _expanded.add(n.id);
      _collectIds(n.children);
    }
  }

  void setFilter(String query) {
    _filter = query.trim().toLowerCase();
    notifyListeners();
  }
}
