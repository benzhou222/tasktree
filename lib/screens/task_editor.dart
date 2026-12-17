import 'package:flutter/material.dart';

import '../app_state.dart';
import '../models.dart';

/// 新建/编辑任务对话框。
/// - 传 taskId：编辑已有任务
/// - 传 parentId：在该父任务下新建子任务
/// - 都不传：在当前项目根级新建任务
Future<void> showTaskEditor(
  BuildContext context, {
  required AppState state,
  String? projectId,
  String? taskId,
  String? parentId,
}) async {
  // 确定所属项目
  final pid = projectId ?? state.currentProjectId;
  if (pid == null) return;
  final project = state.projectById(pid);
  if (project == null) return;

  final existing = taskId == null ? null : project.findTask(taskId);
  if (taskId != null && existing == null) return;

  await showDialog<void>(
    context: context,
    builder: (ctx) => _TaskEditorDialog(
      state: state,
      pid: pid,
      existing: existing,
      parentId: parentId,
    ),
  );
}

/// 任务编辑器对话框。
///
/// TextEditingController 由 State 持有并在 [State.dispose] 中释放——
/// dispose 发生在路由完全离开树之后；若像旧实现那样在 showDialog
/// 返回后立即 dispose，关闭动画期间的重建会踩到已释放的控制器，
/// 引发框架断言级联（dependents.isEmpty 等）。
class _TaskEditorDialog extends StatefulWidget {
  const _TaskEditorDialog({
    required this.state,
    required this.pid,
    required this.existing,
    this.parentId,
  });

  final AppState state;
  final String pid;
  final TaskNode? existing;
  final String? parentId;

  @override
  State<_TaskEditorDialog> createState() => _TaskEditorDialogState();
}

class _TaskEditorDialogState extends State<_TaskEditorDialog> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _notesCtrl;
  late TaskStatus _status;
  late int? _manual;
  late DateTime? _dueDate;
  late final bool _isParent;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _titleCtrl = TextEditingController(text: e?.title ?? '');
    _notesCtrl = TextEditingController(text: e?.notes ?? '');
    _status = e?.status ?? TaskStatus.todo;
    _manual = e?.manualProgress;
    _dueDate = e?.dueDate;
    _isParent = (e?.children.length ?? 0) > 0;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  void _save() {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) return;
    if (widget.existing == null) {
      widget.state.addTask(
        widget.pid,
        parentId: widget.parentId,
        title: title,
        notes: _notesCtrl.text.trim(),
        status: _status,
        manualProgress: _manual,
        dueDate: _dueDate,
      );
    } else {
      widget.state.updateTask(
        widget.existing!.id,
        title: title,
        notes: _notesCtrl.text.trim(),
        status: _status,
        manualProgress: _manual,
        dueDate: _dueDate,
      );
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final existing = widget.existing;
    // 叶子任务：未手动设置进度时按当前所选状态推导（与 TaskNode.progress
    // 规则一致，状态切换时滑块实时更新）；父任务：进度由子任务汇总，只读展示
    final effective = _isParent
        ? existing?.progress ?? 0
        : _statusProgress(_status);
    return AlertDialog(
      title: Text(existing == null ? '新建任务' : '编辑任务'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _titleCtrl,
                autofocus: true,
                decoration: const InputDecoration(labelText: '任务标题'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _notesCtrl,
                maxLines: 3,
                decoration: const InputDecoration(labelText: '备注（可选）'),
              ),
              const SizedBox(height: 16),
              // 状态：粉彩块状选择（粗野主义 ChoiceChip）
              Text(
                '状态',
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final s in TaskStatus.values)
                    ChoiceChip(
                      label: Text(
                        s.label,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      selected: _status == s,
                      onSelected: (_) => setState(() => _status = s),
                      selectedColor: _statusChipFill(context, s),
                      backgroundColor: Theme.of(context).colorScheme.surface,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(6),
                        side: BorderSide(
                          color: Theme.of(context).colorScheme.outline,
                          width: 2,
                        ),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              // 截止日期
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.event),
                      label: Text(
                        _dueDate == null
                            ? '设置截止日期'
                            : '截止：${_fmt(_dueDate!)}',
                      ),
                      onPressed: () async {
                        final now = DateTime.now();
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: _dueDate ?? now,
                          firstDate: DateTime(2000),
                          lastDate: DateTime(2100),
                        );
                        if (picked != null) {
                          setState(() => _dueDate = picked);
                        }
                      },
                    ),
                  ),
                  if (_dueDate != null)
                    TextButton(
                      onPressed: () => setState(() => _dueDate = null),
                      child: const Text('清除'),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              // 手动进度（仅叶子任务）
              if (!_isParent) ...[
                Text(
                  '手动进度（可选，留空则按状态推导）',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                Row(
                  children: [
                    Expanded(
                      child: Slider(
                        value: (_manual ?? effective).toDouble().clamp(
                          0.0,
                          100.0,
                        ),
                        max: 100,
                        divisions: 20,
                        label: '${(_manual ?? effective).round()}%',
                        onChanged: (v) => setState(() => _manual = v.round()),
                      ),
                    ),
                    Text(
                      '${(_manual ?? effective).round()}%',
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                  ],
                ),
                if (_manual != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () => setState(() => _manual = null),
                      child: const Text('清除手动进度'),
                    ),
                  ),
              ] else
                Text(
                  '该任务包含子任务，进度由子任务自动汇总（当前 '
                  '${effective.toStringAsFixed(0)}%）',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _save,
          child: const Text('保存'),
        ),
      ],
    );
  }
}

/// 状态 chip 的粉彩填充色：待办灰 / 进行中奶油黄 / 完成薄荷
Color _statusChipFill(BuildContext ctx, TaskStatus s) {
  final scheme = Theme.of(ctx).colorScheme;
  switch (s) {
    case TaskStatus.todo:
      return scheme.surfaceContainerHighest;
    case TaskStatus.doing:
      return scheme.tertiaryContainer;
    case TaskStatus.done:
      return scheme.secondaryContainer;
  }
}

/// 叶子任务按状态推导的进度（与 TaskNode.progress 的规则保持一致）
double _statusProgress(TaskStatus s) => switch (s) {
  TaskStatus.todo => 0,
  TaskStatus.doing => 50,
  TaskStatus.done => 100,
};

String _fmt(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';