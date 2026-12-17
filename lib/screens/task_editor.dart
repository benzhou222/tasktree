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

  final titleCtrl = TextEditingController(text: existing?.title ?? '');
  final notesCtrl = TextEditingController(text: existing?.notes ?? '');
  var status = existing?.status ?? TaskStatus.todo;
  var manual = existing?.manualProgress;
  var dueDate = existing?.dueDate;
  final isParent = (existing?.children.length ?? 0) > 0;

  await showDialog<void>(
    context: context,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setDialogState) {
          // 叶子任务：未手动设置进度时按当前所选状态推导（与 TaskNode.progress
          // 规则一致，状态切换时滑块实时更新）；父任务：进度由子任务汇总，只读展示
          final effective = isParent
              ? existing?.progress ?? 0
              : _statusProgress(status);
          return AlertDialog(
            title: Text(existing == null ? '新建任务' : '编辑任务'),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: titleCtrl,
                      autofocus: true,
                      decoration: const InputDecoration(labelText: '任务标题'),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: notesCtrl,
                      maxLines: 3,
                      decoration: const InputDecoration(labelText: '备注（可选）'),
                    ),
                    const SizedBox(height: 16),
                    // 状态
                    DropdownButtonFormField<TaskStatus>(
                      initialValue: status,
                      decoration: const InputDecoration(labelText: '状态'),
                      items: TaskStatus.values
                          .map(
                            (s) => DropdownMenuItem(
                              value: s,
                              child: Text(s.label),
                            ),
                          )
                          .toList(),
                      onChanged: (v) => setDialogState(() {
                        status = v ?? TaskStatus.todo;
                      }),
                    ),
                    const SizedBox(height: 12),
                    // 截止日期
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.event),
                            label: Text(
                              dueDate == null
                                  ? '设置截止日期'
                                  : '截止：${_fmt(dueDate!)}',
                            ),
                            onPressed: () async {
                              final now = DateTime.now();
                              final picked = await showDatePicker(
                                context: ctx,
                                initialDate: dueDate ?? now,
                                firstDate: DateTime(2000),
                                lastDate: DateTime(2100),
                              );
                              if (picked != null) {
                                setDialogState(() => dueDate = picked);
                              }
                            },
                          ),
                        ),
                        if (dueDate != null)
                          TextButton(
                            onPressed: () =>
                                setDialogState(() => dueDate = null),
                            child: const Text('清除'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    // 手动进度（仅叶子任务）
                    if (!isParent) ...[
                      Text(
                        '手动进度（可选，留空则按状态推导）',
                        style: Theme.of(ctx).textTheme.bodySmall,
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: Slider(
                              value: (manual ?? effective).toDouble().clamp(
                                0.0,
                                100.0,
                              ),
                              max: 100,
                              divisions: 20,
                              label: '${(manual ?? effective).round()}%',
                              onChanged: (v) =>
                                  setDialogState(() => manual = v.round()),
                            ),
                          ),
                          Text(
                            '${(manual ?? effective).round()}%',
                            style: Theme.of(ctx).textTheme.labelLarge,
                          ),
                        ],
                      ),
                      if (manual != null)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            onPressed: () =>
                                setDialogState(() => manual = null),
                            child: const Text('清除手动进度'),
                          ),
                        ),
                    ] else
                      Text(
                        '该任务包含子任务，进度由子任务自动汇总（当前 ${effective.toStringAsFixed(0)}%）',
                        style: Theme.of(ctx).textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () {
                  final title = titleCtrl.text.trim();
                  if (title.isEmpty) return;
                  if (existing == null) {
                    state.addTask(
                      pid,
                      parentId: parentId,
                      title: title,
                      notes: notesCtrl.text.trim(),
                      status: status,
                      manualProgress: manual,
                      dueDate: dueDate,
                    );
                  } else {
                    state.updateTask(
                      existing.id,
                      title: title,
                      notes: notesCtrl.text.trim(),
                      status: status,
                      manualProgress: manual,
                      dueDate: dueDate,
                    );
                  }
                  Navigator.pop(ctx);
                },
                child: const Text('保存'),
              ),
            ],
          );
        },
      );
    },
  );
  titleCtrl.dispose();
  notesCtrl.dispose();
}

/// 叶子任务按状态推导的进度（与 TaskNode.progress 的规则保持一致）
double _statusProgress(TaskStatus s) => switch (s) {
  TaskStatus.todo => 0,
  TaskStatus.doing => 50,
  TaskStatus.done => 100,
};

String _fmt(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
