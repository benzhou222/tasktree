import 'package:flutter/material.dart';

import 'app_state.dart';

/// 删除反馈 SnackBar：显示删除消息 + 5 秒「撤销」动作。
///
/// 撤销调用 [AppState.performUndo] 恢复删除前的快照；
/// 超过时限后 SnackBar 自动消失，快照仍保留到下一次删除（单层撤销）。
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
      action: SnackBarAction(label: '撤销', onPressed: state.performUndo),
    ),
  );
}