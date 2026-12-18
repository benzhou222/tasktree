import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

/// 本地持久化：
/// - 桌面/移动端：应用支持目录下的 JSON 文件（可手动备份）
/// - Web：shared_preferences（底层为 localStorage/IndexedDB）
///
/// 健壮性设计：
/// - 损坏的数据文件先改名备份（.corrupt-…），绝不静默覆盖
/// - 保存为原子写入：先写 .tmp 临时文件，再改名覆盖目标文件
class StorageService {
  static const String _webKey = 'tasktree_data_v1';

  @visibleForTesting
  static const String fileName = 'tasktree_data.json';

  /// 最近一次 load 的错误信息（非 null = 数据可能已丢失，界面应提示用户）
  String? loadError;

  /// 数据文件（测试可覆写为临时目录）
  @visibleForTesting
  Future<File> dataFile() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}${Platform.pathSeparator}$fileName');
  }

  Future<AppData> load() async {
    try {
      if (kIsWeb) {
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getString(_webKey);
        if (raw == null || raw.isEmpty) return AppData.empty();
        try {
          return AppData.fromJson(jsonDecode(raw) as Map<String, dynamic>);
        } catch (e) {
          loadError = '本地数据损坏，已清除（$e）。请重新创建数据。';
          await prefs.remove(_webKey);
          return AppData.empty();
        }
      }
      final file = await dataFile();
      final bak = File('${file.path}.bak');
      if (!await file.exists()) {
        // 主文件缺失（可能是上次保存中途崩溃）：尝试从 .bak 恢复上一次保存
        if (await bak.exists()) {
          debugPrint('TaskTree: 主数据文件缺失，尝试从 .bak 恢复');
          try {
            await bak.rename(file.path);
          } catch (_) {}
        }
        if (!await file.exists()) return AppData.empty();
      }
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return AppData.empty();
      try {
        return AppData.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      } catch (e) {
        // 解析失败：把损坏文件改名备份，避免下一次保存把它覆盖掉
        loadError = '数据文件损坏（$e），原文件已备份为 .corrupt-… 后缀。';
        try {
          await file.rename(_backupPath(file));
        } catch (renameError) {
          debugPrint('TaskTree: 损坏文件备份失败: $renameError');
        }
        return AppData.empty();
      }
    } catch (e) {
      debugPrint('TaskTree: 读取数据失败: $e');
      loadError = '读取数据失败: $e';
      return AppData.empty();
    }
  }

  String _backupPath(File file) {
    final stamp = DateTime.now().toIso8601String().replaceAll(':', '-');
    return '${file.path}.corrupt-$stamp';
  }

  /// 保存队列：串行化写入，避免并发保存争用同一个 .tmp 文件
  Future<void> _saveQueue = Future<void>.value();

  Future<void> save(AppData data) {
    final run = _saveQueue.then(
      (_) => _saveToFile(data),
      onError: (_) => _saveToFile(data),
    );
    // 队列自身吞掉错误，保证后续保存不被上一次失败卡死
    _saveQueue = run.then(
      (_) {},
      onError: (_) {},
    );
    return run;
  }

  /// 原子写入：先写临时文件，再经 .bak 中转覆盖目标文件。
  ///
  /// Windows 上 rename 不能覆盖已存在文件，若直接 delete+rename，
  /// 两步之间会留下"目标文件不存在"的丢失窗口。现在先把旧文件改名为
  /// .bak 再写入新文件：
  /// - rename 失败 → 用 .bak 恢复原路径，数据不丢；
  /// - 进程中途崩溃 → 下次 [load] 发现主文件缺失时从 .bak 恢复。
  Future<void> _saveToFile(AppData data) async {
    final json = jsonEncode(data.toJson());
    if (kIsWeb) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_webKey, json);
      return;
    }
    final file = await dataFile();
    final tmp = File('${file.path}.tmp');
    final bak = File('${file.path}.bak');
    await tmp.writeAsString(json, flush: true);
    try {
      if (await file.exists()) {
        if (await bak.exists()) await bak.delete();
        await file.rename(bak.path);
      }
      await tmp.rename(file.path);
    } catch (e) {
      // 改名失败：尽量用 .bak 恢复原路径，并清理临时文件
      if (!await file.exists() && await bak.exists()) {
        try {
          await bak.rename(file.path);
        } catch (_) {}
      }
      try {
        if (await tmp.exists()) await tmp.delete();
      } catch (_) {}
      rethrow;
    }
    try {
      if (await bak.exists()) await bak.delete();
    } catch (_) {}
  }

  /// 写入任意路径的文本文件（导出备份用）
  Future<void> writeTextFile(String path, String content) async {
    await File(path).writeAsString(content, flush: true);
  }

  /// 读取任意路径的文本文件（导入备份用）
  Future<String> readTextFile(String path) async {
    return File(path).readAsString();
  }

  /// 数据文件路径（用于在界面上提示用户备份位置）
  Future<String?> describeLocation() async {
    if (kIsWeb) return '浏览器本地存储';
    try {
      final file = await dataFile();
      return file.path;
    } catch (_) {
      return null;
    }
  }
}