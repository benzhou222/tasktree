# TaskTree 🌳

一个用 Flutter 编写的全平台**个人项目管理**应用：以树状结构组织项目，支持无限嵌套子任务，父任务进度自动按子任务汇总。

## 功能特性

- **多项目管理**：首页列出所有项目，显示整体进度条和任务统计
- **树状任务结构**：任务可无限嵌套，支持展开/折叠、全部展开/折叠
- **子项进度自动汇总**：
  - 叶子任务：按状态推导（待办 0% / 进行中 50% / 已完成 100%），也可手动设置进度
  - 父任务：进度 = 所有子任务进度的平均值，自动向上逐层汇总
- **状态一键切换**：叶子任务点击状态图标在 待办 → 进行中 → 已完成 之间循环；父任务（有子任务）的标示由所有子任务的汇总进度自动决定（0% 待办 / >0% 进行中 / 100% 完成），子树状态请用行菜单操作
- **视图切换**：项目页顶栏按钮可在 列表视图（缩进平铺）与 树状视图（│ ├ └ 层级连接线）之间切换，选择自动保存
- **整棵子树操作**：一键标记子树完成 / 重新打开
- **截止日期**：逾期任务红色警示
- **搜索过滤**：按标题/备注搜索，自动展开匹配任务的祖先链
- **同级排序**：任务可上移/下移（行内「更多操作」菜单）；也可长按拖动排序
- **拖拽调整结构**（统一入口）：落在目标行上 1/4 → 插到其前面成为同级；中 1/2 → 成为其子任务；下 1/4 → 插到其后面成为同级。拖动时实时指示落点结果（插入线 = 同级插入，整行高亮 = 成为子任务）；放入自己的子树会被自动拒绝
- **复制粘贴**：「复制任务」把任务连同整棵子树复制到应用内剪贴板（可跨项目使用，重启后清空）；剪贴板非空时，各任务行菜单提供「粘贴为子任务」/「粘贴到此任务之后」，每次粘贴都是 id 全新的独立副本，可多次粘贴
- **本地存储，自动保存**：数据只保存在本机，不上传任何服务器
- **浅色/深色主题**：首页右上角 🎨 可切换 跟随系统 / 浅色 / 深色，选择自动保存，Material 3

## 数据存储位置

| 平台 | 位置 |
|---|---|
| Windows | `%APPDATA%\dev.pi\tasktree\tasktree_data.json` |
| macOS / Linux | 应用支持目录下的 `tasktree_data.json` |
| Android / iOS | 应用私有目录 |
| Web | 浏览器 localStorage |

数据是纯 JSON，可随时手动备份。应用内「ⓘ」按钮可查看当前数据文件路径。

若数据文件损坏，应用会自动把它备份为 `tasktree_data.corrupt-…` 文件并在界面提示，然后以空数据启动（绝不静默覆盖原文件）；保存采用「先写临时文件再改名」的原子写入，崩溃不会截断数据。

## 运行与构建

前提：安装 [Flutter SDK](https://docs.flutter.dev/get-started/install)（3.38+）。

```bash
cd tasktree
flutter pub get
```

### 开发调试

```bash
flutter run                  # 连接的设备/模拟器
flutter run -d windows       # Windows 桌面
flutter run -d chrome        # 浏览器
flutter run -d macos         # macOS（需 Xcode）
```

### 发布构建

```bash
flutter build windows        # Windows 安装包（需 VS C++ 工具链）
flutter build macos          # macOS .app（需 Xcode）
flutter build linux          # Linux（需 clang/ninja/gtk）
flutter build apk            # Android
flutter build ipa            # iOS（需 macOS + Xcode + 开发者账号）
flutter build web            # Web（产物在 build/web）
```

> iOS 构建必须在 macOS 上进行；其余平台可在各自系统上原生构建，也可交叉编译（如 Windows 上构建 Android/Web）。

## 项目结构

```
lib/
├── main.dart              # 入口 + 主题 + 页面切换
├── models.dart            # 数据模型：TaskNode / Project / AppData + 进度汇总逻辑
├── storage.dart           # 本地持久化（文件 / Web localStorage）
├── app_state.dart         # 全局状态：增删改查、复制粘贴、展开、过滤、自动保存
└── screens/
    ├── home_screen.dart       # 项目列表首页
    ├── project_screen.dart    # 项目视图（搜索、概览、列表/树状行渲染）
    ├── task_tile.dart         # 任务节点行组件（拖拽排序/嵌套 + 落点区域指示）
    └── task_editor.dart       # 新建/编辑任务对话框
test/
├── models_test.dart           # 进度汇总、序列化、状态操作单元测试
├── storage_test.dart          # 持久化测试：往返、损坏备份、原子写入
├── project_screen_test.dart   # 导航、拖拽、菜单的部件测试
├── measure_test.dart          # 「新任务」入口与任务行逐列对齐的断言测试
└── widget_test.dart           # 首页渲染测试
```

## 进度计算规则

```
叶子任务进度 = 手动进度（若设置且未完成）
             否则 待办=0% / 进行中=50% / 已完成=100%

父任务进度   = mean(所有子任务进度)     ← 逐层自动向上汇总
项目进度     = mean(所有根任务进度)
```

## 已知限制

- 搜索过滤激活时，列表会强制展开所有匹配分支；此时拖拽的落点行可能是被过滤隐藏的中间节点，落点判定可能不符合直觉。建议先清空搜索再拖拽调整结构。

## 后续可扩展方向

- 任务标签、多项目视图
- 数据导入/导出、云同步（WebDAV 等）
- 甘特图视图

## 许可证

MIT
