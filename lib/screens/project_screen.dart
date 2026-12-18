import 'package:flutter/material.dart';

import '../accent_schemes.dart';
import '../app_state.dart';
import '../models.dart';
import '../motion.dart';
import '../undo_feedback.dart';
import 'project_form_dialog.dart';
import 'task_editor.dart';
import 'task_tile.dart';

/// 顶部统计区的中段与下边距（px）。
///
/// B 段（进度条 → 分隔线）= 中段 [_bandGap] + 统计文字行高 + 下边距 [_bandGap]；
/// A 段（顶栏 → 进度条）取同值作上边距，使两段相等
const double _bandGap = 4;

class _Row {
  const _Row(this.node, this.depth, this.isLast, this.notLast);
  final TaskNode node;
  final int depth;

  /// 树状视图：是否为其父任务的最后一个子任务（决定 └─ / ├─ 肘形）
  final bool isLast;

  /// 树状视图：各祖先层级下方是否还有后续兄弟（│ 延续线）；
  /// 长度 = max(0, depth - 1)，根级为空
  final List<bool> notLast;
}

/// 项目详情：树状任务列表
class ProjectScreen extends StatefulWidget {
  const ProjectScreen({super.key, required this.state});

  final AppState state;

  @override
  State<ProjectScreen> createState() => _ProjectScreenState();
}

class _ProjectScreenState extends State<ProjectScreen> {
  bool _searchMode = false;
  final TextEditingController _searchCtrl = TextEditingController();

  AppState get state => widget.state;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  bool _matches(TaskNode n) {
    if (state.filter.isEmpty) return true;
    return n.title.toLowerCase().contains(state.filter) ||
        n.notes.toLowerCase().contains(state.filter);
  }

  bool _subtreeMatches(TaskNode n) {
    if (_matches(n)) return true;
    return n.children.any(_subtreeMatches);
  }

  /// 把任务树拍平成带缩进深度的行列表
  List<_Row> _rows(Project project) {
    final rows = <_Row>[];
    final filtering = state.filter.isNotEmpty;
    void walk(TaskNode n, int depth, bool isLast, List<bool> notLast) {
      if (filtering && !_subtreeMatches(n)) return;
      rows.add(_Row(n, depth, isLast, notLast));
      // 搜索时强制展开；普通模式遵循展开状态
      if (!filtering && !state.expanded.contains(n.id)) return;
      // 子任务的延续线 = 当前延续线 +（当前节点非根时）"非最后子任务"标记
      final childNotLast = [...notLast];
      if (depth >= 1) childNotLast.add(!isLast);
      for (var i = 0; i < n.children.length; i++) {
        walk(
          n.children[i],
          depth + 1,
          i == n.children.length - 1,
          childNotLast,
        );
      }
    }

    for (final r in project.roots) {
      walk(r, 0, true, const <bool>[]);
    }
    return rows;
  }

  /// 行内“新建任务”入口：交给 [_AddTaskButton]（带边框 + 悬停动态阴影 + 内容居中）
  Widget _addTaskButton(BuildContext context, String projectId) {
    return _AddTaskButton(
      onTap: () => showTaskEditor(context, state: state, projectId: projectId),
    );
  }

  /// 顶栏粗野主义方形按钮：44×44、粗边框、小圆角、悬停填充粉彩
  Widget _barButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: IconButton(
        icon: Icon(icon, size: 20),
        tooltip: tooltip,
        onPressed: onPressed,
        style: IconButton.styleFrom(
          padding: EdgeInsets.zero,
          minimumSize: const Size(44, 44),
          hoverColor: scheme.primaryContainer.withValues(alpha: 0.5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(6),
            side: BorderSide(color: scheme.outline, width: 2),
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDeleteProject(Project p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => PopIn(
        child: AlertDialog(
          title: const Text('删除项目'),
          content: Text('确定删除项目「${p.name}」吗？其中所有任务将一并删除（删除后可在 5 秒内撤销）。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(ctx).colorScheme.error,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('删除'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      // 等确认对话框退场动画结束再删除：避免「对话框淡出 + 卡片消失 +
      // 页面切换 + SnackBar 进场」同帧叠加造成闪动（见 kDialogExitDuration）
      await Future<void>.delayed(kDialogExitDuration);
      state.deleteProject(p.id);
      state.closeProject();
      if (mounted) {
        showUndoSnackBar(context, state, '已删除项目「${p.name}」');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final project = state.currentProject;
    if (project == null) {
      // 项目已被删除等异常情况
      return Scaffold(
        appBar: AppBar(title: const Text('项目不存在')),
        body: Center(
          child: FilledButton(
            onPressed: state.closeProject,
            child: const Text('返回首页'),
          ),
        ),
      );
    }

    final rows = _rows(project);
    final theme = Theme.of(context);
    // 统计文字行高（bodySmall = fontSize × height）：参与 A 段计算，使 A = B 段
    final statsLineHeight =
        (theme.textTheme.bodySmall?.fontSize ?? 12) *
            (theme.textTheme.bodySmall?.height ?? 1.33);
    final statsStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurface,
    );

    return PopScope(
      // Android 系统返回键/返回手势：回到首页，而不是退出应用
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) state.closeProject();
      },
      child: Scaffold(
        // 顶栏空白处/标题点击 = 展开/折叠切换（与总进度栏响应一致）；
        // 栏内按钮自身点击不受影响（手势竞技场中内层胜出）
        appBar: AppBar(
          leading: _barButton(
            icon: Icons.arrow_back,
            tooltip: '返回首页',
            onPressed: state.closeProject,
          ),
          title: Text(project.name),
          actions: [
            _barButton(
              tooltip: state.viewMode == TaskViewMode.tree
                  ? '切换为列表视图'
                  : '切换为树状视图',
              icon: state.viewMode == TaskViewMode.tree
                  ? Icons.view_list
                  : Icons.account_tree,
              onPressed: () => state.setViewMode(
                state.viewMode == TaskViewMode.tree
                    ? TaskViewMode.list
                    : TaskViewMode.tree,
              ),
            ),
            _barButton(
              tooltip: '搜索',
              icon: Icons.search,
              onPressed: () {
                setState(() => _searchMode = !_searchMode);
                if (!_searchMode) {
                  _searchCtrl.clear();
                  state.setFilter('');
                }
              },
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: PopupMenuButton<String>(
                tooltip: '项目操作',
                icon: Icon(Icons.more_vert, size: 20),
                style: IconButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(44, 44),
                  hoverColor: theme.colorScheme.primaryContainer
                      .withValues(alpha: 0.5),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(6),
                    side: BorderSide(color: theme.colorScheme.outline, width: 2),
                  ),
                ),
                onSelected: (v) async {
                  if (v == 'edit') {
                    // 复用首页的编辑对话框逻辑：直接内联一个简单对话框
                    await _editProjectDialog(project);
                  }
                  if (v == 'delete') _confirmDeleteProject(project);
                },
                itemBuilder: (ctx) => const [
                  PopupMenuItem(value: 'edit', child: Text('编辑项目')),
                  PopupMenuItem(value: 'delete', child: Text('删除项目')),
                ],
              ),
            ),
          ],
        ),
        body: Column(
          children: [
            // 顶栏底部 2px 墨色边线（粗野主义分隔）
            Container(height: 2, color: theme.colorScheme.outline),
            if (_searchMode)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: TextField(
                  controller: _searchCtrl,
                  autofocus: true,
                  decoration: InputDecoration(
                    hintText: '搜索任务标题或备注…',
                    prefixIcon: const Icon(Icons.search),
                    isDense: true,
                    suffixIcon: state.filter.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.clear),
                            onPressed: () {
                              _searchCtrl.clear();
                              state.setFilter('');
                            },
                          ),
                  ),
                  onChanged: state.setFilter,
                ),
              ),
            // 项目概览
            // 点击顶部统计栏位（顶部空白区 + 进度条 + 统计文字）= 全部展开/折叠切换
            Tooltip(
              message: state.allParentsExpanded ? '全部折叠' : '全部展开',
              child: InkWell(
                onTap: () => state.expandAll(!state.allParentsExpanded),
                borderRadius: BorderRadius.circular(6),
                child: Padding(
                  // A 段（顶栏 → 进度条）= B 段（进度条 → 分隔线：中段 + 文字行高 + 下边距）
                  padding: EdgeInsets.fromLTRB(
                    16,
                    _bandGap * 2 + statsLineHeight,
                    16,
                    _bandGap,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            // 进度填充补间（kMotionProgress）：% 数字与统计文字即时更新
                            child: TweenAnimationBuilder<double>(
                              tween: Tween<double>(
                                begin: 0,
                                end: project.progress / 100,
                              ),
                              duration: motionDuration(
                                context,
                                kMotionProgress,
                              ),
                              curve: kMotionEnter,
                              builder: (context, value, child) => ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: LinearProgressIndicator(
                                  value: value,
                                  minHeight: 8,
                                  backgroundColor: theme.colorScheme
                                      .surfaceContainerHighest,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            '${project.progress.toStringAsFixed(0)}%',
                            style: theme.textTheme.titleSmall,
                          ),
                        ],
                      ),
                      const SizedBox(height: _bandGap),
                      Text(
                        '共 ${project.taskCount} 个任务 · ${project.doneCount} 个已完成',
                        style: statsStyle,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const Divider(height: 2),
            Expanded(
              child: rows.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 88,
                            height: 88,
                            decoration: BoxDecoration(
                              color: theme.colorScheme.primaryContainer,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: theme.colorScheme.outline,
                                width: 2.5,
                              ),
                            ),
                            child: Icon(
                              state.filter.isNotEmpty
                                  ? Icons.search_off
                                  : Icons.inbox_outlined,
                              size: 44,
                              color: theme.colorScheme.onPrimaryContainer,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            state.filter.isNotEmpty
                                ? '没有匹配的任务'
                                : '还没有任务',
                            style: theme.textTheme.titleMedium,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            state.filter.isNotEmpty
                                ? '换个关键词试试'
                                : '创建你的第一个任务，开始规划',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          if (state.filter.isEmpty) ...[
                            const SizedBox(height: 16),
                            FilledButton.icon(
                              onPressed: () => showTaskEditor(
                                context,
                                state: state,
                                projectId: project.id,
                              ),
                              icon: const Icon(Icons.add),
                              label: const Text('新建任务'),
                            ),
                          ],
                        ],
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                      itemCount: rows.length + 1, // +1 = 行内“新建任务”入口
                      itemBuilder: (context, i) {
                        if (i == rows.length) {
                          return _addTaskButton(context, project.id);
                        }
                        final row = rows[i];
                        return TaskTile(
                          key: ValueKey(row.node.id),
                          node: row.node,
                          depth: row.depth,
                          state: state,
                          expanded: state.expanded.contains(row.node.id),
                          isLast: row.isLast,
                          notLast: row.notLast,
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _editProjectDialog(Project p) async {
    final result = await showDialog<({String name, String description})>(
      context: context,
      builder: (ctx) => ProjectFormDialog(existing: p),
    );
    if (result == null) return;
    state.updateProject(p.id, name: result.name, description: result.description);
  }
}

/// 行内“新建任务”入口：粗野主义带边框按钮。
///
/// - 图标与文字整体水平居中
/// - 动态阴影：悬停时硬阴影偏移 0 → (3,3) 动画展开（120ms）
/// - 收窄：垂直内边距 5，比任务行更矮
class _AddTaskButton extends StatefulWidget {
  const _AddTaskButton({required this.onTap});

  final VoidCallback onTap;

  @override
  State<_AddTaskButton> createState() => _AddTaskButtonState();
}

class _AddTaskButtonState extends State<_AddTaskButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      // 与任务行外边距一致（左 0：列表 padding 已含 12 / 右 4）：盒子左右缘与行对齐
      padding: const EdgeInsets.fromLTRB(0, 2, 4, 10),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: AnimatedContainer(
          duration: motionDuration(context, kMotionMicro),
          curve: kMotionMicroCurve,
          decoration: BoxDecoration(
            color: scheme.surface,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: scheme.outline, width: 2),
            boxShadow: _hovered
                ? [
                    BoxShadow(
                      color: hardShadowColor(theme),
                      offset: const Offset(3, 3),
                    ),
                  ]
                : null,
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(6),
            hoverColor: scheme.primaryContainer.withValues(alpha: 0.5),
            onTap: widget.onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.add,
                    size: 20,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '新建任务',
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
