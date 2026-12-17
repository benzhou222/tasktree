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
      if (!await file.exists()) return AppData.empty();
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

  /// 原子写入：先写临时文件再改名覆盖，避免写入过程中崩溃导致目标文件截断损坏。
  Future<void> save(AppData data) async {
    final json = jsonEncode(data.toJson());
    if (kIsWeb) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_webKey, json);
      return;
    }
    final file = await dataFile();
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(json, flush: true);
    // Windows 上 rename 不能覆盖已存在的文件，先删旧文件再改名
    if (await file.exists()) await file.delete();
    await tmp.rename(file.path);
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