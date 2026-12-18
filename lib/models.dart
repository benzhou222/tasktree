import 'package:uuid/uuid.dart';

import 'accent_schemes.dart';

const Uuid _uuid = Uuid();

/// 任务状态
enum TaskStatus { todo, doing, done }

extension TaskStatusX on TaskStatus {
  String get label {
    switch (this) {
      case TaskStatus.todo:
        return '待处理';
      case TaskStatus.doing:
        return '进行中';
      case TaskStatus.done:
        return '已完成';
    }
  }

  /// 状态对应的规范进度值（待处理=0 / 进行中=50 / 已完成=100）
  double get progress => switch (this) {
        TaskStatus.todo => 0,
        TaskStatus.doing => 50,
        TaskStatus.done => 100,
      };
}

/// 由进度派生任务状态：0 = 待处理，100 = 已完成，1–99 = 进行中。
///
/// 100 的判定与 [TaskNode.isEffectivelyDone] 保持一致的容差，
/// 避免浮点汇总误差（如 99.999…）导致"进度已满却仍显示进行中"。
TaskStatus statusFromProgress(double progress) {
  if (progress >= 99.95) return TaskStatus.done;
  if (progress <= 0) return TaskStatus.todo;
  return TaskStatus.doing;
}

/// 截止日期是否已逾期（按日期粒度比较：今天截止不算逾期）。
///
/// 日期选择器返回当天 00:00，若直接用 isBefore(now) 会把"今天截止"
/// 误判为逾期一整日。
bool isOverdue(DateTime? dueDate, {DateTime? now}) {
  if (dueDate == null) return false;
  final n = now ?? DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  return dueDate.isBefore(today);
}

/// 树节点：一个任务，可以无限嵌套子任务。
///
/// 进度是唯一输入：状态（[status]）完全由进度派生——
/// 0 = 待处理，1–99 = 进行中，100 = 已完成。
class TaskNode {
  TaskNode({
    String? id,
    required this.title,
    this.notes = '',
    double progress = 0,
    this.dueDate,
    List<TaskNode>? children,
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : id = id ?? _uuid.v4(),
        _progress = progress.clamp(0.0, 100.0).toDouble(),
        children = children ?? [],
        createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  final String id;
  String title;
  String notes;
  double _progress;
  DateTime? dueDate;
  List<TaskNode> children;
  final DateTime createdAt;
  DateTime updatedAt;

  bool get hasChildren => children.isNotEmpty;

  /// 进度（0-100）：
  /// - 有子任务：只读，自动汇总 = 子任务进度的平均值
  /// - 叶子任务：存储值，可由用户直接设置（0-100）
  double get progress {
    if (children.isNotEmpty) {
      final sum = children.fold<double>(0, (acc, c) => acc + c.progress);
      return sum / children.length;
    }
    return _progress;
  }

  /// 设置进度（仅叶子任务有意义；父任务的汇总值不受此影响）。
  set progress(double value) {
    _progress = value.clamp(0.0, 100.0).toDouble();
  }

  /// 状态：完全由进度派生（0 = 待处理，1–99 = 进行中，100 = 已完成）
  TaskStatus get status => statusFromProgress(progress);

  /// 是否视为完成（进度到达 100%）
  bool get isEffectivelyDone => progress >= 99.95;

  /// 子树内任务总数（含自身）
  int countSubtree() {
    var c = 1;
    for (final child in children) {
      c += child.countSubtree();
    }
    return c;
  }

  /// 子树内已完成任务数（含自身）
  int countSubtreeDone() {
    var c = isEffectivelyDone ? 1 : 0;
    for (final child in children) {
      c += child.countSubtreeDone();
    }
    return c;
  }

  /// 在子树中按 id 查找节点
  TaskNode? findTask(String id) {
    if (id == this.id) return this;
    for (final child in children) {
      final r = child.findTask(id);
      if (r != null) return r;
    }
    return null;
  }

  /// 递归把整棵子树的进度设置为指定值（父任务按子任务汇总，设置值会被忽略）
  void applySubtreeProgress(double progress) {
    this.progress = progress;
    for (final child in children) {
      child.applySubtreeProgress(progress);
    }
    updatedAt = DateTime.now();
  }

  /// 深拷贝：返回 id 全新副本（递归克隆整棵子树）。
  ///
  /// 用于复制粘贴：每次粘贴都生成独立副本，与原任务、
  /// 剪贴板内容之间不共享任何引用。
  TaskNode deepClone() {
    final copy = TaskNode(
      title: title,
      notes: notes,
      progress: _progress,
      dueDate: dueDate,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
    copy.children = children.map((c) => c.deepClone()).toList();
    return copy;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'notes': notes,
        'progress': progress,
        'dueDate': dueDate?.toIso8601String(),
        'children': children.map((c) => c.toJson()).toList(),
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory TaskNode.fromJson(Map<String, dynamic> json) {
    // 宽容解析：手工编辑的 JSON 里数字可能带小数点；
    // 日期字段非字符串时按解析失败处理（字段置 null），不让整个文件报废
    double progress;
    if (json.containsKey('progress')) {
      progress = (json['progress'] as num?)?.toDouble() ?? 0;
    } else {
      // 旧格式迁移（status + manualProgress）：精确复刻旧版 progress 语义——
      // 手动进度优先（已完成状态除外），否则按状态推导
      final status = TaskStatus.values.firstWhere(
        (e) => e.name == json['status'],
        orElse: () => TaskStatus.todo,
      );
      final manual = (json['manualProgress'] as num?)?.toDouble();
      progress = (manual != null && status != TaskStatus.done)
          ? manual.clamp(0.0, 100.0).toDouble()
          : status.progress;
    }
    return TaskNode(
      id: json['id'] as String?,
      title: (json['title'] as String?) ?? '',
      notes: (json['notes'] as String?) ?? '',
      progress: progress,
      dueDate: json['dueDate'] == null
          ? null
          : DateTime.tryParse(json['dueDate'].toString()),
      children: (json['children'] as List?)
              ?.map((c) => TaskNode.fromJson(c as Map<String, dynamic>))
              .toList() ??
          [],
      createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? ''),
      updatedAt: DateTime.tryParse(json['updatedAt']?.toString() ?? ''),
    );
  }
}

/// 项目：一棵任务树的森林（多个根任务）。
class Project {
  Project({
    String? id,
    required this.name,
    this.description = '',
    List<TaskNode>? roots,
    DateTime? createdAt,
  })  : id = id ?? _uuid.v4(),
        roots = roots ?? [],
        createdAt = createdAt ?? DateTime.now();

  final String id;
  String name;
  String description;
  final DateTime createdAt;
  List<TaskNode> roots;

  /// 项目整体进度 = 所有根任务进度的平均值
  double get progress {
    if (roots.isEmpty) return 0;
    final sum = roots.fold<double>(0, (acc, r) => acc + r.progress);
    return sum / roots.length;
  }

  int get taskCount {
    var c = 0;
    for (final r in roots) {
      c += r.countSubtree();
    }
    return c;
  }

  int get doneCount {
    var c = 0;
    for (final r in roots) {
      c += r.countSubtreeDone();
    }
    return c;
  }

  TaskNode? findTask(String id) {
    for (final r in roots) {
      final found = r.findTask(id);
      if (found != null) return found;
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'description': description,
        'roots': roots.map((r) => r.toJson()).toList(),
        'createdAt': createdAt.toIso8601String(),
      };

  factory Project.fromJson(Map<String, dynamic> json) {
    return Project(
      id: json['id'] as String?,
      name: (json['name'] as String?) ?? '未命名项目',
      description: (json['description'] as String?) ?? '',
      roots: (json['roots'] as List?)
              ?.map((r) => TaskNode.fromJson(r as Map<String, dynamic>))
              .toList() ??
          [],
      createdAt: DateTime.tryParse((json['createdAt'] as String?) ?? ''),
    );
  }
}

/// 主题模式偏好（持久化到数据文件）
enum ThemePreference { system, light, dark }

extension ThemePreferenceX on ThemePreference {
  String get label {
    switch (this) {
      case ThemePreference.system:
        return '跟随系统';
      case ThemePreference.light:
        return '浅色';
      case ThemePreference.dark:
        return '深色';
    }
  }
}

/// 任务视图模式（列表平铺 / 树状连接线）
enum TaskViewMode { list, tree }

/// 顶层数据结构
class AppData {
  AppData({
    this.version = 1,
    List<Project>? projects,
    this.themeMode = ThemePreference.system,
    this.viewMode = TaskViewMode.list,
    this.accentPalette = AccentPalette.pastel,
    this.baseTone = BaseTone.warm,
  }) : projects = projects ?? [];

  int version;
  List<Project> projects;

  /// 主题模式偏好（浅色/深色/跟随系统）
  ThemePreference themeMode;

  /// 任务视图模式（列表平铺 / 树状连接线）
  TaskViewMode viewMode;

  /// 强调色配色方案（用户可选）
  AccentPalette accentPalette;

  /// 背景基调（暖调/冷调/纯调，用户可选）
  BaseTone baseTone;

  factory AppData.empty() => AppData();

  Map<String, dynamic> toJson() => {
        'version': version,
        'projects': projects.map((p) => p.toJson()).toList(),
        'themeMode': themeMode.name,
        'viewMode': viewMode.name,
        'accentPalette': accentPalette.name,
        'baseTone': baseTone.name,
      };

  factory AppData.fromJson(Map<String, dynamic> json) {
    return AppData(
      version: (json['version'] as num?)?.toInt() ?? 1,
      projects: ((json['projects'] as List?) ?? const [])
          .map((e) => Project.fromJson(e as Map<String, dynamic>))
          .toList(),
      themeMode: ThemePreference.values.firstWhere(
        (e) => e.name == json['themeMode'],
        orElse: () => ThemePreference.system,
      ),
      viewMode: TaskViewMode.values.firstWhere(
        (e) => e.name == json['viewMode'],
        orElse: () => TaskViewMode.list,
      ),
      accentPalette: AccentPalette.values.firstWhere(
        (e) => e.name == json['accentPalette'],
        orElse: () => AccentPalette.pastel,
      ),
      baseTone: BaseTone.values.firstWhere(
        (e) => e.name == json['baseTone'],
        orElse: () => BaseTone.warm,
      ),
    );
  }
}
