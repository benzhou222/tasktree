import 'package:flutter/material.dart';

import '../app_state.dart';
import '../models.dart';
import '../motion.dart';

/// 编辑页根表面 key（测试用：断言编辑页占满屏幕）
const Key kTaskEditorSurfaceKey = Key('task-editor-surface');

/// 新建/编辑任务对话框（占满屏幕的大窗口）。
/// - 传 taskId：编辑已有任务
/// - 传 parentId：在该父任务下新建子任务
/// - 都不传：在当前项目根级新建任务
///
/// 入口：任务行行尾「编辑」按钮，或直接点击叶子任务行（见 task_tile.dart）。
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
    builder: (ctx) => PopIn(
      child: _TaskEditorDialog(
        state: state,
        pid: pid,
        existing: existing,
        parentId: parentId,
      ),
    ),
  );
}

/// 任务编辑器对话框：粗边框大窗口，尽量占满屏幕（四周留 12px 边距）。
///
/// - 宽屏（内容区 ≥ 600px）：左侧标题 + 备注、右侧 进度/状态/截止 双栏
///   （两栏各自上下居中）；窄屏退化为纵向单列；内容超高时可滚动
/// - 标题为空时「保存」按钮禁用（不再静默无反应）
/// - 进度是唯一输入（0=待处理 / 1-99=进行中 / 100=已完成）：叶子任务用
///   滑块/状态预设设置，父任务进度由子任务汇总、只读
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
  late double _progress;
  late DateTime? _dueDate;
  late final bool _isParent;

  /// 标题是否非空（驱动「保存」按钮的禁用态）
  bool _titleValid = true;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _titleCtrl = TextEditingController(text: e?.title ?? '');
    _notesCtrl = TextEditingController(text: e?.notes ?? '');
    // 叶子任务：存储的进度值；父任务：子任务汇总值（只读，保存时写回被忽略）
    _progress = e?.progress ?? 0;
    _isParent = (e?.children.length ?? 0) > 0;
    _dueDate = e?.dueDate;
    _titleValid = _titleCtrl.text.trim().isNotEmpty;
    _titleCtrl.addListener(_onTitleChanged);
  }

  void _onTitleChanged() {
    final valid = _titleCtrl.text.trim().isNotEmpty;
    if (valid != _titleValid) setState(() => _titleValid = valid);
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
        progress: _progress,
        dueDate: _dueDate,
      );
    } else {
      widget.state.updateTask(
        widget.existing!.id,
        title: title,
        notes: _notesCtrl.text.trim(),
        progress: _progress,
        dueDate: _dueDate,
      );
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final size = MediaQuery.sizeOf(context);
    final existing = widget.existing;
    return Dialog(
      insetPadding: const EdgeInsets.all(12),
      backgroundColor: scheme.surface,
      // 占满屏幕（扣除四周 12px 边距）；键盘弹起时可用空间自动收缩
      constraints: BoxConstraints(
        maxWidth: size.width - 24,
        maxHeight: size.height - 24,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: scheme.outline, width: 2.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        key: kTaskEditorSurfaceKey,
        mainAxisSize: MainAxisSize.max,
        children: [
          // 标题栏
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 8, 14),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    existing == null ? '新建任务' : '编辑任务',
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  tooltip: '关闭',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close, size: 20),
                ),
              ],
            ),
          ),
          const Divider(height: 2),
          // 表单内容（超高可滚动；宽屏双栏 / 窄屏单列）
          Expanded(
            child: LayoutBuilder(
              builder: (ctx, constraints) {
                final wide = constraints.maxWidth >= 600;
                final form = _buildForm(wide: wide);
                if (!wide) {
                  return SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: form,
                  );
                }
                // 宽屏：表单在内容区垂直居中（内容超高时仍可滚动）；
                // 双栏底部对齐见 _buildForm 的 Row
                return SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: ConstrainedBox(
                    constraints:
                        BoxConstraints(minHeight: constraints.maxHeight - 40),
                    child: Center(child: form),
                  ),
                );
              },
            ),
          ),
          // 底部操作栏
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('取消'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _titleValid ? _save : null,
                  child: const Text('保存'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 表单主体：宽屏双栏（左 标题+备注 / 右 进度+状态+截止），各自上下
  /// 居中；窄屏纵向单列
  Widget _buildForm({required bool wide}) {
    final titleField = TextField(
      controller: _titleCtrl,
      autofocus: true,
      decoration: const InputDecoration(labelText: '任务标题'),
    );
    final notesField = TextField(
      controller: _notesCtrl,
      minLines: 3,
      maxLines: 8,
      decoration: const InputDecoration(labelText: '备注（可选）'),
    );
    if (!wide) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          titleField,
          const SizedBox(height: 12),
          notesField,
          const SizedBox(height: 16),
          _progressSection(),
          const SizedBox(height: 16),
          _statusSection(),
          const SizedBox(height: 16),
          _dueSection(),
        ],
      );
    }
    // 双栏各自上下居中：Row 高度取较高一栏的自然高度，较矮一栏
    // 垂直悬浮居中，两栏垂直中心重合（不再强制等高边对齐：备注框
    // 与日期区都用自然高度）。表单整体由外层 Center 居中、超高滚动。
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              titleField,
              const SizedBox(height: 12),
              notesField,
            ],
          ),
        ),
        const SizedBox(width: 24),
        SizedBox(
          width: 320,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _progressSection(),
              const SizedBox(height: 16),
              _statusSection(),
              const SizedBox(height: 16),
              _dueSection(),
            ],
          ),
        ),
      ],
    );
  }

  /// 状态选择：粉彩块状 ChoiceChip（粗野主义）。
  ///
  /// 状态由进度派生，chip 是进度预设（点击即把进度推进到该状态的规范值
  /// 0/50/100）；父任务进度由子任务汇总，状态只读、不可点击。
  /// chip 在均分槽位内自然宽度居中，选中时左右扩张（见 [_StatusChip]）。
  Widget _statusSection() {
    final derived = statusFromProgress(_progress);
    final statuses = TaskStatus.values;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '状态',
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            for (var i = 0; i < statuses.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: Center(
                  child: _StatusChip(
                    label: statuses[i].label,
                    selected: derived == statuses[i],
                    onSelected: _isParent
                        ? null
                        : (_) =>
                            setState(() => _progress = statuses[i].progress),
                    selectedColor: _statusChipFill(context, statuses[i]),
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  /// 截止日期选择：标题行（清除按钮居右）+ 满宽按钮。
  ///
  /// 清除放在标题行而非按钮行，按钮始终占满整行宽度，
  /// 与进度滑块、状态 chip 等宽对齐。
  Widget _dueSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              '截止日期',
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const Spacer(),
            if (_dueDate != null)
              TextButton(
                onPressed: () => setState(() => _dueDate = null),
                child: const Text('清除'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            icon: const Icon(Icons.event),
            label: Text(
              _dueDate == null ? '设置截止日期' : '截止：${_fmt(_dueDate!)}',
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
      ],
    );
  }

  /// 进度（置顶）：叶子任务用滑块直接设置（0-100，状态随之派生）；
  /// 父任务进度由子任务汇总、只读展示。
  ///
  /// 百分比常显在标题行右侧，滑块独占整行宽度，与状态 chip、
  /// 日期按钮等宽对齐：`padding: EdgeInsets.zero` 去掉 Material
  /// 默认按拇指/overlay 尺寸预留的轨道内缩，轨道遂占满整行。
  Widget _progressSection() {
    final value = _isParent ? (widget.existing?.progress ?? 0) : _progress;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              '进度',
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const Spacer(),
            Text(
              '${value.toStringAsFixed(0)}%',
              style: Theme.of(context).textTheme.labelLarge,
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_isParent)
          Text(
            '该任务包含子任务，进度由子任务自动汇总',
            style: Theme.of(context).textTheme.bodySmall,
          )
        else
          Slider(
            value: _progress.clamp(0.0, 100.0).toDouble(),
            max: 100,
            divisions: 20,
            label: '${_progress.round()}%',
            padding: EdgeInsets.zero,
            onChanged: (v) =>
                setState(() => _progress = v.round().toDouble()),
          ),
      ],
    );
  }
}

/// 状态 chip：选中态左右扩张动效。
///
/// chip 在均分槽位内取自然宽度（标签均三字、等宽），水平内边距随选中
/// 状态在 12 ↔ 22 间补间（[kMotionComponent]，[kMotionMicroCurve]）——
/// 选中时向左右两侧对称扩张、取消时收回，扩张量小于槽位余量故不会
/// 压到相邻 chip。reduced-motion 时直接跳到终态。父任务 chip 只读
/// （onSelected 为 null），选中态不变、不触发动效。
class _StatusChip extends StatefulWidget {
  const _StatusChip({
    required this.label,
    required this.selected,
    required this.onSelected,
    required this.selectedColor,
  });

  final String label;
  final bool selected;
  final ValueChanged<bool?>? onSelected;
  final Color selectedColor;

  @override
  State<_StatusChip> createState() => _StatusChipState();
}

class _StatusChipState extends State<_StatusChip>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _t;

  static const double _paddingBase = 12;
  static const double _paddingExpand = 22;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: kMotionComponent);
    _t = CurvedAnimation(parent: _controller, curve: kMotionMicroCurve);
    // 初始选中态直接呈现扩张终态（打开对话框不播放动画）
    _controller.value = widget.selected ? 1.0 : 0.0;
  }

  @override
  void didUpdateWidget(_StatusChip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected == oldWidget.selected) return;
    final duration = motionDuration(context, kMotionComponent);
    if (duration == Duration.zero) {
      _controller.value = widget.selected ? 1.0 : 0.0;
    } else if (widget.selected) {
      _controller.forward();
    } else {
      _controller.reverse();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) => ChoiceChip(
        label: Text(
          widget.label,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        // 选中态不显示对号（仅靠填充色 + 扩张区分）
        showCheckmark: false,
        selected: widget.selected,
        onSelected: widget.onSelected,
        selectedColor: widget.selectedColor,
        backgroundColor: theme.colorScheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: BorderSide(color: theme.colorScheme.outline, width: 2),
        ),
        padding: EdgeInsets.symmetric(
          horizontal: _paddingBase + (_paddingExpand - _paddingBase) * _t.value,
          vertical: 8,
        ),
      ),
    );
  }
}

/// 状态 chip 的粉彩填充色：待处理灰 / 进行中奶油黄 / 完成薄荷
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

String _fmt(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';