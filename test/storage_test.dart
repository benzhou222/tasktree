import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tasktree/models.dart';
import 'package:tasktree/storage.dart';

/// 测试用存储：把数据文件重定向到临时目录（不触碰平台插件）
class _TempStorage extends StorageService {
  _TempStorage(this.dir);

  final Directory dir;

  @override
  Future<File> dataFile() async =>
      File('${dir.path}${Platform.pathSeparator}${StorageService.fileName}');
}

void main() {
  late Directory dir;
  late _TempStorage storage;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('tasktree_storage_test');
    storage = _TempStorage(dir);
  });

  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('save → load 往返一致', () async {
    final data = AppData(
      projects: [
        Project(name: 'P', roots: [TaskNode(title: 't', progress: 100)]),
      ],
    );
    await storage.save(data);
    final restored = await storage.load();
    expect(storage.loadError, isNull);
    expect(restored.projects.single.name, 'P');
    expect(restored.projects.single.roots.single.title, 't');
    expect(restored.projects.single.roots.single.status, TaskStatus.done);
  });

  test('损坏的数据文件备份为 .corrupt 且返回空数据', () async {
    final file = await storage.dataFile();
    await file.writeAsString('{ not valid json');

    final data = await storage.load();
    expect(data.projects, isEmpty);
    expect(storage.loadError, isNotNull);
    // 原文件已被改名备份，不再以原路径存在
    expect(await file.exists(), isFalse);
    final backups = dir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.contains('.corrupt'))
        .toList();
    expect(backups, hasLength(1));
  });

  test('保存后不残留 .tmp 临时文件', () async {
    await storage.save(AppData.empty());
    final tmps = dir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.tmp'))
        .toList();
    expect(tmps, isEmpty);
    expect(await (await storage.dataFile()).exists(), isTrue);
  });

  test('覆盖保存：新数据替换旧文件', () async {
    await storage.save(AppData(projects: [Project(name: '旧')]));
    await storage.save(AppData(projects: [Project(name: '新')]));
    final restored = await storage.load();
    expect(restored.projects.single.name, '新');
  });

  test('覆盖保存成功后不残留 .bak / .tmp', () async {
    await storage.save(AppData(projects: [Project(name: '旧')]));
    await storage.save(AppData(projects: [Project(name: '新')]));
    final leftovers = dir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.bak') || f.path.endsWith('.tmp'))
        .toList();
    expect(leftovers, isEmpty);
  });

  test('主文件缺失但存在 .bak 时，load 从 .bak 恢复（模拟保存中途崩溃）', () async {
    final file = await storage.dataFile();
    final bak = File('${file.path}.bak');
    await bak.writeAsString(
      jsonEncode(AppData(projects: [Project(name: '恢复')]).toJson()),
    );

    final data = await storage.load();
    expect(data.projects.single.name, '恢复');
    expect(storage.loadError, isNull);
    // .bak 已改回主路径
    expect(await file.exists(), isTrue);
    expect(await bak.exists(), isFalse);
  });
}