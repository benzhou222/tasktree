import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../accent_schemes.dart';
import '../app_state.dart';
import '../models.dart';
import '../motion.dart';
import '../undo_feedback.dart';
import 'project_form_dialog.dart';

/// 项目列表（首页）
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.state});

  final AppState state;

  Future<void> _editProjectDialog(
    BuildContext context, {
    Project? existing,
  }) async {
    final result = await showDialog<({String name, String description})>(
      context: context,
      builder: (ctx) => ProjectFormDialog(existing: existing),
    );
    if (result == null) return;
    if (existing == null) {
      state.addProject(name: result.name, description: result.description);
    } else {
      state.updateProject(
        existing.id,
        name: result.name,
        description: result.description,
      );
    }
  }

  Future<void> _confirmDelete(BuildContext context, Project p) async {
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
      // 列表位移 + SnackBar 进场」同帧叠加造成闪动（见 kDialogExitDuration）
      await Future<void>.delayed(kDialogExitDuration);
      state.deleteProject(p.id);
      if (context.mounted) {
        showUndoSnackBar(context, state, '已删除项目「${p.name}」');
      }
    }
  }

  /// 数据存储位置说明对话框
  Future<void> _showStorageLocation(BuildContext context) async {
    final loc = await state.storageLocation();
    if (!context.mounted) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => PopIn(
        child: AlertDialog(
          title: const Text('数据存储位置'),
          content: Text(loc ?? '未知\n\n所有数据保存在本地，不会上传到任何服务器。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('知道了'),
            ),
          ],
        ),
      ),
    );
  }

  /// 导出数据：写入用户选定的 JSON 文件（备份/迁移）
  Future<void> _exportData(BuildContext context) async {
    final stamp = DateTime.now()
        .toIso8601String()
        .replaceAll(':', '-')
        .split('.')
        .first;
    final location = await getSaveLocation(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'JSON', extensions: ['json']),
      ],
      suggestedName: 'tasktree-backup-$stamp.json',
      confirmButtonText: '导出',
    );
    if (location == null) return;
    try {
      await state.writeExportFile(location.path, state.exportJson());
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('已导出：${location.path}'),
          duration: const Duration(seconds: 4),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('导出失败：$e'),
          duration: const Duration(seconds: 6),
        ),
      );
    }
  }

  /// 导入数据：选文件 → 确认覆盖 → 解析应用（失败不改动当前数据）
  Future<void> _importData(BuildContext context) async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'JSON', extensions: ['json']),
      ],
      confirmButtonText: '导入',
    );
    if (file == null || !context.mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => PopIn(
        child: AlertDialog(
          title: const Text('导入数据'),
          content: const Text(
            '导入将覆盖当前全部数据（项目与任务），且不可撤销。确定继续吗？',
          ),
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
              child: const Text('导入并覆盖'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      final raw = await state.readImportFile(file.path);
      if (!context.mounted) return;
      if (state.importJson(raw)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('导入完成'),
            duration: Duration(seconds: 4),
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('导入失败：文件格式不正确'),
            duration: Duration(seconds: 6),
          ),
        );
      }
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('导入失败：$e'),
          duration: const Duration(seconds: 6),
        ),
      );
    }
  }

  /// 顶栏粗野主义方形按钮样式：44×44、粗边框、小圆角、悬停填充粉彩
  ButtonStyle _barButtonStyle(ThemeData theme) {
    return IconButton.styleFrom(
      padding: EdgeInsets.zero,
      minimumSize: const Size(44, 44),
      hoverColor: theme.colorScheme.primaryContainer.withValues(alpha: 0.5),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(6),
        side: BorderSide(color: theme.colorScheme.outline, width: 2),
      ),
    );
  }

  /// 配色方案菜单项：三个强调色块预览 + 方案名
  PopupMenuItem<AccentPalette> _paletteMenuItem(
    BuildContext context,
    AccentPalette entry,
  ) {
    final (a1, a2, a3) = schemeAccents[entry]!;
    final ink = Theme.of(context).colorScheme.outline;
    return PopupMenuItem<AccentPalette>(
      value: entry,
      child: Row(
        children: [
          for (final accent in [a1, a2, a3]) ...[
            Container(
              width: 12,
              height: 12,
              margin: const EdgeInsets.only(right: 4),
              decoration: BoxDecoration(
                color: accent,
                borderRadius: BorderRadius.circular(3),
                border: Border.all(color: ink, width: 1),
              ),
            ),
          ],
          Text(entry.label),
        ],
      ),
    );
  }

  /// 背景基调菜单项的底色色块预览（随当前明暗模式取对应底色）
  Color _toneSwatch(BaseTone tone, Brightness brightness) {
    final t = baseTones[tone]!;
    return brightness == Brightness.light ? t.$1 : t.$4;
  }

  @override
  Widget build(BuildContext context) {
    final projects = state.projects;
    return Scaffold(
      appBar: AppBar(
        title: const Text('TaskTree'),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: PopupMenuButton<AccentPalette>(
              tooltip: '配色方案',
              icon: const Icon(Icons.color_lens_outlined, size: 20),
              style: _barButtonStyle(Theme.of(context)),
              initialValue: state.accentPalette,
              onSelected: state.setAccentPalette,
              itemBuilder: (ctx) => [
                for (final entry in AccentPalette.values)
                  _paletteMenuItem(ctx, entry),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: PopupMenuButton<BaseTone>(
              tooltip: '背景基调',
              icon: const Icon(Icons.wallpaper_outlined, size: 20),
              style: _barButtonStyle(Theme.of(context)),
              initialValue: state.baseTone,
              onSelected: state.setBaseTone,
              itemBuilder: (ctx) => [
                for (final entry in BaseTone.values)
                  PopupMenuItem(
                    value: entry,
                    // 菜单项带底色块预览（随当前明暗模式取对应底色）+ 方案名
                    child: Row(
                      children: [
                        Container(
                          width: 12,
                          height: 12,
                          margin: const EdgeInsets.only(right: 4),
                          decoration: BoxDecoration(
                            color: _toneSwatch(
                              entry,
                              Theme.of(ctx).brightness,
                            ),
                            borderRadius: BorderRadius.circular(3),
                            border: Border.all(
                              color: Theme.of(ctx).colorScheme.outline,
                              width: 1,
                            ),
                          ),
                        ),
                        Text(entry.label),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: PopupMenuButton<ThemePreference>(
              tooltip: '主题模式',
              // 图标随当前模式动态变化，避免与配色方案按钮混淆
              icon: Icon(
                switch (state.themeMode) {
                  ThemePreference.system => Icons.brightness_auto_outlined,
                  ThemePreference.light => Icons.light_mode_outlined,
                  ThemePreference.dark => Icons.dark_mode_outlined,
                },
                size: 20,
              ),
              style: _barButtonStyle(Theme.of(context)),
              initialValue: state.themeMode,
              onSelected: state.setThemeMode,
              itemBuilder: (ctx) => [
                for (final p in ThemePreference.values)
                  PopupMenuItem(value: p, child: Text(p.label)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: PopupMenuButton<String>(
              tooltip: '数据管理',
              icon: const Icon(Icons.info_outline, size: 20),
              style: _barButtonStyle(Theme.of(context)),
              onSelected: (v) {
                if (v == 'location') _showStorageLocation(context);
                if (v == 'export') _exportData(context);
                if (v == 'import') _importData(context);
              },
              itemBuilder: (ctx) => const [
                PopupMenuItem(
                  value: 'location',
                  child: Text('数据存储位置'),
                ),
                PopupMenuItem(value: 'export', child: Text('导出数据')),
                PopupMenuItem(value: 'import', child: Text('导入数据')),
              ],
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          // 顶栏底部 2px 墨色边线（粗野主义分隔）
          Container(height: 2, color: Theme.of(context).colorScheme.outline),
          Expanded(
            child: projects.isEmpty
                ? _EmptyState(onCreate: () => _editProjectDialog(context))
                : ListView.builder(
                    padding: const EdgeInsets.all(12),
                    // +1：列表末尾的行内“新建项目”入口（替代角落 FAB，融入内容流）
                    itemCount: projects.length + 1,
                    itemBuilder: (context, i) => i == projects.length
                        ? _AddProjectCard(
                            onCreate: () => _editProjectDialog(context),
                          )
                        : _ProjectCard(
                            project: projects[i],
                            onTap: () => state.openProject(projects[i].id),
                            onEdit: () =>
                                _editProjectDialog(context, existing: projects[i]),
                            onDelete: () =>
                                _confirmDelete(context, projects[i]),
                          ),
                  ),
          ),
        ],
      ),
    );
  }
}

// ── 项目头像配色：粗野主义粉彩撞色，按名称哈希取稳定的专属色对（填充 + 深强调）──
const List<(Color, Color)> _projectPalette = [
  (Color(0xFFA8E6CF), Color(0xFF2F9E6E)), // 薄荷
  (Color(0xFFC9B8F0), Color(0xFF7C6BD9)), // 薰衣草
  (Color(0xFFFFCBA4), Color(0xFFE8834A)), // 蜜桃
  (Color(0xFFFCE38A), Color(0xFFD99A1E)), // 奶油黄
  (Color(0xFFFFB4B4), Color(0xFFE05252)), // 珊瑚
  (Color(0xFFA9D6F5), Color(0xFF3E7CB1)), // 天蓝
  (Color(0xFFF5B8D0), Color(0xFFC2578A)), // 玫瑰
  (Color(0xFF93E0D8), Color(0xFF2F8F85)), // 青绿
];

/// 按名称哈希取专属粉彩色对；深色模式下填充降明度、字母色提明度
(Color, Color) _projectPaletteFor(String name, Brightness brightness) {
  var hash = 0;
  for (final cu in name.codeUnits) {
    hash = hash * 31 + cu;
  }
  final (fill, deep) = _projectPalette[hash.abs() % _projectPalette.length];
  if (brightness == Brightness.light) return (fill, deep);
  return (
    HSLColor.fromColor(fill).withLightness(0.30).toColor(),
    HSLColor.fromColor(deep).withLightness(0.75).toColor(),
  );
}

/// 取名称首字符（用 runes 正确处理多字节/emoji）
String _projectInitial(String name) {
  if (name.isEmpty) return '?';
  return String.fromCharCode(name.runes.first).toUpperCase();
}

/// 硬阴影颜色：见 [hardShadowColor]
Color _hardShadow(ThemeData theme) => hardShadowColor(theme);

/// 首页项目卡片：粗野主义块；悬停时硬阴影偏移 4 → 7 动画展开（"抬起"反馈）
class _ProjectCard extends StatefulWidget {
  const _ProjectCard({
    required this.project,
    required this.onTap,
    required this.onEdit,
    required this.onDelete,
  });

  final Project project;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  State<_ProjectCard> createState() => _ProjectCardState();
}

class _ProjectCardState extends State<_ProjectCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final p = widget.project;
    final progress = p.progress;
    final (fill, deep) = _projectPaletteFor(p.name, theme.brightness);
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: motionDuration(context, kMotionMicro),
        curve: kMotionMicroCurve,
        margin: const EdgeInsets.symmetric(vertical: 6),
        // 粗野主义卡片：表面色 + 墨色粗边框 + 硬偏移阴影（无模糊）
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: scheme.outline, width: 2.5),
          boxShadow: [
            BoxShadow(
              color: _hardShadow(theme),
              offset: _hovered ? const Offset(7, 7) : const Offset(4, 4),
            ),
          ],
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: widget.onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 粉彩字母头像：填充 + 粗边框
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: fill,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: scheme.outline, width: 2),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    _projectInitial(p.name),
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                      color: deep,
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
                            icon: Icon(Icons.more_vert, size: 20),
                            style: IconButton.styleFrom(
                              padding: EdgeInsets.zero,
                              minimumSize: const Size(44, 44),
                              hoverColor: scheme.primaryContainer
                                  .withValues(alpha: 0.5),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(6),
                                side: BorderSide(
                                  color: scheme.outline,
                                  width: 2,
                                ),
                              ),
                            ),
                            onSelected: (v) {
                              if (v == 'edit') widget.onEdit();
                              if (v == 'delete') widget.onDelete();
                            },
                            itemBuilder: (ctx) => const [
                              PopupMenuItem(
                                value: 'edit',
                                child: Text('编辑项目'),
                              ),
                              PopupMenuItem(
                                value: 'delete',
                                child: Text('删除项目'),
                              ),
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
                            // 进度轨道：灰底 + 墨色细边框
                            child: Container(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(
                                  color: scheme.outline,
                                  width: 1.5,
                                ),
                              ),
                              // 进度填充补间（kMotionProgress）：% 数字即时更新
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: TweenAnimationBuilder<double>(
                                  tween: Tween<double>(
                                    begin: 0,
                                    end: progress / 100,
                                  ),
                                  duration: motionDuration(
                                    context,
                                    kMotionProgress,
                                  ),
                                  curve: kMotionEnter,
                                  builder: (context, value, child) =>
                                      LinearProgressIndicator(
                                    value: value,
                                    minHeight: 8,
                                    backgroundColor:
                                        scheme.surfaceContainerHighest,
                                  ),
                                ),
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
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 行内“新建项目”入口：融入列表流的“幽灵卡片”；悬停时硬阴影出现
class _AddProjectCard extends StatefulWidget {
  const _AddProjectCard({required this.onCreate});

  final VoidCallback onCreate;

  @override
  State<_AddProjectCard> createState() => _AddProjectCardState();
}

class _AddProjectCardState extends State<_AddProjectCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: motionDuration(context, kMotionMicro),
        curve: kMotionMicroCurve,
        margin: const EdgeInsets.symmetric(vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: theme.colorScheme.outline, width: 2),
          color: theme.colorScheme.surface,
          boxShadow: _hovered
              ? [
                  BoxShadow(
                    color: _hardShadow(theme),
                    offset: const Offset(4, 4),
                  ),
                ]
              : null,
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: widget.onCreate,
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
          // 薄荷粉彩容器 + 粗边框（树 = 生长语义色）
          Container(
            width: 88,
            height: 88,
            decoration: BoxDecoration(
              color: theme.colorScheme.secondaryContainer,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: theme.colorScheme.outline, width: 2.5),
            ),
            child: Icon(
              Icons.account_tree_outlined,
              size: 44,
              color: theme.colorScheme.onSecondaryContainer,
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