import 'package:flutter/material.dart';

import '../accent_schemes.dart';
import '../app_state.dart';
import '../models.dart';
import '../motion.dart';
import '../undo_feedback.dart';
import 'task_editor.dart';

/// 树状视图层级连接线绘制层的 key（测试用）
const Key kTreeGuideKey = Key('tree-guides');

/// 任务行进场动画层（opacity）的 key（测试用）
const Key kRowEnterKey = Key('row-enter');

/// 拖拽放置的数据
class DropTarget {
  const DropTarget({required this.taskId});

  /// 被拖动任务的 id
  final String taskId;
}

/// 落点区域（目标行纵向三分）：上 = 插到前面；中 = 成为子任务；下 = 插到后面
enum _DropZone { before, into, after }

/// 单个任务节点行（树状缩进）
///
/// 交互设计（新粗野主义）：
/// - 行 = 粗边框块（悬停出现硬偏移阴影）；进度 = 行背景薄荷填充（宽 = 进度%）
/// - 点击任务行：有子任务时展开/折叠；叶子任务（末端树叶）直接进入编辑页
/// - 状态图标：叶子任务点击循环切换（待处理 → 进行中 → 已完成）；
///   父任务的标示由所有子任务的汇总进度决定（不可点击）
/// - 行尾直接按钮：添加子任务、编辑；低频操作收进「⋯」菜单：
///   复制任务（含子树）、粘贴为子任务 / 粘贴到此任务之后（仅剪贴板非空时）、
///   上移/下移、子树状态切换、删除任务
/// - 拖动（长按）= 位置调整 + 改变层级的统一入口：
///   - 落在目标行上 1/4 → 插到其前面成为同级（行顶部插入线）
///   - 落在目标行中 1/2 → 成为其子任务（整行高亮）
///   - 落在目标行下 1/4 → 插到其后面成为同级（行底部插入线）
///   - 拖到自己子树内被拒绝（无任何指示，防止环）
/// - 视图模式：列表视图（缩进平铺）或树状视图（│├└ 层级连接线），
///   由项目页顶栏按钮切换（[AppState.viewMode]）
class TaskTile extends StatefulWidget {
  const TaskTile({
    super.key,
    required this.node,
    required this.depth,
    required this.state,
    required this.expanded,
    this.isLast = true,
    this.notLast = const <bool>[],
  });

  final TaskNode node;
  final int depth;
  final AppState state;
  final bool expanded;

  /// 树状视图：是否为其父任务的最后一个子任务（决定 └─ / ├─ 肘形）
  final bool isLast;

  /// 树状视图：各祖先层级下方是否还有后续兄弟（│ 延续线）；
  /// 长度 = max(0, depth - 1)，根级为空
  final List<bool> notLast;

  @override
  State<TaskTile> createState() => _TaskTileState();
}

class _TaskTileState extends State<TaskTile> with TickerProviderStateMixin {
  /// 拖动悬停在本行时的当前落点区域；null = 未悬停或被拒绝
  _DropZone? _zone;

  /// 鼠标悬停：出现硬偏移阴影（粗野主义的"抬起"反馈）
  bool _hovered = false;

  /// 状态切换时的"弹跳"反馈动画（控制器 + 缩放曲线 1 → 1.4 → 1）
  late final AnimationController _popController;
  late final Animation<double> _popScale;

  /// 行进场动画：首次挂载播一次（opacity 0→1 + 水平位移 (-16,0)→0）
  late final AnimationController _enterController;
  late final Animation<double> _enterFade;
  bool _enterPlayed = false;

  /// 行退场动画：删除确认时播放（SizeTransition 收拢 + 淡出）
  late final AnimationController _exitController;
  late final Animation<double> _exitScale;
  late final Animation<double> _exitFade;

  @override
  void initState() {
    super.initState();
    _popController = AnimationController(
      vsync: this,
      duration: kMotionExpressive,
    );
    _popScale = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween<double>(begin: 1.0, end: 1.4),
        weight: 40,
      ),
      TweenSequenceItem(
        tween: Tween<double>(begin: 1.4, end: 1.0),
        weight: 60,
      ),
    ]).animate(_popController);

    _enterController = AnimationController(
      vsync: this,
      duration: kMotionComponent,
    );
    _enterFade = CurvedAnimation(parent: _enterController, curve: kMotionEnter);

    _exitController = AnimationController(
      vsync: this,
      duration: kMotionComponent,
    );
    final exitCurve = CurvedAnimation(
      parent: _exitController,
      curve: kMotionExit,
    );
    _exitScale = Tween<double>(begin: 1.0, end: 0.0).animate(exitCurve);
    _exitFade = Tween<double>(begin: 1.0, end: 0.0).animate(exitCurve);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 进场动画只在首次挂载播一次；reduced-motion 时直接跳到终态
    if (!_enterPlayed) {
      _enterPlayed = true;
      if (motionEnabled(context)) {
        _enterController.forward();
      } else {
        _enterController.value = 1.0;
      }
    }
  }

  @override
  void dispose() {
    _popController.dispose();
    _enterController.dispose();
    _exitController.dispose();
    super.dispose();
  }

  TaskNode get node => widget.node;
  int get depth => widget.depth;
  AppState get state => widget.state;
  bool get expanded => widget.expanded;

  /// 硬阴影颜色：见 [hardShadowColor]
  Color _shadowColor(ThemeData theme) => hardShadowColor(theme);

  /// 状态标示颜色：由 [TaskNode.status] 派生（进度 0 = 待处理灰 /
  /// 1–99 = 进行中奶油黄 / 100 = 完成薄荷）。父任务的状态由子任务
  /// 汇总进度决定，叶子任务由自身进度决定。
  Color _statusColor(ThemeData theme) {
    switch (node.status) {
      case TaskStatus.todo:
        return theme.colorScheme.onSurfaceVariant;
      case TaskStatus.doing:
        return theme.colorScheme.tertiary;
      case TaskStatus.done:
        return theme.colorScheme.secondary;
    }
  }

  /// 状态标示图标（规则同 [_statusColor]）
  IconData _statusIcon() {
    switch (node.status) {
      case TaskStatus.todo:
        return Icons.circle_outlined;
      case TaskStatus.doing:
        return Icons.pending;
      case TaskStatus.done:
        return Icons.check_circle;
    }
  }

  Future<void> _confirmDelete(BuildContext context) async {
    final hasChildren = node.hasChildren;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => PopIn(
        child: AlertDialog(
          title: const Text('删除任务'),
          content: Text(
            hasChildren
                ? '「${node.title}」及其所有子任务都会被删除，确定吗？'
                  '（删除后可在 5 秒内撤销）'
                : '确定删除「${node.title}」吗？（删除后可在 5 秒内撤销）',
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
              child: const Text('删除'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      // 等确认对话框退场动画结束再删除：避免「对话框淡出 + 行消失 +
      // 列表位移 + SnackBar 进场」同帧叠加造成闪动（见 kDialogExitDuration）
      await Future<void>.delayed(kDialogExitDuration);
      // 行退场编排：收拢 + 淡出（reduced-motion 时归零跳过）。
      // 若本行在动画期间被卸载（如用户返回首页），固定时长等待仍会完成，
      // 删除不被动画阻塞
      if (context.mounted && motionEnabled(context)) {
        _exitController.forward();
        await Future<void>.delayed(kMotionComponent);
      }
      state.deleteTask(node.id);
      if (context.mounted) {
        showUndoSnackBar(
          context,
          state,
          '已删除「${node.title}」及其子树',
        );
      }
    }
  }

  /// 把落点的全局坐标换算到本行局部坐标并判定落点区域：
  /// 上 1/4 → 插到前面；中 1/2 → 成为子任务；下 1/4 → 插到后面。
  _DropZone? _zoneFromOffset(Offset globalOffset) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize || box.size.height <= 0) return null;
    final local = box.globalToLocal(globalOffset);
    final frac = local.dy / box.size.height;
    if (frac < 0.25) return _DropZone.before;
    if (frac > 0.75) return _DropZone.after;
    return _DropZone.into;
  }

  /// 拖动悬停时更新落点指示（DragTarget 没有 onEnter，靠 onMove 维护）
  void _updateZone(DragTargetDetails<DropTarget> details) {
    final zone = _zoneFromOffset(details.offset);
    if (zone != null && _zone != zone) {
      setState(() => _zone = zone);
    }
  }

  void _clearZone() {
    if (_zone != null) setState(() => _zone = null);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final done = node.isEffectivelyDone;
    final progress = node.progress;
    final overdue = !done && isOverdue(node.dueDate);
    // 树状视图：层级连接线绘制在行内；列表视图：整体缩进
    final tree = state.viewMode == TaskViewMode.tree;

    final Widget row = Padding(
      padding: EdgeInsets.only(
        left: tree ? 0 : depth * 22.0,
        right: 4,
        bottom: 6,
      ),
      // 整行作为拖放目标：拒绝自己与自己的子树（防止环），其余行都可放置
      child: DragTarget<DropTarget>(
        onWillAcceptWithDetails: (details) =>
            details.data.taskId != node.id &&
            !state.isInSubtree(details.data.taskId, node.id),
        onMove: _updateZone,
        onLeave: (_) => _clearZone(),
        onAcceptWithDetails: (details) {
          // LongPressDraggable 指定了 pointerDragAnchorStrategy（见下），
          // details.offset 为落点的全局坐标，按本行纵向位置判定落点区域：
          // 上 1/4 插到前面；中 1/2 成为子任务；下 1/4 插到后面
          final zone = _zoneFromOffset(details.offset) ?? _DropZone.before;
          _clearZone();
          state.reorderTask(
            details.data.taskId,
            node.id,
            intoChild: zone == _DropZone.into,
            before: zone == _DropZone.before,
          );
        },
        builder: (context, candidateData, rejectedData) {
          final hovering = candidateData.isNotEmpty;
          // 长按拖动源
          return LongPressDraggable<DropTarget>(
            data: DropTarget(taskId: node.id),
            delay: const Duration(milliseconds: 250),
            // 使 DragTargetDetails.offset 携带落点的全局坐标，
            // 供 onMove/onAcceptWithDetails 计算插入位置
            dragAnchorStrategy: pointerDragAnchorStrategy,
            // 拖动中的任务块：粗边框 + 硬阴影
            feedback: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: theme.colorScheme.outline, width: 2),
                boxShadow: [
                  BoxShadow(color: _shadowColor(theme), offset: const Offset(4, 4)),
                ],
              ),
              child: Text(
                node.title,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ),
            childWhenDragging: Opacity(
              opacity: 0.4,
              child: Padding(
                padding: EdgeInsets.only(left: tree ? depth * 22.0 : 0),
                child: _buildRow(context, theme, done, progress, overdue),
              ),
            ),
            child: Stack(
              children: [
                // 树状视图：层级连接线（│├└），不拦截点击。
                // 层常驻（列表视图时全透明），随视图切换淡入/淡出
                Positioned.fill(
                  child: IgnorePointer(
                    child: AnimatedOpacity(
                      opacity: tree ? 1.0 : 0.0,
                      duration: motionDuration(context, kMotionComponent),
                      curve: kMotionMicroCurve,
                      child: CustomPaint(
                        key: kTreeGuideKey,
                        painter: _TreeGuidePainter(
                          depth: depth,
                          isLast: widget.isLast,
                          notLast: widget.notLast,
                          color: theme.colorScheme.outline,
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.only(left: tree ? depth * 22.0 : 0),
                  child: _buildRow(
                    context,
                    theme,
                    done,
                    progress,
                    overdue,
                    // 中区悬停：整行高亮 = 将成为该任务的子任务
                    highlight: hovering && _zone == _DropZone.into,
                  ),
                ),
                // 插入线指示：顶部 = 插到前面；底部 = 插到后面（墨色实线）
                if (hovering &&
                    (_zone == _DropZone.before || _zone == _DropZone.after))
                  Positioned(
                    top: _zone == _DropZone.before ? 0 : null,
                    bottom: _zone == _DropZone.after ? 0 : null,
                    left: 0,
                    right: 0,
                    child: IgnorePointer(
                      child: Container(
                        height: 3,
                        margin: const EdgeInsets.symmetric(horizontal: 2),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.outline,
                          borderRadius: BorderRadius.circular(1.5),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );

    // 行进场：opacity 0→1 + 水平位移 (-16,0)→0，首次挂载播一次。
    // 行退场：收拢 + 淡出（删除确认编排，见 [_confirmDelete]）。
    // 退场包裹常驻（未退场时控制器在 0 = 终态 1.0/1.0）：若按状态切换
    // 包裹层，同位置 widget 类型变化会导致整行元素树重挂载、捕获的
    // context 失效（SnackBar 无法弹出），故常驻包裹只由动画驱动
    return AnimatedBuilder(
      animation: _enterController,
      builder: (context, child) => Opacity(
        key: kRowEnterKey,
        opacity: _enterFade.value,
        child: Transform.translate(
          offset: Offset(-16.0 * (1.0 - _enterFade.value), 0),
          child: child!,
        ),
      ),
      child: FadeTransition(
        opacity: _exitFade,
        child: SizeTransition(sizeFactor: _exitScale, child: row),
      ),
    );
  }

  /// 粗野主义方形图标按钮：44×44、粗边框、小圆角、悬停填充粉彩
  Widget _brutalIconButton(
    ThemeData theme, {
    required IconData icon,
    required Color iconColor,
    required String tooltip,
    required VoidCallback onPressed,
  }) {
    return IconButton(
      icon: Icon(icon, size: 20, color: iconColor),
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        padding: EdgeInsets.zero,
        minimumSize: const Size(44, 44),
        hoverColor: theme.colorScheme.primaryContainer.withValues(alpha: 0.5),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: BorderSide(color: theme.colorScheme.outline, width: 2),
        ),
      ),
    );
  }

  /// 截止日期 chip：奶油黄粉彩块（逾期转珊瑚红）；粗边框小圆角
  Widget _dueChip(ThemeData theme, bool overdue) {
    final scheme = theme.colorScheme;
    final fg = overdue ? scheme.error : scheme.onSurface;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: overdue ? scheme.errorContainer : scheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: overdue ? scheme.error : scheme.outline,
          width: 1.5,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.event, size: 12, color: fg),
          const SizedBox(width: 3),
          Text(
            _formatDate(node.dueDate!),
            style: theme.textTheme.bodySmall?.copyWith(
              color: fg,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  /// 行主体：粗边框块（悬停硬阴影）+ 进度背景填充 + 内容行
  Widget _buildRow(
    BuildContext context,
    ThemeData theme,
    bool done,
    double progress,
    bool overdue, {
    bool highlight = false,
  }) {
    final scheme = theme.colorScheme;
    final ink = scheme.outline;
    return InkWell(
      // 点击任务行：父任务 = 展开/折叠；叶子任务 = 直接进入编辑页
      onTap: node.hasChildren
          ? () => state.toggleExpanded(node.id)
          : () => showTaskEditor(context, state: state, taskId: node.id),
      borderRadius: BorderRadius.circular(6),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: AnimatedContainer(
          duration: motionDuration(context, kMotionMicro),
          curve: kMotionMicroCurve,
          decoration: BoxDecoration(
            color: highlight ? scheme.primaryContainer : scheme.surface,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: highlight ? scheme.primary : ink,
              width: highlight ? 2.5 : 2,
            ),
            boxShadow: (highlight || _hovered)
                ? [BoxShadow(color: _shadowColor(theme), offset: const Offset(3, 3))]
                : null,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LayoutBuilder(
              builder: (ctx, constraints) => Stack(
                children: [
                  // 进度背景填充：自左向右的薄荷块，宽 = 进度%（落点高亮时隐藏）
                  if (!highlight && progress > 0)
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      width: constraints.maxWidth *
                          (progress / 100).clamp(0.0, 1.0),
                      child: IgnorePointer(
                        child: Container(color: scheme.secondaryContainer),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 8,
                      horizontal: 10,
                    ),
                    child: Row(
                      children: [
                        // 展开/折叠箭头（旋转动画：收起 → 右，展开 → 下）
                        SizedBox(
                          width: 24,
                          child: node.hasChildren
                              ? AnimatedRotation(
                                  turns: expanded ? 0.25 : 0.0,
                                  duration: motionDuration(
                                    context,
                                    kMotionComponent,
                                  ),
                                  curve: kMotionMicroCurve,
                                  child: Icon(
                                    Icons.chevron_right,
                                    size: 20,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                )
                              : null,
                        ),
                        // 状态标示：叶子任务点击循环切换；
                        // 父任务的标示由子任务汇总进度决定（不可点击，子树操作用菜单）
                        IconButton(
                          icon: ScaleTransition(
                            scale: _popScale,
                            child: Icon(
                              _statusIcon(),
                              color: _statusColor(theme),
                              size: 20,
                            ),
                          ),
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          tooltip: node.hasChildren
                              ? '状态由子任务进度决定（当前 '
                                  '${node.progress.toStringAsFixed(0)}%）'
                              : '当前：${node.status.label}（点击切换）',
                          onPressed: node.hasChildren
                              ? null
                              : () {
                                  _popController.forward(from: 0);
                                  state.cycleStatus(node.id);
                                },
                        ),
                        const SizedBox(width: 4),
                        // 标题 + 截止日期 chip + 备注
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                node.title,
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  decoration: done
                                      ? TextDecoration.lineThrough
                                      : null,
                                  color: done
                                      ? scheme.onSurfaceVariant
                                      : null,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                              if (node.dueDate != null || node.notes.isNotEmpty)
                                Row(
                                  children: [
                                    if (node.dueDate != null) ...[
                                      _dueChip(theme, overdue),
                                      const SizedBox(width: 8),
                                    ],
                                    if (node.notes.isNotEmpty)
                                      Expanded(
                                        child: Text(
                                          node.notes,
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(
                                            color: scheme.onSurfaceVariant,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        // ── 常用操作：直接显示的粗边框方形按钮（间距 4 对齐顶栏）──
                        _brutalIconButton(
                          theme,
                          icon: Icons.playlist_add,
                          iconColor: scheme.primary,
                          tooltip: '添加子任务',
                          onPressed: () => showTaskEditor(
                            context,
                            state: state,
                            parentId: node.id,
                          ),
                        ),
                        const SizedBox(width: 4),
                        _brutalIconButton(
                          theme,
                          icon: Icons.edit_outlined,
                          iconColor: scheme.onSurfaceVariant,
                          tooltip: '编辑任务',
                          onPressed: () => showTaskEditor(
                            context,
                            state: state,
                            taskId: node.id,
                          ),
                        ),
                        const SizedBox(width: 4),
                        // ── 低频操作：「⋯」菜单 ──
                        PopupMenuButton<String>(
                          tooltip: '更多操作',
                          icon: Icon(
                            Icons.more_horiz,
                            size: 20,
                            color: scheme.onSurface,
                          ),
                          style: IconButton.styleFrom(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(44, 44),
                            hoverColor: scheme.primaryContainer
                                .withValues(alpha: 0.5),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(6),
                              side: BorderSide(color: ink, width: 2),
                            ),
                          ),
                          onSelected: (v) {
                            switch (v) {
                              case 'copy':
                                state.copyTask(node.id);
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      '已复制「${node.title}」及其子任务',
                                    ),
                                    duration: const Duration(seconds: 2),
                                  ),
                                );
                              case 'pastechild':
                                state.pasteAsChild(node.id);
                              case 'pasteafter':
                                state.pasteAfter(node.id);
                              case 'up':
                                state.moveTask(node.id, -1);
                              case 'down':
                                state.moveTask(node.id, 1);
                              case 'done':
                                state.setSubtreeStatus(
                                  node.id,
                                  TaskStatus.done,
                                );
                              case 'reopen':
                                state.setSubtreeStatus(
                                  node.id,
                                  TaskStatus.todo,
                                );
                              case 'delete':
                                _confirmDelete(context);
                            }
                          },
                          itemBuilder: (ctx) => [
                            const PopupMenuItem(
                              value: 'copy',
                              child: Text('复制任务'),
                            ),
                            if (state.hasClipboard) ...[
                              const PopupMenuItem(
                                value: 'pastechild',
                                child: Text('粘贴为子任务'),
                              ),
                              const PopupMenuItem(
                                value: 'pasteafter',
                                child: Text('粘贴到此任务之后'),
                              ),
                            ],
                            const PopupMenuItem(
                              value: 'up',
                              child: Text('上移'),
                            ),
                            const PopupMenuItem(
                              value: 'down',
                              child: Text('下移'),
                            ),
                            if (!done)
                              const PopupMenuItem(
                                value: 'done',
                                child: Text('标记整棵子树完成'),
                              ),
                            if (done)
                              const PopupMenuItem(
                                value: 'reopen',
                                child: Text('重新打开子树'),
                              ),
                            PopupMenuItem(
                              value: 'delete',
                              child: Text(
                                '删除任务',
                                style: TextStyle(
                                  color: scheme.error,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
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

  String _formatDate(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

/// 树状视图：层级连接线绘制器
///
/// - 第 j 层（j < depth - 1）祖先下方还有后续兄弟 → 全高竖线 │
/// - 本行肘形连接器：├─（有后续兄弟，竖线全高）/ └─（最后一个子任务，
///   竖线仅上半），水平线指向任务内容
class _TreeGuidePainter extends CustomPainter {
  const _TreeGuidePainter({
    required this.depth,
    required this.isLast,
    required this.notLast,
    required this.color,
  });

  final int depth;
  final bool isLast;
  final List<bool> notLast;
  final Color color;

  /// 单元宽度（与列表视图缩进一致）与线宽（粗野主义加粗）
  static const double cellWidth = 22;
  static const double lineWidth = 2.5;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final midY = size.height / 2;

    // 祖先延续线：竖线跨行连续，形成层级主干
    for (var j = 0; j < depth - 1 && j < notLast.length; j++) {
      if (notLast[j]) {
        final x = j * cellWidth + cellWidth / 2 - lineWidth / 2;
        canvas.drawRect(Rect.fromLTWH(x, 0, lineWidth, size.height), paint);
      }
    }

    // 肘形连接器（本行与父任务的连接）
    if (depth >= 1) {
      final x = (depth - 1) * cellWidth + cellWidth / 2 - lineWidth / 2;
      // 竖线：├─ 全高（下方还有兄弟）；└─ 仅上半（最后一个子任务）
      canvas.drawRect(
        Rect.fromLTWH(x, 0, lineWidth, isLast ? midY : size.height),
        paint,
      );
      // 水平线：从竖线中点指向任务内容（连接线区域右缘）
      canvas.drawRect(
        Rect.fromLTWH(
          x,
          midY - lineWidth / 2,
          depth * cellWidth - x,
          lineWidth,
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_TreeGuidePainter old) =>
      old.depth != depth ||
      old.isLast != isLast ||
      old.color != color ||
      !identical(old.notLast, notLast);
}