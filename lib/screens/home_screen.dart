import 'package:flutter/material.dart';

import '../app_state.dart';
import '../models.dart';

/// 项目列表（首页）
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.state});

  final AppState state;

  Future<void> _editProjectDialog(
    BuildContext context, {
    Project? existing,
  }) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final descCtrl = TextEditingController(text: existing?.description ?? '');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? '新建项目' : '编辑项目'),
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
    if (confirmed != true || name.isEmpty) return;
    if (existing == null) {
      state.addProject(name: name, description: description);
    } else {
      state.updateProject(existing.id, name: name, description: description);
    }
  }

  Future<void> _confirmDelete(BuildContext context, Project p) async {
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
    if (ok == true) state.deleteProject(p.id);
  }

  @override
  Widget build(BuildContext context) {
    final projects = state.projects;
    return Scaffold(
      appBar: AppBar(
        title: const Text('TaskTree'),
        actions: [
          PopupMenuButton<ThemePreference>(
            tooltip: '主题模式',
            icon: const Icon(Icons.palette_outlined),
            initialValue: state.themeMode,
            onSelected: state.setThemeMode,
            itemBuilder: (ctx) => [
              for (final p in ThemePreference.values)
                PopupMenuItem(value: p, child: Text(p.label)),
            ],
          ),
          IconButton(
            tooltip: '数据说明',
            icon: const Icon(Icons.info_outline),
            onPressed: () async {
              final loc = await state.storageLocation();
              if (!context.mounted) return;
              showDialog<void>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('数据存储位置'),
                  content: Text(loc ?? '未知\n\n所有数据保存在本地，不会上传到任何服务器。'),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('知道了'),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
      body: projects.isEmpty
          ? _EmptyState(onCreate: () => _editProjectDialog(context))
          : ListView.builder(
              padding: const EdgeInsets.all(12),
              // +1：列表末尾的行内“新建项目”入口（替代角落 FAB，融入内容流）
              itemCount: projects.length + 1,
              itemBuilder: (context, i) => i == projects.length
                  ? _addProjectCard(context)
                  : _projectCard(context, projects[i]),
            ),
    );
  }

  // ── 项目头像配色：按名称哈希取稳定的专属颜色（现代"彩色字母头像"）──
  static const List<Color> _projectColors = [
    Color(0xFF4F46E5), // indigo
    Color(0xFF0EA5E9), // sky
    Color(0xFF10B981), // emerald
    Color(0xFFF59E0B), // amber
    Color(0xFFEF4444), // red
    Color(0xFF8B5CF6), // violet
    Color(0xFFEC4899), // pink
    Color(0xFF14B8A6), // teal
  ];

  Color _projectColor(String name) {
    var hash = 0;
    for (final cu in name.codeUnits) {
      hash = hash * 31 + cu;
    }
    return _projectColors[hash.abs() % _projectColors.length];
  }

  /// 取名称首字符（用 runes 正确处理多字节/emoji）
  String _projectInitial(String name) {
    if (name.isEmpty) return '?';
    return String.fromCharCode(name.runes.first).toUpperCase();
  }

  Widget _projectCard(BuildContext context, Project p) {
    final theme = Theme.of(context);
    final progress = p.progress;
    final color = _projectColor(p.name);
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => state.openProject(p.id),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 彩色字母头像
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                alignment: Alignment.center,
                child: Text(
                  _projectInitial(p.name),
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            p.name,
                            style: theme.textTheme.titleMedium,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        PopupMenuButton<String>(
                          tooltip: '更多操作',
                          onSelected: (v) {
                            if (v == 'edit') {
                              _editProjectDialog(context, existing: p);
                            }
                            if (v == 'delete') _confirmDelete(context, p);
                          },
                          itemBuilder: (ctx) => const [
                            PopupMenuItem(value: 'edit', child: Text('编辑项目')),
                            PopupMenuItem(value: 'delete', child: Text('删除项目')),
                          ],
                        ),
                      ],
                    ),
                    if (p.description.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          p.description,
                          style: theme.textTheme.bodySmall,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: progress / 100,
                              minHeight: 8,
                              backgroundColor:
                                  theme.colorScheme.surfaceContainerHighest,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          '${progress.toStringAsFixed(0)}%',
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${p.taskCount} 个子任务 · ${p.doneCount} 个已完成',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 行内“新建项目”入口：融入列表流的“幽灵卡片”（替代角落 FAB）
  Widget _addProjectCard(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _editProjectDialog(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.add,
                size: 20,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Text(
                '新建项目',
                style: theme.textTheme.titleSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onCreate});

  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 88,
            height: 88,
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(24),
            ),
            child: Icon(
              Icons.account_tree_outlined,
              size: 44,
              color: theme.colorScheme.primary,
            ),
          ),
          const SizedBox(height: 20),
          Text('还没有项目', style: theme.textTheme.titleLarge),
          const SizedBox(height: 6),
          Text(
            '创建你的第一个项目，开始管理任务',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: onCreate,
            icon: const Icon(Icons.add),
            label: const Text('新建项目'),
          ),
        ],
      ),
    );
  }
}
