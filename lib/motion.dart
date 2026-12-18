import 'package:flutter/widgets.dart';

/// 动效令牌：全应用统一的动画时长与曲线（新粗野主义机械感）。
///
/// 个性：硬调——短促硬调；进场用 easeOut 系快停，退场用 easeIn 加速离开；
/// 除状态弹跳外不用 overshoot 回弹。
///
/// reduced-motion：系统开启「禁用动画」时 [motionEnabled] 返回 false，
/// 所有动画时长应归零/跳过（配合 [motionDuration] 使用）。

/// 微交互：悬停阴影/颜色展开（120ms）
const Duration kMotionMicro = Duration(milliseconds: 120);

/// 组件级：箭头旋转、行进场/退场、视图线淡入（200ms）
const Duration kMotionComponent = Duration(milliseconds: 200);

/// 表现级：状态图标弹跳（260ms）
const Duration kMotionExpressive = Duration(milliseconds: 260);

/// 对话框进场 pop（220ms）
const Duration kMotionDialogIn = Duration(milliseconds: 220);

/// 进度条填充补间（300ms）
const Duration kMotionProgress = Duration(milliseconds: 300);

/// 结构进场曲线：easeOut 系快停
const Curve kMotionEnter = Curves.easeOutCubic;

/// 退场曲线：easeIn 加速离开
const Curve kMotionExit = Curves.easeIn;

/// 微交互曲线
const Curve kMotionMicroCurve = Curves.easeOut;

/// 动画是否允许：系统开启「禁用动画」（reduced-motion）时为 false。
/// 为 false 时所有动画时长应归零/跳过。
bool motionEnabled(BuildContext context) =>
    !MediaQuery.disableAnimationsOf(context);

/// reduced-motion 下的动画时长：[motionEnabled] 为 false 时归零。
Duration motionDuration(BuildContext context, Duration duration) =>
    motionEnabled(context) ? duration : Duration.zero;

/// 对话框进场 pop 包裹：opacity 0→1 + scale 0.94→1
/// （[kMotionDialogIn]，[kMotionEnter]）。
///
/// showDialog 不暴露 transitionBuilder，故以本组件包裹对话框根内容
/// 实现进场动画；退场仍走路由默认淡出（见 undo_feedback.dart 的
/// kDialogExitDuration，语义不变）。reduced-motion 时直接跳到终态。
class PopIn extends StatefulWidget {
  const PopIn({super.key, required this.child});

  final Widget child;

  @override
  State<PopIn> createState() => _PopInState();
}

class _PopInState extends State<PopIn> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;
  late final Animation<double> _scale;
  bool _played = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: kMotionDialogIn);
    final curved = CurvedAnimation(parent: _controller, curve: kMotionEnter);
    _opacity = curved;
    _scale = Tween<double>(begin: 0.94, end: 1.0).animate(curved);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 进场只在首次挂载播放一次；reduced-motion 时直接跳到终态
    if (_played) return;
    _played = true;
    if (motionEnabled(context)) {
      _controller.forward();
    } else {
      _controller.value = 1.0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _opacity,
      child: ScaleTransition(scale: _scale, child: widget.child),
    );
  }
}