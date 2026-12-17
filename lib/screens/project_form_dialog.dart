import 'package:flutter/material.dart';

import '../models.dart';

/// 项目新建/编辑表单对话框。
///
/// TextEditingController 由 State 持有并在 [State.dispose] 中释放——
/// dispose 发生在路由完全离开树之后；若在 showDialog 返回后立即 dispose，
/// 关闭动画期间的重建会踩到已释放的控制器，引发框架断言级联。
///
/// 保存返回 `({name, description})`；取消返回 null。
class ProjectFormDialog extends StatefulWidget {
  const ProjectFormDialog({super.key, this.existing});

  final Project? existing;

  @override
  State<ProjectFormDialog> createState() => _ProjectFormDialogState();
}

class _ProjectFormDialogState extends State<ProjectFormDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _descCtrl;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.existing?.name ?? '');
    _descCtrl = TextEditingController(
      text: widget.existing?.description ?? '',
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.existing == null ? '新建项目' : '编辑项目'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _nameCtrl,
            autofocus: true,
            decoration: const InputDecoration(labelText: '项目名称'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _descCtrl,
            decoration: const InputDecoration(labelText: '描述（可选）'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () {
            final name = _nameCtrl.text.trim();
            if (name.isEmpty) return;
            Navigator.pop(
              context,
              (name: name, description: _descCtrl.text.trim()),
            );
          },
          child: const Text('保存'),
        ),
      ],
    );
  }
}