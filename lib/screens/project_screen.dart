import 'package:flutter/material.dart';

import '../app_state.dart';
import '../models.dart';
import 'task_editor.dart';
import 'task_tile.dart';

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

  /// 行内“新任务”入口：前置与任务行逐列对齐——24px 箭头占位 + 40px 状态槽
  /// （「+」居中，与状态 IconButton 同构），使「+」落在状态标示列、文字落在标题列
  Widget _addTaskButton(
    BuildContext context,
    ThemeData theme,
    String projectId,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 16, 12),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () =>
            showTaskEditor(context, state: state, projectId: projectId),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 展开箭头占位（与任务行同宽 24）
              const SizedBox(width: 24),
              // 状态标示槽：与状态 IconButton 同宽 40、「+」居中 → 落在状态图标列
              SizedBox(
                width: 40,
                child: Center(
                  child: Icon(
                    Icons.add,
                    size: 20,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Text(
                '新任务',
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDeleteProject(Project p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除项目'),
        content: Text('确定删除项目「${p.name}」吗？其中所有任务将一并删除，不可恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade600),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok == true) {
      state.deleteProject(p.id);
      state.closeProject();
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

    return PopScope(
      // Android 系统返回键/返回手势：回到首页，而不是退出应用
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) state.closeProject();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            tooltip: '返回首页',
            onPressed: state.closeProject,
          ),
          title: Text(project.name),
          actions: [
            IconButton(
              tooltip: state.viewMode == TaskViewMode.tree
                  ? '切换为列表视图'
                  : '切换为树状视图',
              icon: Icon(
                state.viewMode == TaskViewMode.tree
                    ? Icons.view_list
                    : Icons.account_tree,
              ),
              onPressed: () => state.setViewMode(
                state.viewMode == TaskViewMode.tree
                    ? TaskViewMode.list
                    : TaskViewMode.tree,
              ),
            ),
            IconButton(
              tooltip: '搜索',
              icon: const Icon(Icons.search),
              onPressed: () {
                setState(() => _searchMode = !_searchMode);
                if (!_searchMode) {
                  _searchCtrl.clear();
                  state.setFilter('');
                }
              },
            ),
            IconButton(
              tooltip: '全部展开',
              icon: const Icon(Icons.unfold_more),
              onPressed: () => state.expandAll(true),
            ),
            IconButton(
              tooltip: '全部折叠',
              icon: const Icon(Icons.unfold_less),
              onPressed: () => state.expandAll(false),
            ),
            PopupMenuButton<String>(
              tooltip: '项目操作',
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
          ],
        ),
        body: Column(
          children: [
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
                    border: const OutlineInputBorder(),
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
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: project.progress / 100,
                            minHeight: 8,
                            backgroundColor:
                                theme.colorScheme.surfaceContainerHighest,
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
                  const SizedBox(height: 4),
                  Text(
                    '共 ${project.taskCount} 个任务 · ${project.doneCount} 个已完成',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: rows.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            state.filter.isNotEmpty
                                ? Icons.search_off
                                : Icons.inbox_outlined,
                            size: 56,
                            color: theme.colorScheme.outline,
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
                              label: const Text('新任务'),
                            ),
                          ],
                        ],
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      itemCount: rows.length + 1, // +1 = 行内“新任务”入口
                      itemBuilder: (context, i) {
                        if (i == rows.length) {
                          return _addTaskButton(context, theme, project.id);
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
    final nameCtrl = TextEditingController(text: p.name);
    final descCtrl = TextEditingController(text: p.description);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('编辑项目'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              autofocus: true,
              decoration: const InputDecoration(labelText: '项目名称'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: descCtrl,
              decoration: const InputDecoration(labelText: '描述（可选）'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    final name = nameCtrl.text.trim();
    final description = descCtrl.text.trim();
    nameCtrl.dispose();
    descCtrl.dispose();
    if (confirmed == true && name.isNotEmpty) {
      state.updateProject(p.id, name: name, description: description);
    }
  }
}
