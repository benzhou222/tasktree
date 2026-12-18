import 'package:flutter/material.dart';

import 'app_state.dart';

/// 确认对话框的退场动画时长（DialogRoute 默认 150ms 淡出）。
///
/// 删除确认点「删除」后，showDialog 的 Future 会立即完成（退场动画仍在
/// 播放）。若立刻改数据，「对话框淡出 + 列表内容突变 + SnackBar 进场」
/// 会同帧叠加，造成画面闪动；删除操作应等待此时长后再执行。
const Duration kDialogExitDuration = Duration(milliseconds: 150);

/// 删除反馈 SnackBar：显示删除消息 + 5 秒「撤销」动作。
///
/// 撤销调用 [AppState.performUndo] 恢复删除前的快照；
/// 超过时限后 SnackBar 自动消失，快照仍保留到下一次删除（单层撤销）。
///
/// 注意：Flutter 对带 action 的 SnackBar 默认 `persist: true`（计时器
/// 到期也不消失，只能点 action/关闭图标）。本应用语义是「5 秒撤销窗口」，
/// 故显式 `persist: false` 让自动消失生效。
void showUndoSnackBar(
  BuildContext context,
  AppState state,
  String message,
) {
  final messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      content: Text(message),
      duration: const Duration(seconds: 5),
      persist: false,
      action: SnackBarAction(label: '撤销', onPressed: state.performUndo),
    ),
  );
}