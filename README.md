# 作品进度（progress_manager）

一款轻量、纯本地的 **Android 作品进度管理应用**（Flutter 实现），用于手动记录**剧集、番剧、小说、游戏**等任何需要追踪进度的内容——无网络、无账号、无广告，数据完全保存在本地并支持导出/导入 Word 日志备份。

## 设计原则

1. **手动**：不接任何媒体数据库，一切自己填。
2. **本地**：数据只有两个 JSON 文件，存在应用私有目录，无网络、无账号。
3. **通用**：一条记录只有「标题 / 当前 / 总共 / 状态」四个业务字段——
   "单位"由你自己解释（集、章、关卡、话都行）。
4. **顺序稳定**：列表顺序只被「新建 / 状态变更 / 手动拖动」三种事件改变，
   编辑内容和 ±1 永远不动顺序（详见下面「排序规则」）。
5. **一切皆有日志**：每个操作都追加一条带时间戳的隐藏日志，
   可导出 Word，也可反过来用日志文件恢复全部数据。

## 功能一览

- 三个状态分组：进行中 / 搁置 / 已完成，每次启动默认显示「进行中」
- **进行中置顶与视觉区分**：卡片右上角一键置顶（编辑页亦可切换），置顶项固定排在顶部并以暖杏金色高亮区分；完成后自动取消置顶
- **防误触 `+1` 二次确认**：去掉卡片上的 `-` 按钮，点击 `+` 原地切换为高亮 `✓` 确认态，再次点击才生效（超时自动取消）；需要回退进度可点卡片在编辑页修改
- **完成作品轻提示**：作品标记完成时播放克制的圆环对勾勾勒动画与轻量完成卡片
- 搜索标题（搜索时自动禁用拖动，防止把子集写回打乱整组）
- 添加 / 编辑 / 删除（删除有确认框）
- **长按卡片拖动排序**（三个分组都支持，置顶区与普通区各自独立排序，顺序立刻落盘）
- **全品牌高刷新率适配**：自动申请当前分辨率下的最高刷新率（90Hz / 120Hz / 144Hz），适配荣耀、华为、小米、OPPO/一加、vivo、三星、Pixel 等机型
- 隐藏日志页（右上角 ⋮ → 日志）：查看全部操作、**导出** Word、**导入** Word
  （导入前弹覆盖确认，操作日志本身不受影响、只追加一条导入记录）
- 应用图标：像素画风格，由 `tool/make_icon.ps1` 从源图生成

## 目录结构

```
progress_manager/
├─ README.md               本文件
├─ pubspec.yaml            依赖（flutter/material、file_selector、path_provider、archive）
├─ zuopinjindu2.ico        图标源图（32×32 像素画，手绘）
├─ icon_preview.png        图标预览（make_icon.ps1 生成，可随时删）
├─ tool/
│  └─ make_icon.ps1        图标生成脚本（预览 / 写入 res，见「图标」一节）
├─ lib/
│  ├─ main.dart            入口与主题
│  ├─ home_page.dart       主页：筛选 chip、搜索、列表卡片、增删改、±1、拖动排序
│  ├─ edit_page.dart       添加/编辑对话框（返回保存后的 WorkItem）
│  ├─ log_page.dart        日志页：导出/导入按钮、覆盖确认框
│  ├─ log_store.dart       日志存储：追加写 logs.json，永远保留全部历史
│  ├─ log_import.dart      导入核心：把日志行按时间回放，重建作品列表
│  ├─ storage.dart         作品存储：读写 works.json
│  ├─ order.dart           拖动排序落盘：applyReorder / writeSortKeys（纯函数，好测）
│  ├─ docx_export.dart     手工构造 docx（zip + document.xml），导出用
│  ├─ docx_reader.dart     解析 docx 文本（只认 document.xml 的 <w:t>），导入用
│  ├─ native_saver.dart    MethodChannel：调系统"另存为"面板选保存位置
│  └─ models/
│     ├─ work_item.dart    数据模型（含排序键 sortKey）
│     └─ log_entry.dart    日志条目 {time, message}
├─ test/
│  ├─ work_item_test.dart  模型 + 日志条目 + docx 导出
│  ├─ log_import_test.dart 日志回放 + docx 互通
│  └─ order_test.dart      拖动排序落盘
└─ android/                原生壳（MainActivity.kt 里有保存文件的 MethodChannel）
```

## 数据格式

### works.json（作品数据）

```json
[
  {
    "id": "…",
    "title": "某剧",
    "current": 12,
    "total": 48,
    "status": "inProgress",        // inProgress | paused | finished
    "createdAt": "2026-09-01T10:00:00.000",
    "updatedAt": "2026-09-05T08:30:00.000",
    "sortKey": 1788276000000        // 排序键，见「排序规则」
  }
]
```

兼容迁移（都在 `WorkItem.fromJson`）：

| 缺字段 | 回落为 | 效果 |
| --- | --- | --- |
| 没有 `createdAt` | `updatedAt` | 与旧版一致 |
| 没有 `sortKey` | `createdAt`（再旧则 `updatedAt`） | 等价旧版"创建时间倒序"，升级后顺序不变 |
| `unit` / `note` 等历史字段 | 直接忽略 | |

### logs.json 与日志行格式

每条日志 = `{ "time": ISO时间, "message": "消息" }`；导出 docx 后每段一行：

```
yyyy-MM-dd HH:mm:ss  消息
```

消息类型（`log_import.dart` 按此回放，**改动这些文案必须同步改导入正则**）：

| 消息 | 回放动作 |
| --- | --- |
| `创建了《标题》12 / 48（状态 搁置）` | 新增条目（状态后缀仅非默认时有） |
| `在《标题》上标记了进度 13 / 48，状态变为已完成` | 改进度；有状态后缀则改状态并置顶新组 |
| `编辑了《标题》：标题「旧」→「新」，当前 1 → 2，总共 0 → 48，状态 搁置 → 进行中` | 按差异逐项应用；状态变了则置顶新组 |
| `调整了《标题》的顺序：第 3 位（状态 进行中）` | 移到该状态组第 3 位并重写整组 sortKey |
| `删除了《标题》（当时 12 / 48）` | 删除 |
| `查看了《标题》（无改动）` | 不处理 |
| `从 xx.docx 导入了 5 个作品（覆盖了原有 3 条记录）` | 不处理 |

导出文件名：`savepoint_yyyyMMdd_HHmmss.docx`（正文标题为
`作品进度日志（导出于 …）`）。导入时先解析全部行回放成列表，弹覆盖确认，
确认后整体替换数据并记一条导入日志。

## 排序规则（sortKey，领域规则）

`WorkItem.sortKey` 是**组内**排序键：只在**同一状态分组**内比较，数值越大越靠前。
四种事件的行为（`home_page.dart` 写入、`order.dart` 提供纯函数）：

1. **新建** → sortKey = 创建时间 ⇒ 新的在组顶；
2. **状态变更**（编辑改状态、±1 到顶自动完成、回退自动恢复）→ sortKey = 变更时间
   ⇒ 跳到新分组顶部；
3. **手动拖动** → 该组按新顺序重写：`base, base-1, base-2, …`（base = 当前毫秒）
   ⇒ 严格递减且一定大于组内历史值；
4. **编辑内容 / ±1 进度（状态没变）** → 不碰 sortKey ⇒ 顺序绝不跳动。

日志回放（导入）对以上三种事件做同样的事，所以导出→导入后顺序能还原。
跨分组永远不比较 sortKey，因此不同组的数值互相干扰不了。

## 构建

本机环境（已就绪，不要动）：

- Flutter 3.29.3 — `D:\_workspace\flutterSDK\flutter`
- Android SDK 35 — `D:\_Apps\androidSDK`
- JDK = Android Studio 自带 JBR 21

```powershell
cd D:\_workspace3\opencode2\progress_manager

flutter pub get
flutter analyze          # 必须 0 issue
flutter test             # 全量单元测试

flutter build apk --debug    # build\app\outputs\flutter-apk\app-debug.apk
flutter build apk --release  # build\app\outputs\flutter-apk\app-release.apk（约 20MB）
```

已知坑：

- **Gradle 下载走代理**：Java 不读 Windows 系统代理，代理写在
  `~/.gradle/gradle.properties`（systemProp.http(s).proxy…）。
- **NDK 27 版本警告可以忽略**：修它要联网下载 NDK，本机策略是不装。
- PowerShell 终端中文乱码时先 `[Console]::OutputEncoding = [System.Text.Encoding]::UTF8`
  （文件本身都是 UTF-8）。

## 图标

像素画源图：项目根目录 `zuopinjindu2.ico`（32×32 单张图）。
生成脚本 `tool/make_icon.ps1`：

```powershell
# 只出预览 icon_preview.png（先看效果，不动 res）
powershell -ExecutionPolicy Bypass -File tool\make_icon.ps1

# 确认后写入 android res 全套
powershell -ExecutionPolicy Bypass -File tool\make_icon.ps1 -apply
```

生成规则：

- **最近邻整数倍放大**（源图 32px → 各密度取最接近规范的整数倍），绝不模糊；
- **不切圆角**（`-radiusRatio 0`，现行默认）：Android 8+ 走自适应图标，
  系统遮罩会自动裁形；想要像素风圆角加 `-radiusRatio 0.25`
  （半径按源图 32px 网格计算，放大后是阶梯状）；
- 普通图标 + `ic_launcher_round.png` 各 5 档密度（mdpi~xxxhdpi）；
- Android 8+ 自适应图标：`mipmap-anydpi-v26/ic_launcher.xml`，前景画面占
  108dp 画布中央 72dp 安全区，背景色自动取源图左缘颜色
  （`values/ic_launcher_background.xml`）。

脚本注意（PowerShell 5.1 的坑，都在脚本里踩过）：

- 方法参数里不能直接写 `$a[$i, $j]`（解析报错），必须先取出变量；
- 含中文的 `.ps1` 要存成 **UTF-8 带 BOM**，否则按 GBK 读会解析错乱；
- 函数里用 `Write-Output` 会把内容混进返回值，诊断输出要用 `[Console]::WriteLine`。

改完图标后 `flutter build apk` 重新打包才生效。

## 测试

`flutter test` 覆盖：模型序列化与迁移、日志回放（含拖动/状态置顶）、
docx 导出与导入互通、拖动排序落盘的下标约定。
改排序或日志格式时，先补测试再改实现。
