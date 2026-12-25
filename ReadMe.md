# 夜海音乐（Night Sea）

夜海音乐是一款面向 HarmonyOS 的本地音乐播放器，使用 ArkTS / ArkUI（Stage 模型、状态管理 V2）与 C++ 原生模块实现。它在本地曲库基础上提供云端同步、NAS（WebDAV / SMB / DLNA）接入、歌词、响度归一化、桌面卡片，以及针对手机、平板与折叠屏的布局与交互适配。

| 项目 | 说明 |
| --- | --- |
| 应用名 | 夜海音乐（Night Sea） |
| 包名 | `com.mkdir800.nightsea` |
| 版本 | `1.5.4`（versionCode `1000025`） |
| 平台 | HarmonyOS Stage 模型，`targetSdkVersion` / `compatibleSdkVersion` 均为 `26.0.0` |
| 设备类型 | `phone`、`tablet` |
| 语言 | 简体中文、English |
| 模块 | 单 HAP 模块 `entry`（含 EntryAbility、桌面卡片 FormAbility、备份 BackupAbility） |

## 功能特性

### 本地曲库与文件导入

- 导入本地音频文件、接收系统分享，支持 `mp3`、`flac`、`m4a`、`aac`、`wav`、`ogg`、`opus` 等常见格式。
- 音乐文件夹添加与手动/自动同步，持久化文件夹访问权限，支持缺失文件策略、内容指纹去重与增量刷新。
- 标签与封面解析（ID3 / FLAC / Ogg 等），轨道编号、时长、采样率、声道等元数据展示。
- 按歌曲、歌手、专辑、文件夹、歌单浏览，支持列表/网格布局、搜索、排序、来源筛选（全部 / 本地 / 云端）与字母索引。
- 收藏、屏蔽名单、歌单创建/重命名/删除/排序与批量管理；支持分享、导出与批量删除等操作。
- 中英文文案与无障碍描述：所有界面文案使用中英双语资源，交互控件提供读屏标签。

### 播放、队列与歌词

- 后台音频播放（`KEEP_BACKGROUND_RUNNING`）、通知栏媒体控制与音频焦点/中断处理。
- 四种播放模式：顺序播放、单曲循环、列表循环、随机播放。
- 播放列表（队列）管理：当前曲目定位、单行移除、清空二次确认、加入歌单入口；右下角悬浮按钮随智感握姿/惯用手在左右侧停靠并带边缘滑出/滑入动画。
- 播放速度：0.5x–2.0x 七档吸附，播放页底部倍速竖滑条。
- 播放页与歌词页：封面推拉转场、手势切页、下滑收起、迷你播放器（宽屏播放 5 秒后显示当前歌词及翻译/罗马音，暂停/滑动切回歌名歌手）。
- 歌词：本地 `.lrc` 文件导入/关联与外部文件打开、网易云/QQ/LRCLIB 在线歌词检索、歌词来源选择与云端歌词同步、桌面歌词。
- 音量自动增益（响度归一化）：基于 EBU R128 的原生响度分析与样本峰值，单开关自动增益（目标 `-14 LUFS`），支持设置页批量校准「校准歌曲」及跨设备响度同步。

### 云同步与云端音频

- 基于系统端云能力（`cloudStructuredDataSyncEnabled`、`cloudFileSyncEnabled`）同步歌曲元数据、文件索引、封面、歌词、歌单、屏蔽状态、播放统计与响度数据。
- 账号登录/退出与同步状态展示；云端冲突处理、失败重试与同步进度呈现。
- 云端音频管理：上传/下载/删除云端音频、仅 Wi-Fi 上传、导入后自动上传、云端曲目信息页展示等。

### NAS（WebDAV / SMB / DLNA）

- **WebDAV**：HTTP/HTTPS + Basic Auth，目录浏览、在线播放、下载导入、上传，支持自签名证书开关。
- **SMB**：内置 `libsmb2` 原生库，支持 SMB2/3、访客/账号认证、在线播放、在线元数据/封面、下载导入、上传；支持 mDNS 与同网段 445 探测发现。
- **DLNA**：只读媒体服务器发现（SSDP）与浏览、在线播放、下载导入。
- 连接管理（新增/编辑/删除，密码保存在 Asset Store Kit）、协议发现与排序、在线队列与下载导入去重。

### 桌面卡片与系统集成

- 桌面卡片：正在播放、宽幅播放、紧凑播放、播放控制。
- 支持应用接续（Continuation）、系统备份（BackupAbility）、分屏与悬浮窗窗口模式。
- 系统通知权限引导与设置跳转；桌面歌词能力检测与开关。

### 设置与界面

- 设置页按「同步 / 播放 / 通知 / 交互 / 存储」分组；宽屏（Sheet 宽度 ≥ 840vp）自动使用左右双栏布局。
- 交互设置：曲库布局（列表/网格）、智感握姿（自动 / 左手 / 右手；不支持自动时显示为「惯用手」手动左/右手）。
- 所有半模态统一固定底色 `#232323` 并关闭系统材质透底；卡片、按钮等内部控件在支持设备上使用 API 26 系统沉浸光感材质，不支持或关闭光感时自动回退自绘玻璃效果。
- 深色视觉体系：主色 `#256A3C`、警示色 `#D22630`、统一设计令牌集中在 `common/Theme.ets`。

## 技术架构

```
┌─────────────────────────────────────────────────────────────┐
│ pages / components（ArkUI V2：@ComponentV2、@ObservedV2）    │
│  Index（曲库 / 播放页 / 歌词页 / bindSheet 半模态）           │
├─────────────────────────────────────────────────────────────┤
│ viewmodel（PlayerViewModel、IndexAssembly、各控制器、        │
│            GripState 智感握姿、播放/导入/同步状态机）          │
├─────────────────────────────────────────────────────────────┤
│ service（audio、storage/RDB、cloud、nas、smb、dlna、         │
│          fingerprint、通知、后台任务等）                      │
├─────────────────────────────────────────────────────────────┤
│ common（无状态纯规则与工具、Theme、常量、多语言）              │
├─────────────────────────────────────────────────────────────┤
│ C++ / NAPI（libnightsea_loudness.so、libnightsea_smb.so）    │
└─────────────────────────────────────────────────────────────┘
```

- **UI 层**：`pages/Index.ets` 统一承载曲库、播放页、歌词页与全部 `bindSheet` 半模态（`pages/index/sheets/`）；设置页位于 `pages/SettingsPage.ets` 与 `pages/settings/`。
- **状态层**：`PlayerViewModel` 为播放与曲库核心，`IndexAssembly` 装配页面依赖；握姿状态由 `viewmodel/GripState.ets` 单例统一下发（自动跟随 `holdingHandChanged` 或手动左/右手）。
- **服务层**：音频播放与响度、RDB 存储与迁移、端云同步、NAS 客户端（WebDAV/SMB/DLNA）、封面/歌词在线检索、通知与后台任务。
- **纯规则层**：`common/` 下为无状态函数与常量，业务判断优先抽为纯函数并通过 Hypium 单测覆盖（`entry/src/test/`，总入口 `List.test.ets`）。
- **数据持久化**：`NightSeaDatabase.ets` + `SchemaSql.ets` / `SchemaVersion.ets` / `SchemaMigration.ets`（RDB，端云同步表由 `CloudTableRegistry` 管理）；偏好设置走 `PreferenceAccess`；NAS 密码走 Asset Store Kit。
- **原生模块**（`entry/src/main/cpp/`，CMake 构建）：
  - `libnightsea_loudness.so`：裁剪版 `libebur128` 的 EBU R128 综合响度与样本峰值计算。
  - `libnightsea_smb.so`：vendored `libsmb2` + NAPI 封装，提供 SMB 连接、列目录、分块读写、改名、删除等接口，支持 `arm64-v8a` 与 `x86_64`。
- **主题与材质**：`common/Theme.ets` 统一色值/尺寸/动效令牌；`common/Immersive.ets` 封装 API 26 `ImmersiveMaterial` 的顶部控件、图标按钮与卡片材质，并处理低版本/光感关闭时的回退。

## 目录结构

```
NightSea/
├── AppScope/                    应用级配置（包名、版本、图标、应用名）
├── entry/                       主模块（phone / tablet）
│   ├── src/main/
│   │   ├── ets/
│   │   │   ├── entryability/    EntryAbility（窗口、方向、主题、接续）
│   │   │   ├── entryformability/桌面卡片 FormAbility
│   │   │   ├── entrybackupability/ 备份 BackupAbility
│   │   │   ├── pages/           Index、PlayerPage、LyricsPage、SettingsPage 及子视图
│   │   │   ├── viewmodel/       PlayerViewModel、GripState、播放/同步控制器
│   │   │   ├── service/         audio、cloud、nas、smb、dlna、storage 等服务
│   │   │   ├── components/      通用 UI 组件（GlassCard、TapButton、SheetHeader 等）
│   │   │   ├── common/          纯规则、工具、主题、常量、多语言辅助
│   │   │   ├── model/           数据模型（Song、Playlist、NasConnection 等）
│   │   │   └── widget/          桌面卡片
│   │   ├── cpp/                 原生 C++ / NAPI（libebur128 响度、libsmb2 SMB）
│   │   └── resources/           中英文资源（base / en_US）
│   └── src/test/                Hypium 单元测试（List.test.ets 为入口）
├── docs/                        专题设计、案例与审计文档
├── refactor/                    架构规则、刷新矩阵、失效映射等内部文档
├── scripts/                     静态门禁与检查脚本
├── build-profile.json5          产品、SDK 与签名配置
├── oh-package.json5             工程依赖
└── hvigorfile.ts / hvigor/      构建脚本
```

## 权限说明

`entry/src/main/module.json5` 声明的权限：

| 权限 | 用途 |
| --- | --- |
| `ohos.permission.KEEP_BACKGROUND_RUNNING` | 离开应用后继续播放音频、后台数据传输 |
| `ohos.permission.INTERNET` | 在线歌词/封面检索、云同步、NAS 访问 |
| `ohos.permission.FILE_ACCESS_PERSIST` | 持久化用户选择的音乐文件夹访问权限，便于同步 |
| `ohos.permission.GET_NETWORK_INFO` | 读取网络状态（如仅 Wi-Fi 上传/下载） |
| `ohos.permission.DETECT_GESTURE` | 智感握姿（支持设备上自动检测握持手） |

> RDB 端云同步（DISTRIBUTED_CLOUD）不需要 `ohos.permission.DISTRIBUTED_DATASYNC`，工程按设计不声明该权限。

## 开发与运行

### 环境要求

- DevEco Studio（支持 API 26 / SDK `26.0.0` 的版本）与对应 HarmonyOS SDK、设备/模拟器（API 26）。
- Node.js（`scripts/` 下检查脚本使用）。
- PowerShell 7（`pwsh`，运行 `scripts/gate.ps1`）。
- `devecocli` 命令行工具（可选，用于命令行构建/运行及 `gate.ps1` 中的 lint/arkts/build）。
- 签名：`build-profile.json5` 中保存本机调试/发布签名配置；在其他机器上首次构建前，请在 DevEco Studio 中重新配置签名（File > Project Structure > Signing Configs）或替换为自己的签名材料。

### 构建与运行（DevEco Studio）

1. 使用 DevEco Studio 打开工程根目录，等待 Hvigor 同步完成。
2. 配置签名并连接 HarmonyOS 设备或启动模拟器。
3. 选择 `entry` 模块运行；首次构建会同时编译 C++ 原生库（`libnightsea_loudness.so`、`libnightsea_smb.so`）。

### 命令行（devecocli）

```powershell
# 增量构建
devecocli build

# 安装并启动到已连接设备（也可省略 --device，单设备时自动选择）
devecocli run --skip-build --device <设备ID>

# 对指定 ArkTS 文件做静态检查
devecocli check arkts entry/src/main/ets/pages/Index.ets
```

### 本地门禁

`scripts/gate.ps1` 提供两档检查（默认增量，不执行 `clean`）：

```powershell
# 快速门禁：lint（增量）+ check arkts + 编码/失效/表结构/静默 catch/V1-V2 检查
pwsh -NoProfile -ExecutionPolicy Bypass -File scripts/gate.ps1

# 完整门禁：lint + 增量 build + 上述静态检查
pwsh -NoProfile -ExecutionPolicy Bypass -File scripts/gate.ps1 -Full
```

> 请直接运行脚本，不要用 PowerShell 管道或重定向包裹：`hvigor` / `devecocli` 后台进程可能继承输出句柄，导致命令等待 EOF 而挂起。

### 单元测试

测试代码位于 `entry/src/test/`，使用 Hypium 编写，并在 `List.test.ets` 注册；纯规则/工具函数必须配有单测。

```powershell
$env:DEVECO_SDK_HOME = 'C:\Program Files\Huawei\DevEco Studio\sdk'
& 'C:\Program Files\Huawei\DevEco Studio\tools\hvigor\bin\hvigorw.bat' `
  --mode module -p module=entry@default -p product=default -p buildMode=debug test
```

也可在 DevEco Studio 中使用 Test Runner 运行。结果以生成的 `test_result.txt` 中 `Failure` / `Error` 均为 0 为准（不要仅看退出码）。

### 编码约定

- ArkTS 严格模式：禁止 `any` / `unknown`、`as` 类型断言、对象字面量作类型、动态属性访问与 `var`；状态管理统一使用 V2（`@ComponentV2` / `@ObservedV2` / `@Trace` / `@Monitor`），不混用 V1。
- 业务规则优先写成无状态纯函数并补 Hypium 单测；UI 仅做必要冒烟/人工验收。
- 文案使用 `$r('app.string.xxx')`，中英资源（`base`、`en_US`）同步维护；新增页面需在 `main_pages.json` / 路由表中注册。
- 修改后先运行 `devecocli check arkts <文件>`，提交前运行完整门禁；纯 UI/文案/布局改动可跳过全量单测。
- 详细规范见 [refactor/ARCHITECTURE-RULES.md](refactor/ARCHITECTURE-RULES.md)，迭代记录与问题经验见 `.ai/state.md`、`.ai/lessons.md`。

## 文档索引

- [docs/nas-import.md](docs/nas-import.md)：NAS（WebDAV / SMB / DLNA）连接管理、播放与上传架构。
- [docs/song-layout-metrics.md](docs/song-layout-metrics.md)：歌曲列表/卡片布局尺寸约定。
- [docs/system-picker-list-blank-case.md](docs/system-picker-list-blank-case.md)：系统选择器返回后列表空白问题记录与回退方案。
- [docs/performance-redundancy-audit.md](docs/performance-redundancy-audit.md)、[docs/god-object-audit.md](docs/god-object-audit.md)、[docs/legacy-naming-audit.md](docs/legacy-naming-audit.md)：性能、巨型对象与命名迁移审计。
- [refactor/ARCHITECTURE-RULES.md](refactor/ARCHITECTURE-RULES.md)：失效层架构规则（V2）。
- [refactor/REFRESH-MATRIX.md](refactor/REFRESH-MATRIX.md)、[refactor/INVALIDATION-MAP.md](refactor/INVALIDATION-MAP.md)、[refactor/BUG-AUDIT.md](refactor/BUG-AUDIT.md)：刷新矩阵、失效映射与缺陷审计。

## 已知限制

- NAS 协议中 FTP、SFTP、NFS 不在支持范围；DLNA 仅支持只读（浏览、在线播放、下载导入）。
- SMB 原生库仅提供 `arm64-v8a`（真机）与 `x86_64`（模拟器）ABI。
- 沉浸光感材质需要系统支持并开启（API 26 `ImmersiveMaterial`），否则自动回退为自绘玻璃。
- 智感握姿自动模式依赖设备 `MultimodalAwareness.Motion` 能力；不支持时可在「设置 > 交互」中手动选择惯用手（左手/右手）。
- 云同步、在线歌词/封面与 NAS 功能需要网络及对应账号/服务端。

## 第三方组件

- `entry/src/main/cpp/libsmb2/`：libsmb2（LGPL，许可文件见该目录）。
- `entry/src/main/cpp/libebur128/`：裁剪后的 libebur128 实现，来源与许可文件见该目录。
