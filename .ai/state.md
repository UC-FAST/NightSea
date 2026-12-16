# NightSea 会话状态

> 2026-12-15：本文件保留最近约 350 行记录；更早的 2660 行历史（含原顶部「当前任务」区块）
> 已原样归档至 `.ai/archive/state-before-2026-12-15.md`，未删除内容。

## 当前状态摘要（2026-12-15 质量收口）

- 基线提交：`54b9bef chore: snapshot workspace before quality cleanup`；后续切片提交：`30a25a3`（基线记录）、`eaa2901`（注释乱码 + 编码门禁）、`af6dd64`（全量 lint 清零 + gate 补强）、`3516fc3`（列表空白复核文档）、`99480cb`（PlayerViewModel 2b）、`a56fa43`（Host 接口拆分）。
- 当前验证基线：`devecocli build` exit 0；`check lint --incremental` 0 error（既有 16 warning / 1 suggestion）；V1/V2 / 失效层 / 静默 catch / schema / encoding 门禁全过（416 files）；单测 544/544；`scripts/gate.ps1` exit 0。
- 系统选择器列表空白：2026-12-15 用户人工复测已不复现（`linearGradientBlur` 已在既有重构删除；`GridSurface`/`ListSurface` 的 `fadingEdge` 保留为待观察项），本次未改 UI 代码。
- 环境注意：PATH 上的 `devecocli` 为 1.3.4（支持 `check arkts`/`check lint`）；`%APPDATA%\npm\devecocli.cmd` 为 1.3.0-stable（无 `check arkts`）；`gate.ps1` 直接调用 `devecocli`，不要改用 APPDATA 路径。
- 下一轮可选：`IndexAssembly`（1189 行）/ `CloudSyncService`（1565 行）/ `PlayerViewModel`（2640 行）继续收窄；详见已更新的 `docs/god-object-audit.md`「2026-12 更新」。
- 2026-12-15 潜在缺陷修复：9 个独立提交（`43ef31d` → `22cad24`）修复播放切换旧流、文件夹同步排序持久化、共享封面版本、UI 异步生命周期、云音频并发、AudioService 停止竞态、NAS 元数据资源/陈旧写入、歌单待删队列、云同步变更丢失；验证：`scripts/gate.ps1` exit 0，单测 550/550（+6 新增），全量 lint Errors 0（Warnings 21 / Suggestions 6 基线）。详见文末「潜在缺陷修复」。
- 2026-12-15 中低优先级缺陷修复：4 个独立提交（`3312c6b` → `e32d753`）修复标签切换封面暂停定时器、云同步中止 stopCloudSync 竞态、另存为歌词搜索取消当前播放歌词、导入超时/会话复位残留；验证：`scripts/gate.ps1` exit 0，单测 552/552（+2 新增），全量 lint Errors 0（Warnings 21 / Suggestions 6 基线）。详见文末「中低优先级缺陷修复」。
- 2026-12-15 Pura X 模拟器验证（本地曲库 + WebDAV，自动 UI）：`scripts/gate.ps1` exit 0；本地播放/歌词/seek/重启、文件夹同步排序持久化与移除回落、NAS 浏览/元数据封面/在线播放/下载导入、歌词另存为隔离（并发检索实测）、快速切标签/销毁重建、设置与旋转生命周期均通过；无应用级 ERROR/CRASH。云同步/投播/多设备及超时类路径未验证（模拟器无法登录华为账号）；详见文末「模拟器验证（Pura X，本地 + WebDAV）」。
- 2026-12-16 修复 NAS 元数据行不即时回显（`2cb65d3`）：新增 `LibraryViewState.nasMetadataRevision`（@Trace）并在元数据应用成功后自增，经 `LibraryPageView`→`CategoryDetailView`→`SongEntryView` 参数驱动原地更新行的参数重新求值；Pura X 模拟器复验首进根目录与 Music 往返均无需下拉刷新即时显示标题/歌手/封面。验证：`scripts/gate.ps1` exit 0，单测 552/552。详见文末「修复：NAS 元数据行即时回显」。
- 2026-12-16 新增「上传到 NAS」功能（`f879f30`）：歌曲更多菜单单首上传 + 多选管理栏批量上传；`NasUploadSheet` 选择已保存 NAS 连接并浏览/新建目录（MKCOL），仅上传本地音频原文件，同名自动追加 ` (1)` 重命名；`WebDavClient.put/createDirectory`、`WebDavUploadRules/Service/Controller` 与中英文案。验证：`scripts/gate.ps1` exit 0，单测 558/558；Pura X 模拟器完成单首/批量/新建文件夹/自动重命名（同目录多条）/进度/取消/返回层级验证。详见文末「新增功能：上传到 NAS」。
- 2026-12-16 播放页/歌词页右上角“更多”菜单增加「上传到 NAS」（`4895df1`）：`PlayerTopBar`/`PlayerMenu` 增加 `canUploadNas`/回调，`IndexAssembly.currentSongNasUploadable()` 仅在存在 NAS 连接且当前为本地可上传歌曲时显示，`IndexSheetRouter.uploadPlayerMenuNasSong()` 带入当前歌曲打开现有 `NasUploadSheet`；按用户要求取消测试，仅执行 `scripts/gate.ps1`（check arkts/lint/build/encoding 等静态门禁 exit 0），未运行单测与模拟器验证。

---

## 修复：登录框返回手势与键盘一起退出（已完成，自动验证通过）

- `WebDavImportController` 新增 `@Trace authPromptEditing`；登录框用户名/密码输入框 `onFocus/onBlur` 同步焦点状态，打开/关闭登录框时复位。
- `Index` 的 `bindContentCover` 增加 `onWillDismiss`：
  - 输入框有焦点或 `keyboardHeight > 0` 时，返回手势只调用 `clearFocus()` 收键盘，保留登录框；
  - 键盘关闭后再次返回才 `cancelAuthPrompt()` 并 `action.dismiss()`。
- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（既有 warning/suggestion）。
- 待人工验收：键盘弹起时第一次返回只收键盘；第二次返回关闭登录框。

## 调整：登录框键盘避让过渡动画（已完成，自动验证通过）

- `WebDavLoginPrompt` 新增 `@Local keyboardOffset` 与 `@Monitor('keyboardHeight')`：
  键盘高度变化时用 `animateTo({ duration: 220, curve: Theme.EASE })` 把卡片位移从 0 平滑过渡到 `-keyboardHeight / 2`（键盘收起时反向回 0）。
- 根 Stack 不再用 `padding` 直接收缩，改为卡片 `.translate({ y: keyboardOffset })`，避免整块内容瞬间跳动。
- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（既有 warning/suggestion）。
- 待人工验收：键盘弹起/收起时登录卡片平滑上移/回落，过渡中不抢输入焦点。

## 调整：登录框遮罩淡入淡出（已完成，自动验证通过）

- `Index` 的 `bindContentCover` 增加 `modalTransition: ModalTransition.ALPHA`，取消默认的底部上滑/下滑转场，遮罩与卡片改为透明度渐变动画。
- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（既有 warning/suggestion）。
- 待人工验收：打开/关闭登录框时不再从屏幕下方飞入/飞出，只做淡入淡出。

## 修复：登录框遮罩不透明（已完成，自动验证通过）

- 全模态 `bindContentCover` 的窗口背景无法透出底层页面，`ModalTransition.ALPHA` 下遮罩呈不透明。
- 登录框改回页面内兄弟层（`Index` 根 Stack 中条件渲染，`zIndex(20)`），遮罩 `Theme.MASK_52` 直接叠在曲库页上，可透出底层内容。
- `WebDavLoginPrompt` 根节点/遮罩保持 `HitTestMode.Default`（子输入框可命中、遮挡底层兄弟），登录框带 `TransitionEffect.OPACITY` 220ms 淡入淡出。
- 返回手势改由 `Index.onBackPress` 两步处理：输入框有焦点或键盘高度 > 0 时先 `clearFocus()` 收键盘，再次返回关闭登录框。
- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（既有 warning/suggestion）。
- 待人工验收：遮罩半透明可见底层曲库；输入、键盘、第一次返回收键盘、第二次返回关闭、淡入淡出正常。

## 修复：曲库 Tab 长按拖拽排序失效（已完成，自动验证通过）

- 根因：`components/library/LibraryTabs.ets` 的 `ForEach` 条目生成器把 NAS/非 NAS 分支放在顶层 `if/else`，每轮根节点是 `IfElse` 而非单个 `ListItem`；`ForEach.onMove` 的拖拽管理器要求每个条目恰好一个 `ListItem` 根节点，导致拖拽未挂载。
- 修复：条目改为无条件一个 `ListItem`，模式判断移入 `ListItem` 内部（NAS 用 `Row` 包裹 `TabLabel`，其余直接 `TabLabel`）；`nasTabWidth` / `nasItemMargin` 驱动的收缩/展开与裁剪语义不变，`.onMove` 回调体未改。
- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（17 warning / 1 suggestion，均既有）。
- `node scripts/check-v1-v2.mjs --check`：347 文件，0 violation。
- 待人工验收：曲库顶栏长按标签可拖动换位；NAS 标签显隐时宽度/边距仍平滑收缩；点击切换与排序持久化无回归。

## 调整：NAS 标签页右下角徽标切换动画（已完成，自动验证通过）

- `CloudStateBadge` 增加可选 `overrideIconName` / `overrideAccessibilityText`：
  - override 非空时优先显示覆盖图标与文案，即使 `state === HIDDEN` 也保持可见；
  - `@Monitor('state', 'overrideIconName', 'overrideAccessibilityText')` 统一走既有 `playAppear`/`playDisappear` 状态机，图标变化时先缩小淡出再切换并回弹出现；
  - 无 override 时行为与原云徽标一致，其他标签页不受影响。
- `SongRow` / `SongCard`：移除 `NasBadge`/`DownloadBadge` 条件分支，单个 `CloudStateBadge` 通过 override 在 `externaldrive-3` 与 `download` 间切换。
- `CollectionRow` / `CollectionCard`：下载覆盖与云状态合并到单个 `CloudStateBadge`，通过 override 显示 download；下载结束恢复云状态/淡出。
- 删除已无引用的 `DownloadBadge.ets`、`NasBadge.ets`。
- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（17 warning / 1 suggestion，均既有）。
- V1/V2（345）、失效层（345）、静默 catch（92 marked）、schema（8 表 aligned）全部通过；单测 441 run / 0 failure / 0 error / 441 pass。
- 待人工验收：NAS 歌曲行/卡片来源 ↔ 下载徽标动画；NAS 连接行/卡片云状态 ↔ 下载徽标动画；其他标签页云徽标动画无回归。

## 调整：一级页面排序持久化（已完成，自动验证通过）

- 新增 `pages/index/LibrarySortStorage.ets`：
  - 歌单排序字段 `libraryPlaylistSortMode`（仅 0 名称/1 创建时间，非法归一为名称）与方向 `libraryPlaylistSortAscending`；
  - 分组页方向按 `LibraryView` 下标存 key `libraryGroupSortAsc:<mode>`，分别读取/保存专辑、歌手、文件夹、NAS 连接，默认均为升序。
- `LibraryViewState.groupSortAscending` 由单个共享布尔改为 `boolean[]`，四个一级分组页各自独立。
- `Index`：
  - 启动时在首次同步前加载歌单与分组排序状态；
  - `toggleGroupSort()` 只翻转当前标签方向并写回缓存；
  - `applyPlaylistSort()` 选择字段/翻转方向时同时写回缓存；
  - `headerSortAscending()`、分组缓存 key、NAS 连接分组（列表/空态/搜索/单连接自动进入）全部按对应 mode 取方向。
- `IndexListHost.getGroupSortAscending` 改为 `(mode: number) => boolean`，`IndexListPresenter.buildGroups(mode)` 按当前 mode 读取。
- 二级页继承一级页排序本轮未改（按用户要求先做一级持久化）。
- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（17 warning / 1 suggestion，均既有）。
- V1/V2（346）、失效层（346）、静默 catch（92 marked）、schema（8 表 aligned）全部通过；单测 441 run / 0 failure / 0 error / 441 pass。
- 待人工验收：歌单一级字段/方向重启保持；专辑/歌手/文件夹/NAS 连接各自方向独立且重启保持；NAS 连接列表方向只跟随 NAS 自己的状态。

## 调整：一级/二级切换排序图标翻转动画（已完成，自动验证通过）

- `PlayAllHeader` 移除 `sortScaleY` 与 `@Monitor('sortAscending')` 显式动画，改为：
  - 排序 `TapButton` 外包一层 `Row`，`Row.scale({ y: sortAscending ? -1 : 1 })` + `.animation({ duration: SORT_FLIP_ANIM_MS, curve: Theme.EASE })`；
  - 按下缩放仍由 `TapButton.scale(sortPressScale)` 独立承担，两个缩放互不干扰。
- 一级/二级切换导致 `sortAscending` 变化时由隐式动画平滑翻转；同方向切换不触发动画；点击排序仍翻转。
- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（既有 warning/suggestion）。
- 待人工验收：进入/返回二级页且排序方向变化时图标平滑翻转；按下缩放与点击排序无回归。

## 调整：二级菜单排序持久化（已完成，自动验证通过）

- 新增缓存 key：`libraryDetailSortMode:<mode>`、`libraryDetailSortAsc:<mode>`（下标对应 `LibraryView`）。
- `LibrarySortStorage.ets` 新增：
  - `loadDetailSortModes()` / `loadDetailSortAscending()`：默认 `-1` 继承、方向升序；
  - `saveDetailSort()`：按分类校验合法字段后写入缓存（歌单/文件夹/歌手允许标题/添加时间/最近播放/播放次数；专辑额外允许音轨号；NAS 允许远端顺序/添加时间/标题；非法值回退 `-1`）。
- `Index` 启动时加载 `detailSortModes` / `detailSortAscending`；`setDetailSort()` 写入缓存。
- NAS 保留原有逻辑：每次进入 NAS 仍由 `applyNasEntrySortMode()` 重置为远端顺序，首次进入方向升序；其他二级页（歌单/专辑/歌手/文件夹详情）排序跨重启恢复。
- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（17 warning / 1 suggestion，均既有）。
- V1/V2（346）、失效层（346）、静默 catch（92 marked）、schema（8 表 aligned）全部通过；单测 441 run / 0 failure / 0 error / 441 pass。
- 待人工验收：专辑/歌单/歌手/文件夹详情排序字段与方向重启保持且互不影响；NAS 进入仍重置远端顺序；未设置的分类继续继承一级歌曲排序。

## 调整：管理按钮与全选按钮切换动画（已完成，自动验证通过）

- `PlayAllHeader` 用固定 `HIT_SIZE` 的 `Stack` 同时挂载管理（`checklist`）与全选（`select-all`）两个 `TapButton`：
  - 新增 `manageButtonOpacity/Scale`、`selectAllButtonOpacity/Scale`，`aboutToAppear` 按 `manageMode` 初始化，避免首次误播。
  - `@Monitor('manageMode')` 用 180ms `Theme.EASE` 交叉过渡：管理图标淡出缩小，全选图标淡入放大；退出反向。
  - 隐藏按钮 `opacity=0` + `HitTestMode.None` + `accessibilityLevel('no')`；全选按下缩放仍独立乘在 `selectAllButtonScale` 上。
  - `showManage=false && manageMode=false` 不渲染 Stack，不产生空白占位。
- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（既有 warning/suggestion）。
- V1/V2（346）、失效层（346）、静默 catch（92 marked）、schema（8 表 aligned）全部通过；单测 441 run / 0 failure / 0 error / 441 pass。
- 待人工验收：点击管理进入管理页时管理图标淡出、全选图标淡入；退出反向；全选按下缩放与点击行为正常。

## 修复：管理按钮无法点击进入管理页（已完成，自动验证通过）

- 根因：`HitTestMode.None` 只让外层自定义组件自身不参与命中，`TapButton` 内部 `Button` 仍可响应；上层透明的全选按钮拦截了管理按钮点击。
- 修复：`PlayAllHeader` 中管理按钮 `disabled: this.rootActionsDisabled || this.manageMode`，全选按钮 `disabled: !this.manageMode`；利用 `TapButton` 内部既有 `enabled(!disabled)` 与 `onClick/onTouch` 判断彻底禁用隐藏按钮，交叉淡入淡出/缩放动画保持不变。
- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（既有 warning/suggestion）。
- 待人工验收：点击管理图标可进入管理页；管理页点击全选正常；切换动画保留。

## 调整：NAS 连接角标按连接脏集合刷新（已完成，自动验证通过）

- `CloudBadgeUiState` 新增 `nasConnectionKeys`、`pendingNasConnectionKeys`、`nasConnectionStatusReady` 三个 `@Trace` 字段；NAS 状态直接复用既有 `resolvePlaylistBadgeState(ready, pending, false, uploaded)`，未新增纯函数。
- `CloudLibraryController`：
  - `nasConnectionCloudBadgeState(connectionId, badge)` 改为仅从快照派生，去掉 `cloudSyncService.phase / isEnabled()` 与 `badge.songStatusReady` 读取；
  - 新增 `markNasConnectionsPending(ids)`、`onNasConnectionRemoved(id)`、`reloadNasConnectionStatusFromCloud()`（复用 Host 已刷新的连接列表重建 keys）；
  - `handleCloudSyncChanged()` 在包含 `nasconnections` 的成功同步后重载 keys 并清 pending；登录/登出/关闭云同步复位三项字段。
- Host 桥接：`CloudLibraryHost`/`PlayerHostContext`/`PlayerHosts`/`PlayerViewModel` 增加 `getNasConnectionIds`；`WebDavImportHost` 增加 `markNasConnectionsPending`、`removeNasConnectionState`。
- `WebDavConnectionStore.save()` 复用既有内容比较返回 `changed`；`WebDavConnectionRepository.save()` 记录 `changed`；`WebDavImportController` 在保存/登录框保存/删除/强制上传四处标脏或清理。
- `SongListView.GroupItem` 两处传入 `group.key` 计算连接角标；下载 override 与加载态不变。
- `devecocli check arkts`：当前 CLI 1.3.0 无该子命令（unknown command 'arkts'）。
- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（17 warning / 1 suggestion，均既有）。
- V1/V2（346）、失效层（346）、静默 catch（92 marked）、schema（8 表 aligned）全部通过；单测任务 exit 0（未新增/改动用例）。
- 待人工验收：登录+云同步下 NAS 连接角标首轮 LOADING→UPLOADED；新增/编辑仅该连接 UPLOADING→UPLOADED；删除清理；强制同步全量 UPLOADING→UPLOADED（失败保持 UPLOADING 至下次成功）；断网保存后恢复同步变 UPLOADED；下载图标仍优先；登出/关闭云同步角标消失，重开后 LOADING→UPLOADED。

## 调整：NAS 标签页添加连接保存后直接返回标签页（已完成，自动验证通过）

- 现状确认：NAS 标签页「添加连接」已通过 `requestAddFormOnOpen()` → `WebDavImportController.open()` → `startAdd(true)` 直接进入添加表单（`formAsRoot=true`），打开阶段不经过 NAS 连接管理列表；会落到管理列表的只有保存成功后旧的 `view = LIST` 分支。
- `WebDavImportController.saveConnection()`：保存前记录 `closeAfterSave = formAsRoot`；成功分支复位 `formAsRoot=false`、`phase=IDLE`；根表单保留 `FORM` 视图与 `editingConnection`，交由调用方关闭面板；非根表单仍清空 `editingConnection` 并切 `LIST`。
- `WebDavConnectionFormView` 新增 `@Event onRootFormSaved`：`save()` 在 `await` 前记录 `wasFormRoot = controller.isFormRoot()`，保存成功且原为根表单时在 `busy` 复位后触发。
- `WebDavContentView` 新增并透传 `onRootFormSaved`；`WebDavImportSheet` 传入 `onClose()`（`SheetSession.close()`）关闭整个面板返回 NAS 标签页；`SettingsNasSheet` 不传，保持面板内连接列表行为。
- `devecocli check arkts`：当前 CLI 1.3.0 无该子命令。
- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（17 warning / 1 suggestion，均既有）。
- V1/V2（346）、失效层（346）、静默 catch（92 marked）、schema（8 表 aligned）全部通过；单测任务 exit 0。
- 待人工验收：NAS 标签页添加连接直接显示添加表单（无管理列表）；保存成功面板关闭回标签页且新连接出现；返回/取消关闭面板；测试连接/保存失败停留表单；设置 → NAS 连接管理与从 WebDAV 导入行为不变。

## 修复：冷启动后 NAS 连接角标一直显示同步中（已完成，自动验证通过）

- 根因：`nasConnectionStatusReady` 只在 `handleCloudSyncChanged()`（由 250ms 防抖触发）中根据可变全局状态 `cloudSyncService.phase` / `didLastSyncInclude(TABLE_NAS_CONNECTIONS)` 判断；冷启动全量同步成功后 `pullCloudAudioFromCloud()` 紧接发起 `syncSongFilesNow` 单表同步（以及启动期上传队列的其它单表同步），把 `lastSyncTables` 覆盖为 `['songfiles']`、`phase` 置为 `SYNCING`，导致防抖检查永远跳过 `reloadNasConnectionStatusFromCloud()`；设置页手动同步（全量、结束空闲）才使检查通过，与用户观察一致。
- `CloudSyncService`：`syncListener` 类型与 `setSyncListener` 改为 `((tables: string[]) => void)`；`notifySyncListener()` 传入 `this.lastSyncTables.slice()`（本轮同步表快照）。
- `PlayerViewModel`：sync listener 接收 `syncedTables`，在 `nasImporter.refreshConnections()` 与 `nasConnectionsSeq` 计数之后调用 `cloudLibrary.onCloudSyncSucceeded(syncedTables)`。
- `CloudLibraryController`：新增 `onCloudSyncSucceeded(syncedTables)`，仅当快照包含 `TABLE_NAS_CONNECTIONS` 时立即调 `reloadNasConnectionStatusFromCloud()`（重建 keys、清 pending、置 ready=true）；`handleCloudSyncChanged()` 移除防抖后的 NAS 判断与调用，只保留既有曲库/歌单重载。
- `devecocli check arkts`：当前 CLI 1.3.0 无该子命令。
- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（17 warning / 1 suggestion，均既有）。
- V1/V2（346）、失效层（346）、静默 catch（92 marked）、schema（8 表 aligned）全部通过；单测任务 exit 0。
- 待人工验收：登录+云同步下强制停止后冷启动，等待启动同步完成，NAS 连接角标应显示已上传而非一直同步中（无需手动同步）；后台/前台切换不回归；手动同步、连接保存/删除/断网恢复、登出/关闭云同步等角标状态正常。

## 最新任务：平板横屏 SongRow 快速滚动与定位卡顿（已完成自动验证，待真机验收）

### 根因（代码证据）
- 定位：`Index.locateCurrentSong` / `scrollDetailToSong` 直接 `scrollToIndex(i, true, CENTER)`；官方 FAQ「长列表使用scrollToIndex卡顿问题」：smooth 会加载并布局经过的每一项 → 远距离定位一次性构建几十~上百个 SongRow，长帧冻结。二级页路径在 80ms 后从 0 平滑到目标，同理。
- 行创建：每个 SongRow 含 11 个自定义组件（SongEntryView/SongRow/MediaRow/CoverArt/PlayingBadge+2 Icon/CloudStateBadge+1 Icon/心形 Icon/更多 Icon），其中 PlayingBadge 图标层对非当前行常驻但不可见。
- 新行二次渲染：CoverArt 每次挂载都 `await loadDefaultArtwork()`，无封面行先建纯黑 Column 再重建为 Image；缓存已满足的行仍挂 90ms 定时器。
- 滚动中字母高亮变化 → LibraryRootView 重算 SongListView 参数 → `indexLetters()` 每次返回新数组 → AlphabetIndexer `arrayValue` 重置。
- LRU `oldestKey()` 用 forEach 遍历整池取首项（淘汰时 O(n)）。
- 未改动（风险/需真机）：MediaRow `onAreaChange` 写 `trailingHeight`（默认 40 ≠ 实测约 44，每个新行多一次布局）；`fadingEdge` 离屏渲染；@ReusableV2 复用。

### 实现
- 新增 `common/library/LocateScrollPlan.ets`：`planLocateScroll()`，目标超出可见范围一屏以上时先无动画跳到目标前/后一屏，再 `LOCATE_SMOOTH_AFTER_JUMP_MS=34` 后平滑居中；`Index.locateScrollTo()` 统一歌曲页与二级页（分组/歌单/NAS），带令牌防旧任务覆盖；失败 Toast/图标逻辑未动。
- `Icons.ets` 导出 `iconSymbol/iconFontWeight/iconTranslateX/Y`，Icon 行为不变；SongRow 心形/更多、PlayingBadge、CloudStateBadge 改直接 SymbolGlyph。
- PlayingBadge `contentMounted`：首次可见才构建图标层；CloudStateBadge 隐藏态不建图标。
- CoverArt：`peekDefaultArtwork()` 同步取默认封面；缓存精确命中时跳过 90ms 定时器。
- `Index.indexLetters()` 内容不变时复用数组（`sameStringArray`）。
- `CoverCachePool.oldestKey()` 取首个 key 即返回。

### 自动验证
- build：BUILD SUCCESSFUL（exit 0）；lint：0 error（既有 16 warning/1 suggestion）。
- V1/V2 347 文件 0 violation；失效层 0 violation；静默 catch 92 marked / 0 unmarked。
- 单测 448/448 通过（新增 `LocateScrollPlan.test.ets` 7 条）。
- 未做真机帧率采集（UI 操作需用户许可）。

### 待人工验收
1. 平板横屏歌曲页 SongRow 快速甩动：掉帧明显减少（可用 DevEco Profiler Frame 或 `hidumper -s RenderService -a "fps <窗口>"` 对比改前后）。
2. 歌曲页滚到顶部后点定位（当前歌在列表末尾）：无长时间卡住，短促平滑后居中；反方向同理。
3. 专辑/歌手/文件夹/歌单/NAS 在线：根页点定位 → 进入正确二级页并居中；不在列表时 Toast + 失败图标不变。
4. 播放/暂停徽标出现/消失/切换动画、云角标出现/消失动画、收藏心形弹跳正常。
5. 无封面行首帧直接显示默认封面（不闪黑），切横竖屏封面不闪。

## 重构：拆分 struct Index（上帝对象审计 §1，已完成自动验证，待真机冒烟）

- `pages/Index.ets` 4202 → 1200 行：只保留 @Local 绑定、window/pageNav Host、生命周期、@Monitor、onBackPress、封面 morph 计算与 build/@Builder。
- 新增 `pages/index/`：`IndexAssembly`（数据源/滚动器/presenter/控制器装配 + 全部子组件 Host 工厂，经 `IndexPageOps` 访问页面 @Local）、`IndexSearchSortController`、`IndexScrollController`（可见范围/字母跳转/定位，定位逻辑逐字搬移）、`IndexTabsController`、`IndexManageController`、`IndexSheetRouter`、`IndexBrowseController`（二级页/NAS 浏览/元数据/点歌/下拉刷新）、`IndexViewQueries`（纯判定 + `IndexViewQueries.test.ets` 7 条）。
- 未改任何 @Local/@Trace 字段与 @Monitor 路径/顺序；控制器持有的都是不重新赋值的 @ObservedV2 实例引用或普通字段。
- build exit 0；lint 0 error（16 warning / 1 suggestion 既有）；V1/V2、失效层、静默 catch（92 marked）、schema 全过；单测 455/455。

## 重构：拆分 AudioService（上帝对象审计 §3，已完成自动验证，待真机冒烟）

- `service/AudioService.ets` 2194 → 1163 行：保留 AVPlayer 生命周期/在线源/焦点与混音会话/后台任务/对外回调，公共 API 不变（调用方零改动）。
- 新增 `service/audio/`：`DesktopLyricController`（桌面歌词全部状态与队列）、`CastSessionController`（投播状态机/字段/队列，内部持有既有 `AudioCastController`）、`PlaybackSessionBinder`（AVSession 创建与指令绑定、播放状态/元数据写入器、卡片快照与歌词行节流）、`PlaybackSessionRules`（纯函数 + `PlaybackSessionRules.test.ets` 5 条）。
- 三者经 `DesktopLyricHost` / `CastSessionHost` / `PlaybackSessionHost` 读写 AudioService 的 state/position/duration/token/currentSong；投播分支的 token 校验、updateSessionState 与 cast 切换顺序、音频会话串行队列、seek 超时/卡片歌词节流计时器均逐字搬移。release 与非投播路径未新增 await 让出点。
- build exit 0；lint --incremental 0 error（16 warning / 1 suggestion 既有）；V1/V2、失效层、静默 catch（92 marked）、schema 全过；单测 460/460。
- 待人工验收：投播开始/切换设备/断开回本机、投播中切歌/seek/暂停；桌面歌词开关、前后台切换、用户关闭气泡；服务卡片播放态与歌词行；退出应用后卡片停在暂停态。

## 重构：拆分 PlayerViewModel pass 1（上帝对象审计 §2，只搬方法，已完成自动验证，待真机冒烟）

- `viewmodel/PlayerViewModel.ets` 2792 → 2552 行；全部 @Trace/@Computed/@Monitor 声明与 public 成员名不变（脚本比对：67 条装饰器行逐行一致，public 158→158）。
- 新增 `viewmodel/controllers/`：`PlaybackPreferencesController`（响度平衡/倍速/播放模式/混音/桌面歌词开关持久化与下发）、`StatsSortScheduler`（统计重排防抖，原 PLAYER_CACHE_STATE 的 3 个统计字段迁入）、`FolderAutoSyncScheduler`（自动同步开关持久化、调度/15s 节流/冷启动补触发）、`LyricsUiSignalController`（外部 .lrc 队列、歌词居中/重建序号、后台脏标记）、`PlayerPreferenceRules`（纯函数 + `PlayerPreferenceRules.test.ets` 6 条）。
- 经 `PlayerHostContext` 新增成员 + `buildPlayerHosts` 新增 4 个 host 接入；4 个协作者在 `hosts` 之后、`lyrics` 之前按既有方式构造。init/onBackground/onForeground/release 步骤顺序不变。
- 未拆：卡片命令（早已是 `CardCommandController`）、云 UI 桥接（监听器是跨控制器编排，非纯映射）、在线播放/播放状态机/计数（范围外）。
- build exit 0；lint --incremental 0 error（16 warning / 1 suggestion 既有）；全量 lint 新/改文件 0 问题；V1/V2、失效层、静默 catch（92 marked）、schema 全过；单测 466/466。

## 重构：拆分 CloudAudioController（上帝对象审计 §9，已完成自动验证，待真机冒烟）

- `viewmodel/controllers/CloudAudioController.ets` 971 → 784 行；公共成员 14→14 不变（`recoverPendingUploads`/`reconcileOrphanArtifacts` 改为直接返回 journal 的 Promise，签名不变）；`CloudAudioHost` 与 `PlayerHosts` 未改。
- 新增 `CloudTransferGate`（仅 Wi-Fi 检查、空间查询/判定）+ `CloudTransferRules`（纯函数）；`CloudUploadJournal`（pending 保存/清除/移除、回滚、中断恢复、孤儿清理、账号重置标记）+ `CloudUploadJournalRules`（纯函数）。
- 未抽：云端配额（`CLOUD_STORAGE_FULL` 分支与回滚/返回交织，仅一行比较）、传输进度/后台任务/通知、下载去重 Map、上传 token。
- 单测新增 `CloudTransferRules.test.ets`（4）、`CloudUploadJournalRules.test.ets`（6），476/476。build exit 0；lint --incremental 0 error（16 warning / 1 suggestion 既有）；全量 lint 改动文件 0 问题；V1/V2、失效层、静默 catch（92 marked）、schema 全过；`as` 4=4，await 60=60。

## 重构：拆分 LyricsController（上帝对象审计 §8，已完成自动验证，待真机冒烟）

- `viewmodel/controllers/LyricsController.ets` 976 → 458 行：保留缓存/状态（cachedLyrics/hasLyrics/rememberLyrics/missed/cleared、refresh/clear/loadFromCache/resetState/resetForCacheClear）与加载编排（loadLyrics/ensureLyricsForSave/ensureLyricsForCurrent）；公共成员 26→26，签名不变，调用方零改动（`LyricsHost` 移到 `LyricsHost.ets`，由 LyricsController 重新导出）。
- 新增：`LyricsHost`（host 接口 + 共享请求代际 `LyricsRequestSession`）、`LyricsTimelinePresenter`（解析/时间轴/播控输出，持有 lyricsRaw）、`LyricsCloudSyncBridge`（合并/回填/按需拉取/手动拉取/写入排队/云可用判定）、`LyricsOnlineSearch`（多源检索 + 在线会话内存 `OnlineLyricsMemory`）、`LyricsLocalFiles`（.lrc 选择/应用、偏移读写）、`LyricsRules`（纯函数 + `LyricsRules.test.ets` 7 条）。
- 未改：await 位置/数量（15=15）、`as` 9=9、token/曲目校验、云合并与本地缓存写入顺序、Toast/日志文案。
- build exit 0；lint --incremental 0 error（16 warning / 1 suggestion 既有）；全量 lint 改动文件 0 问题；V1/V2、失效层、静默 catch（92 marked）、schema 全过；单测 483/483。

## 重构：拆分 WebDavImportController（上帝对象审计 §6，已完成自动验证，待真机冒烟）

- `service/webdav/WebDavImportController.ets` 1113 → 448 行：保留全部 26 个 `@Trace`（逐字未改）与 57 个公共成员（名称/签名不变）；UI 状态机（open/ensureOpen/refreshConnections/handleBack/closeBrowse/startAdd/startEdit/resetBrowsing/cancel）、`pullFromCloud`/`forceUploadConnections`、完成/进度查询留在本类；其余为薄委托（直接返回子控制器 Promise，不新增 await）。
- 新增：`WebDavImportCore`（enum/`WebDavImportHost` 迁入并由控制器重新导出；`WebDavImportUiState` 接口由控制器 `implements`；共享会话代际/取消标记/活动连接与客户端/formAsRoot/retiredConnections + 错误映射与 Toast）、`WebDavConnectionController`（密码状态/登录框/保存/测试/删除）、`WebDavBrowseController`（connectAndBrowse/enter/goParent/refresh/loadPath + pathStack）、`WebDavDownloadController`（下载导入/排队/取消/临时文件/后台任务/完成标记）、`WebDavStreamRules`（纯函数 `findSavedWebDavConnection`/`isSelfSignedTlsFor` + `WebDavStreamRules.test.ets` 5 条）；`WebDavConnectionRepository.streamSourceFor()` 承接 `resolveStreamSource`。
- `as` 8=8、await 29=29（控制器+仓库）；@Trace/@Computed/@Monitor 声明行 0 改动；UI 文件 0 改动。
- build exit 0；lint --incremental 0 error（16 warning / 1 suggestion 既有）；全量 lint 改动文件 0 问题；V1/V2、失效层、静默 catch（92 marked）、schema 全过；单测 488/488。

## 重构：CacheService 窄接口化（上帝对象审计 §7，已完成自动验证，低风险）

- `service/CacheService.ets` 885 → 887 行；方法体零改动，公共成员 102→102；仍为组合根与跨域协调（init/迁移、getLoadStatus、clearAll、flush/flushSync）。
- 新增窄接口（签名与 CacheService 一致，默认参数在接口中写为可选）：`common/SettingsAccess`（extends PreferenceAccess）、`service/cache/` 下 `SongLibraryStore`（含 hasFile/isOwnedAudioPath/deleteSong）、`PlaylistStore`、`PlayStatsStore`、`BlockedSongsStore`、`LyricsCacheAccess`、`CoverCacheAccess`（extends CoverAccess）、`CloudAudioFileStore`、`AudioImportAccess`；`CacheService implements` 全部。
- `LyricsSource` 类移到 `service/cache/LyricsSource.ets`，CacheService `export { LyricsSource }` 保持原导入路径。UUID 工具移到 `common/IdUtil.ets`，`CacheService.newUuid/isUuid/newSongId` 保留为一行委托；`IdUtil.test.ets` 5 条（仅 isUuidFormat）。
- 消费方仅改类型注解 11 个：LibrarySortStorage/LibraryTabStorage/FolderAutoSyncScheduler/MusicFolderRegistry/PlaybackPreferencesController → SettingsAccess；LyricsCloudSyncService/LyricsCloudSyncBridge/LyricsOnlineSearch/LyricsController（仅字段，构造参数仍为 CacheService）→ LyricsCacheAccess；TrackNumberController → SongLibraryStore；SongIdDebugService 局部变量 → PreferenceAccess。其余需两个以上接口或为组合根的保持 CacheService。
- build exit 0；lint --incremental 0 error（16 warning / 1 suggestion 既有）；全量 lint 改动/新增文件 0 问题；V1/V2、失效层、静默 catch、schema 全过；单测 493/493；`as` 11=11、await 1=1。
- 下一步（可选）：多接口消费方（SongCleanupService、CloudUploadJournal、PlayStatsController 等）如需继续收窄，可考虑为其定义组合接口，再逐个迁移。

## 重构：拆分 CloudLibraryController（上帝对象审计 §5，已完成自动验证，待真机冒烟）

- `viewmodel/controllers/CloudLibraryController.ets` 1506 → 997 行：保留账号事件、上传（songmeta/歌单推送/删除/预推）、拉取/强同步、同步后重载编排（reloadCloudLibrary/reloadAfterCloudSync/onCloudSyncSucceeded/媒体修订号复查）；公共成员 41→41，签名不变（refreshCloudFileStatusFromDb/refreshCloudAudioUsage/loadContinuationCandidates 改为直接返回子对象 Promise）；`CloudLibraryHost` 移到 `CloudLibraryHost.ets` 并由控制器重新导出，PlayerHosts/PlayerViewModel/ContinuationController 零改动。
- 新增：`CloudBadgeSnapshot`（badge/copy/patch/touch + 全部角标查询与标记 + refreshCloudFileStatusFromDb/refreshCloudFileKeys/refreshCloudAudioUsage/updateSyncBadge；经 host.get/setCloudBadge 写同一个 CloudBadgeUiState，无副本）、`CloudLibraryReconciler`（删除对齐/音频对齐，持有 reconcilingDeletedSongs）、`CloudPlaylistMerger`（applyCloudPlaylistMerge，与控制器共享 pendingPlaylistIds 实例）、`CloudContinuationLoader`（接续候选/落地）、`CloudLibraryRules`（纯函数 + `CloudLibraryRules.test.ets` 9 条）。
- `as` 5=5、await 70=70；@Trace/@Computed/@Monitor 0 改动；bump 点 7=7（library 6、playlist 1），顺序与 saveSongs/rebuildSongIndex 相对位置逐字保留。
- build exit 0；lint --incremental 0 error（16 warning / 1 suggestion 既有）；全量 lint 改动文件 0 问题；V1/V2、失效层、静默 catch（92 marked）、schema 全过；单测 502/502。

## 重构：CloudSyncService 下沉逐表 API（上帝对象审计 §4，已完成自动验证，待真机冒烟）

- `service/CloudSyncService.ets` 1720 → 1644 行：保留配置/开关/缓存状态、账号绑定与恢复、调度（syncNow*/scheduleSync/mergePendingSync/waitForSyncIdle/syncTableBatch/runCloudSync/看门狗/cloudChangeWatcher）、防抖 uploadQueue、表注册（ensure*/registerCloudTables）、进度/状态发布；公共成员 81→81，签名不变，调用方零改动。
- 新增 `service/cloud/CloudTableApi.ets`（309 行）：持有 deleteStore/uploadStore/songFileStore/songMetaStore/memberCoverStore/lyricStore 与 CloudPlaylistDeleteQueue，按表族分段（歌单/成员、songmeta/songfiles、封面、歌词、屏蔽名单、查询）；`upsertBlockedStates` 方法体整体迁入。共享状态经 `CloudTableApiHost`（init/getStore/setContext/scheduleSync/syncNow/has*/ensure*/owned keys/待删队列落盘）回调 CloudSyncService，不复制。
- 新增 `CloudTableApiRules.ets`（`selectWritableBlockedStates`）+ `CloudTableApiRules.test.ets` 4 条。CloudPlaylistDeleteQueue 未改（改动会带出 2 个既有 await-thenable lint Error）。
- `as` 11=11、await 44=44；scheduleSync/syncNow 触发点 6 处 1:1 迁移（delete/lyric store NATIVE_FIRST fire-and-forget、3 处 scheduleSync、blockedstates await syncNow）。
- build exit 0；lint --incremental 0 error（16 warning / 1 suggestion 既有）；全量 lint 改动文件 0 问题；V1/V2、失效层、静默 catch（92 marked）、schema 全过；单测 506/506。

## 重构：PlayerViewModel 第 2a 轮（上帝对象审计 §2，已完成自动验证，待真机冒烟）

- `viewmodel/PlayerViewModel.ets` 2552 → 2461 行（HEAD 2792）；@Trace/@Computed/@Monitor 声明行 67=67 逐字一致；公共成员 158=158（shareSong/saveSongAs/saveOnlineCover 去掉 async 改为直接返回控制器 Promise，类型不变）。
- 新增 `controllers/OnlinePlaybackController.ets`（193）：playNasOnline/isOnlinePlayback/saveOnlineCover/notifyOnlineCoverChanged/setOnlineSong/startOnlineTarget/playOnlineIndex/nextOnline/previousOnline/leaveOnlineMode；`onlineSessionToken` 随迁（仅被迁出代码使用）；`onlineQueue` 实例仍由 VM 持有并注入共享。toggle/resume/next/previous/previousTrack/handleCompleted/handlePlayError/playIndex/playSongById 的在线分支点留在 VM，仅调用改为 `this.onlinePlayback.xxx()`。
- 新增 `controllers/SongShareController.ets`（80）：shareSong/saveSongAs。
- `init()` 拆为 VM 私有步骤：initPlatformServices → (try) loadLibraryState → attachCloudListeners → restoreSortAndPlaybackSettings → initFolderAndSourceState → restoreLastSession → attachAudioSession → `initialized = true` → scheduleDeferredWork；展开后 193 行语句与原 init 逐行一致。confirmNotificationPermission 未动。
- PlayerHostContext/PlayerHosts 新增 10 个 host 成员与 onlinePlayback/songShare 两个 host。
- build exit 0；lint --incremental 0 error（16 warning / 1 suggestion 既有）；全量 lint 改动文件 0 问题；V1/V2、失效层、静默 catch、schema 全过；单测 506/506；`as` 6=6、await 23=23。
- 下一步（2b 可选）：云 UI 桥接、卡片命令、播放统计包装。

## 重构：MusicFolderSyncController.syncOneMusicFolder 拆步骤（上帝对象审计 三级，已完成自动验证，待真机冒烟）

- `viewmodel/controllers/MusicFolderSyncController.ets` 943 → 939 行；`syncOneMusicFolder` 410 → 192 行（所有 await 仍在本方法内，步骤方法全部同步：acceptFolderScan / collectScannedKeys / indexExistingSongs / claimScannedKey / noteBlockedSeen / recordRefreshedSong / recordMovedSong / pickStatsMoveCandidate / recordImportedSong / partitionFolderSongs / commitFolderSongs / resetPlaybackAfterCurrentRemoved / uploadFolderAdditions / fillFolderSyncResult）。公共成员 7=7，`as` 6=6、await 23=23、async 6=6。
- 新增：`FolderSyncRun`（单次运行状态普通类）、`FolderSidecarLyricsImporter`（侧车 .lrc 导入 + 云端补写；窄宿主 `FolderSidecarLyricsHost`，`FolderSyncHost extends` 它，成员不变）、`FolderSyncRules`（纯函数 + `FolderSyncRules.test.ets` 6 条）。
- 展开自检：步骤方法回填后与 HEAD 语句逐行一致，差异仅为局部变量→`run.` 字段、参数改名、纯函数替换、侧车调用合并、size/mtime 候选查找移入 `pickStatsMoveCandidate`、阶段注释。bump/save 点 9=9，相对顺序不变。
- build exit 0；lint --incremental 0 error（16 warning / 1 suggestion 既有）；全量 lint 改动文件 0 问题；V1/V2、失效层、静默 catch（92 marked）、schema 全过；单测 512/512。
- 未动：`runMusicFolders` 第二轮删除、Toast 结果展示（已是独立小方法）。

## 修复：NAS「添加连接」箭头右侧净空与已保存连接不一致（已完成自动验证，待人工视觉验收）

- 根因：已保存 NAS 连接用 `CollectionRow`（`trailingInset` 默认 0）；末尾「添加连接」的 `AddPlaylistTile.ListTrailing` 把右侧内边距硬编码为 `Theme.PAGE_PADDING`（16vp），箭头相对已保存连接左移 16vp。
- `components/library/AddPlaylistTile.ets:18` 新增 `@Param trailingInset: number = 0`（与 `CollectionRow` 默认值对称），`:71` 改为 `.padding({ right: this.trailingInset })`。
- `pages/index/components/PlaylistsView.ets:165` 的 `AddPlaylistTile` 显式传 `trailingInset: Theme.PAGE_PADDING`，与同页 `CollectionRow`（`:98`）保持一致，歌单页视觉不变；NAS 调用处 `SongListView` 不传，取默认 0 与同列表已保存连接对齐。
- `devecocli check arkts`：当前 CLI 1.3.0 无该子命令。
- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（17 warning / 2 suggestion，均既有，改动文件无问题）。
- 待人工验收：NAS 标签页列表布局下「添加连接」箭头右边缘与上方已保存连接行箭头对齐；歌单页列表布局「新建歌单」箭头与歌单行仍对齐且位置不变；NAS/歌单网格布局、搜索态、管理模式无变化。

## 调整：删除编辑连接表单「本机已保存密码；留空保留」提示（已完成自动验证，待人工视觉验收）

- `pages/index/sheets/webdav/WebDavConnectionFormView.ets`：`passwordStateHintText()` 移除 `WebDavPasswordState.LOCAL` 分支，本机已保存密码时不再显示密码输入框下方提示；`EMPTY` / `NOT_SYNCED` 提示与占位文案 `webdav_password_keep`（「留空则沿用已保存密码」）保持不变。
- `resources/base/element/string.json`、`resources/en_US/element/string.json`：同步删除已无引用的 `webdav_password_local_hint` 文案。
- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（17 warning / 2 suggestion，均既有）。
- 待人工验收：编辑已保存密码的连接，密码框下方不再出现「本机已保存密码；留空保留」；密码未同步提示仍正常；表单密码框下方已移除「空密码（该连接不需要密码）」提示（新连接与编辑空密码连接均不显示）；保存/测试/取消连接行为不变。

## 质量收口 Slice 0：基线验证（已完成）

- 基线提交：`54b9bef chore: snapshot workspace before quality cleanup`（工作区除未跟踪的 `.ai/evidence/` 外干净；evidence 截图未纳入提交）。
- 构建：`devecocli build` exit 0，BUILD SUCCESSFUL。
- 静态门禁：V1/V2 414 files 0 violation；invalidation 414 files 0 violation；silent catch 92 marked / 0 unmarked；schema 8 表 aligned。
- 单测：544/544 通过（Tests run: 544, Failure: 0, Error: 0），`hvigorw ... test` exit 0。
- `scripts/gate.ps1`：当前可正常执行，exit 0（`check arkts` 414 files 0 errors / 20 warnings；build 成功；4 个 node 门禁通过）。旧记录“CLI 无 check arkts 子命令”已过时。
- 全量 lint 基线（`devecocli check lint --format json`，19 files checked，34 issues）：
  - Errors 7，全部为 `@typescript-eslint/await-thenable`：
    - `entry/src/main/ets/service/cloud/CloudPlaylistDeleteQueue.ets:46,57`
    - `entry/src/main/ets/service/DefaultCoverService.ets:65,123`
    - `entry/src/main/ets/service/ImportNotificationService.ets:65`
    - `entry/src/main/ets/service/webdav/WebDavOnlineMetadataController.ets:314,514`
  - Warnings 21 / Suggestions 6（既有，保留为基线不修）。
- 行数基线：PlayerViewModel 2687、CloudSyncService 1565、IndexAssembly 1189、AudioService 1164、CloudLibraryController 1009、MusicFolderSyncController 953、LyricsPage 858、CloudAudioController 804、GridSurface 215、ListSurface 103。
- 备注：`devecocli check arkts` 在当前 CLI 可用覆盖 414 文件；`check lint --incremental` 在干净工作区 Files checked 0；全量 lint 的 `Files checked` 仅 19 且退出码恒 0，判定以 JSON 的 `severity=Error` 计数为准。

## 质量收口 Slice 1：注释乱码修复 + 编码门禁（已完成）

- 新增 `scripts/check-encoding.mjs`：扫描 `entry/src/main/ets` 与 `entry/src/test` 下 `.ets/.ts` 的 U+FFFD（`�`），命中输出 `路径:行:列` 并退出 1。
- 扫描结果 114 行 / 2 文件：`viewmodel/PlayerViewModel.ets` 108 行、`viewmodel/controllers/PlaybackNavigator.ets` 6 行；全部为注释行。
- 逐行恢复注释中文（补齐被截断的词语与句末标点），未改动任何代码/装饰器/字段/字符串；`@Trace/@Monitor/@Computed/@Local/@Param` 计数前后一致（PlayerViewModel 82=82，PlaybackNavigator 0=0）；`git diff` 校验全部改动行均为注释行。
- 验证：`devecocli build` exit 0；`check lint --incremental` 0 error（16 warning/1 suggestion 既有）；V1/V2、失效层、静默 catch（92 marked）、schema、encoding 门禁全过；单测 544/544（Failure 0）。
- 后续：`scripts/gate.ps1` 加入 encoding 门禁在 Slice 2 处理。

## 质量收口 Slice 2：gate.ps1 补强 + 全量 lint error 清零（已完成）

- `scripts/gate.ps1`：原 `check arkts` 实际可用（414 files 0 errors），保留该步；新增 `devecocli check lint --incremental` 与 `node scripts/check-encoding.mjs` 两步，其余步骤不变。验证 `pwsh -NoProfile -ExecutionPolicy Bypass -File scripts/gate.ps1` exit 0。
- 环境注意：PATH 上的 `devecocli` 为 1.3.4（支持 `check arkts` 与 `check lint`）；`%APPDATA%\npm\devecocli.cmd` 为 1.3.0-stable（无 `check arkts`）。gate.ps1 保持直接调用 `devecocli`（PATH 1.3.4）；不要改成优先用 APPDATA 路径。
- 全量 lint error 7 → 0（全部 `@typescript-eslint/await-thenable`）：
  - `service/cloud/CloudPlaylistDeleteQueue.ets:46,57`：`store.beginTransaction()` / `store.commit()` 为同步 API，去掉 `await`（`store.delete` 的 `await` 保留）。
  - `service/DefaultCoverService.ets`：`this.pngPromise = this.writePng(path)` 改为先声明局部 `const pending: Promise<string>` 再 `await pending`（字段仍指向同一 Promise，并发复用不变）；`await image.createImagePacker()` 去掉 `await`（同步工厂，与 `CoverFileStore`/`FormCardService` 一致）。
  - `service/ImportNotificationService.ets:65`：`requestEnableNotification(context)` 结果先赋给显式类型 `const request: Promise<void>` 再 `await request`（规避 lint 重载解析误判，运行期仍为 Promise 重载，行为不变）。
  - `service/webdav/WebDavOnlineMetadataController.ets:314,514`：`image.createImageSource(...)` 为同步工厂，去掉 `await`。
- 全量 lint 复验：Errors 0（该模式仅检查部分文件，`Files checked` 15~19 且退出码恒 0，判定以 JSON `severity=Error` 计数为准）。
- 验证：`devecocli build` exit 0；`check lint --incremental` 0 error；V1/V2、失效层、静默 catch（92 marked）、schema、encoding 全过；`scripts/gate.ps1` exit 0；单测 544/544（Failure 0）。

## 质量收口 Slice 3：系统选择器打开时列表空白（复核结论：已不复现，未改代码）

- 按计划先由用户在当前最新调试包上人工复测：列表布局与网格布局、4 个选择器入口（选择文件导入/选择音乐文件夹导入/选择本地歌词/另存为）、二级详情页（歌手/专辑）与歌单歌曲编辑面板。
- 复测结果：**已经不空白**（选择器打开期间列表行正常显示）。
- 原因：`LibraryPageView` 的 `linearGradientBlur` 已在后续「曲库顶部布局统一」重构中删除；当前 `GridSurface` / `ListSurface` 的 `fadingEdge` 仍保留，未再做代码改动，作为待观察项。
- 文档更新：`docs/system-picker-list-blank-case.md` 顶部状态与第 4 节补充 2026-12-15 复核结论（保留原排查记录供后续参考）。
- 自动验证：本次仅文档改动；沿用 Slice 2 的 build/lint/gates/单测结果（无代码变化）。

## 质量收口 Slice 4：PlayerViewModel 第 2b 轮拆分（已完成）

- `viewmodel/PlayerViewModel.ets`：2687 → 2640 行（node 行计数；-47 行）。`@Trace/@Computed/@Monitor` 声明行 67=67 逐字一致；public 成员 75=75；`as` 4=4、`await` 13=13；`init` 步骤顺序不变。
- 4a 云 UI 桥接：新增 `controllers/CloudUiBridgeController.ets`（94 行）+ `CloudUiBridgeHost`；原 `attachCloudListeners()` 的监听注册、启动补拉、`songsChangedListener` 全部逐字迁入，VM 仅保留一行委托。`hosts/CloudHosts.ets` 新增 `CloudUiHostContext` + `buildCloudUiBridgeHost` 接线；`PlayerHosts` 增加 `cloudUiBridge` 成员。保持 `webdavImporter.refreshConnections() → nasImporter.refreshConnections() → 计数变化 bumpNasConnectionsSeq → cloudLibrary.onCloudSyncSucceeded(syncedTables)` 顺序与 catch 文案不变。
- 4b 进度/计数包装：新增 `controllers/PlaybackProgressController.ets`（122 行）+ `PlaybackProgressHost`；承接 `saveProgress/saveProgressAtStart`、`listenedMs/lastTickMs` 字段、75% 计数阈值常量、`resetForSong/accumulate/finalize/onPlayingStopped`。`saveProgress*` 保留为 VM 内薄委托；`handleTime` 调用 `accumulate`、`handleCompleted` 调用 `finalize`、`onPlayingChange(false)` 调用 `onPlayingStopped`。`recordPlay`/`markRecentPlay` 经 host 回到 `PlayStatsController`，日志文案保持一致。
- 未拆及原因：`loadPlayStats`/`mergeCloudPlayCounts`/`combinedStatForSong` 仅 1~8 行，核心逻辑已在 `PlayStatsController`；`mergeCloudPlayCounts` 与排序/bump 交织，继续保留在 VM 包装，避免额外改动风险。
- 验证：`devecocli build` exit 0；`check lint --incremental` 0 error（16 warning / 1 suggestion 既有）；V1/V2、失效层、静默 catch（92 marked）、schema、encoding 门禁全过（416 files）；单测 544/544（Failure 0）。
- 待人工冒烟：云同步登录/退出/开关/强制同步/上传下载/NAS 角标；播放次数累计、统计排序、上次进度恢复、自然播完行为。

## 质量收口 Slice 5：收窄超宽 Host 接口（已完成）

- `pages/index/components/LibraryPageView.ets`：`LibraryPageViewHost`（39 成员）按职责拆为 `LibraryTabHost`（3：Tabs 回调）、`LibraryDetailHost`（19：二级详情派生值与回调）、`LibrarySelectionHost`（8：多选管理动作）、`LibraryActionHost`（9：页面级搜索/管理/刷新状态与动作）；保留 `LibraryPageViewHost extends` 四个子接口，调用点与组件 `@Param` 类型不变。
- `viewmodel/controllers/ImportController.ets`：`ImportHost`（27 成员）拆为 `ImportUiHost`（4：context/uiContext/showToast/notification 权限）、`ImportProgressHost`（3：isInitialized/isImporting/setImporting）、`ImportLibraryHost`（20：曲库/播放联动口）；`ImportHost extends` 三者，`LibraryHosts`/`PlayerHosts` 的显式类型不变。
- 自检：展开前后接口成员集合一致（LibraryPageViewHost 39=39，ImportHost 27=27；node 脚本比对通过）。
- 验证：`devecocli build` exit 0；`check lint --incremental` 0 error；V1/V2、失效层、静默 catch（92 marked）、schema、encoding 全过（416 files）；单测 544/544（Failure 0）。无运行时行为变化。

## 质量收口 Slice 6：文档与连续性整理（已完成）

- `.ai/state.md`：原 3015 行中的前 2660 行原样归档至 `.ai/archive/state-before-2026-12-15.md`；当前 `state.md` 保留「当前状态摘要」+ 最近约 355 行记录（共约 380 行），未删除内容。
- `docs/god-object-audit.md`：顶部新增「2026-12 更新（质量收口后实测）」：各对象当前行数（Index 1196、AudioService 1164、PlayerViewModel 2640、CloudLibraryController 1009、LyricsController 461、CloudAudioController 804、MusicFolderSyncController 953、WebDavImportController 449、CacheService 465、LyricsPage 858 等）、已完成拆分去向、仍偏大候选（PlayerViewModel/CloudSyncService/IndexAssembly）、Host 接口分组与门禁现状；原审计正文保留为历史记录。
- `.ai/lessons.md`：更新 `FolderSyncGuard.test.ets:18` 已知失败已修复（全量单测 544/544）；更新全量 lint 7 个 error 已清零与判断方式；新增「devecocli PATH 1.3.4 vs APPDATA npm 1.3.0-stable」「注释乱码门禁」两条错题记录。
- `docs/system-picker-list-blank-case.md`：Slice 3 已更新顶部状态与第 4 节复核结论；复核链接/文件说明仍准确。
- 本次仅文档/连续性记录改动，无代码变化；不重跑构建/单测。

## 质量收口 Slice 7：全量回归与交付（已完成）

- `scripts/gate.ps1`：exit 0（`check arkts` 416 files 0 errors；`check lint --incremental` 0 files / 0 defects；build BUILD SUCCESSFUL；encoding 504 files 0 U+FFFD；invalidation 416 files 0 violation；schema 8 表 aligned；silent catch 92 marked / 0 unmarked；V1/V2 416 files 0 violation）。
- 单测：544/544（Tests run: 544, Failure: 0, Error: 0），`hvigorw ... test` exit 0。
- 全量 lint（`devecocli check lint --format json`）：Issues 27，Errors 0，Warnings 21，Suggestions 6（既有基线，保留不修），Files checked 15。
- 工作区：除未跟踪的 `.ai/evidence/`（183MB 历史截图，按计划不纳入提交）外无未提交改动。
- 提交历史（基线起）：`54b9bef`（基线）→ `30a25a3`（Slice 0）→ `eaa2901`（Slice 1）→ `af6dd64`（Slice 2）→ `3516fc3`（Slice 3）→ `99480cb`（Slice 4）→ `a56fa43`（Slice 5）→ `257b1a9`（Slice 6）→ 本记录提交（Slice 7）。
- 待人工验收（≤5 条）：
  1. 云同步：登录/退出、云同步开关、强制同步、上传/下载、NAS 角标冷启动后应显示已上传而非一直同步中（Slice 4a）。
  2. 播放统计与进度：播放一首至 75% 后次数 +1、统计排序刷新、切歌/重启后上次进度恢复、自然播完停在末尾且下次从头（Slice 4b）。
  3. 曲库页面冒烟：一级/二级列表、Tabs、多选管理、导入/同步入口正常（Slice 5 接口拆分应无感）。
  4. 系统选择器：4 个入口 + 列表/网格 + 二级页打开选择器期间列表仍正常（Slice 3 已复测通过，可抽查回归）。
  5. 中文注释：`viewmodel/PlayerViewModel.ets` 与 `viewmodel/controllers/PlaybackNavigator.ets` 注释显示正常、无 `�?`。

## 潜在缺陷修复（2026-12-15，已完成，自动验证通过）

基于只读排查确认的 9 项高优先级问题，按计划切片独立提交、独立验证（基线 `8a2c7a0`）：

- Slice 1（`43ef31d`）共享封面版本：
  - `pages/Index.ets`：`RootOverlayView` 传入 `coverVersion: this.coverVersionForUi()`，同路径换封面时播放页/歌词页共享 `CoverArt` 能触发版本刷新。
- Slice 2（`fd5ad54`）文件夹同步排序持久化：
  - `viewmodel/controllers/MusicFolderSyncController.ets`：`commitFolderSongs` 在 `applySort(false)` 后保存 `this.host.getSongs()`；清理与当前歌被移除后的 `resetPlaybackAfterCurrentRemoved` 同用排序后数组，避免重启顺序回退及首行时长/歌词错位。
- Slice 3（`e371644`）AudioService stop 竞态：
  - `service/AudioService.ets`：`stop()` 在投播 `await stopForPlayerStop()` 后、`destroyPlayer()` 前增加 token 校验，避免旧 stop 误销毁新 load 的播放器/fd。
- Slice 4（`4b1bfe3`）cloudOnly 切换旧流：
  - `viewmodel/PlayerViewModel.ets`：`playIndex` 的 `cloudOnly` 分支在下载前同步重置播放状态并调用 `audio.stop()`，下载成功后再正常 `playIndex`；失败时不再残留旧 NAS/本地音频。
- Slice 5（`93f7107`）UI 销毁后异步回调：
  - `pages/SettingsCloudController.ets`：新增 `disposed` 与 `showToastIfActive`；登录/退出/云同步开关/手动同步/强制上传在异步等待后抑制 host UI 写入、toast、busy 复位与 force 定时器；提前捕获 context，`bind()` 复位状态。
  - `pages/index/IndexWindowController.ets`：新增 `disposed`；`getLastWindow().then()` 发现已销毁不再挂键盘/尺寸监听或写安全区，`dispose()` 置位后保留原有解绑。
- Slice 6（`70ebc47`）云音频传输并发：
  - `viewmodel/controllers/CloudAudioController.ets`：上传/下载增加 `transferStarting` 单飞锁，在首个 await 前占用、所有路径 `finally` 释放；提前返回只释放锁，不清理其它任务状态；`recoverPendingUploads()` 在拿锁后执行。
- Slice 7（`097b060`）NAS 在线元数据：
  - `service/webdav/WebDavOnlineMetadataController.ets`：新增 `awaitPixelMapWithTimeout`，超时后迟到 PixelMap 自动释放；`loadCover`/`saveEmbeddedCover`/`searchCover` 在写封面与标签兜底前加代际校验；`pump()` finally 只在同代际删除 `runningIds`，避免旧任务误删新任务占位。
- Slice 8（`fefc0bc`）歌单待删队列：
  - `service/cloud/CloudPlaylistDeleteQueue.ets`：导出纯函数 `pendingIdsWithoutFlushed`；`flush()` 增加 `flushing` 单飞保护，提交后只移除本次处理 id，保留期间新入队删除。
  - 新增 `entry/src/test/CloudPlaylistDeleteQueue.test.ets`（3 用例）并注册到 `List.test.ets`。
- Slice 9（`22cad24`）云同步变更保留：
  - `service/cloud/CloudChangeWatcher.ets`：泛型化 `CloudChangeWatcher<TContext>`，注入 `TimerScheduler`，新增公开 `onTablesChanged`；同步中先保留待拉取表并重排 timer，仅在真正 `autoPull` 前清空；“禁止尾随”抑制窗口继续丢弃 cloud-first 自身回声；`dispose()` 清理 timer 与 pending。
  - `service/CloudSyncService.ets`：字段改为 `CloudChangeWatcher<common.UIAbilityContext>` 并显式泛型构造。
  - 新增 `entry/src/test/CloudChangeWatcher.test.ets`（3 用例）并注册到 `List.test.ets`。

### 自动验证（最终）

- `scripts/gate.ps1`：exit 0。
  - `devecocli check arkts`：416 files，0 errors。
  - `devecocli check lint --incremental`：0 defects（干净工作区 0 files）。
  - `devecocli build`：BUILD SUCCESSFUL（exitCode=0）。
  - encoding：506 files，0 U+FFFD；invalidation：416 files，0 violation。
  - schema：8 tables aligned；silent catch：93 marked / 0 unmarked；V1/V2：416 files，0 violation。
- 全量单测：550/550（`Tests run: 550, Failure: 0, Error: 0, Pass: 550, Ignore: 0`），`hvigorw ... test` exit 0（原 544 + 新增 6）。
- 全量 lint（`devecocli check lint --format json`）：Issues 27，Errors 0，Warnings 21，Suggestions 6，Files checked 15（与质量收口基线一致）。
- 工作区：除未跟踪 `.ai/evidence/`（历史截图，按约定不提交）外无未提交改动。
- 提交链（本轮）：`8a2c7a0`（基线）→ `43ef31d` → `fd5ad54` → `e371644` → `4b1bfe3` → `93f7107` → `70ebc47` → `097b060` → `fefc0bc` → `22cad24`。

### 待人工验收（≤5 条）

1. 播放切换：NAS 在线播放中点击仅云端歌曲（可模拟下载失败/慢），旧 NAS 音频应立即停止且界面不再显示播放中，下载成功后正常播放；投播中停止/删除当前歌曲后立即切新歌，新歌不被误停。
2. 曲库/封面：按标题/添加时间排序 → 文件夹同步新增歌曲 → 重启，排序保持一致；当前歌被移除后首行高亮、时长、歌词一致；替换同路径封面后播放页/歌词页共享封面随版本更新。
3. UI 生命周期：设置页手动同步/登录/强制上传中关闭面板再打开，无迟到 toast/状态异常；Index 快速销毁重建后键盘高度与窗口尺寸监听不重复。
4. 云传输/同步：开启仅 Wi-Fi 后连续快速触发上传/下载，第二个操作提示忙碌且任务状态不串；待删队列 flush 期间删除的歌单重启后不被拉回；设备 B 在设备 A 同步中修改数据，A 本轮结束能自动补拉且不形成循环。
5. NAS 元数据：快速切换/刷新 NAS 目录或封面请求超时后，无旧封面写入与内存持续增长，后续歌曲元数据/封面仍能补全。

未做项：排查报告中「中低优先级（待进一步确认或复现）」的 4 项不在本轮修复范围；本次未做 UI 自动验证，以上 5 条待人工验收。

## 中低优先级缺陷修复（2026-12-15，已完成，自动验证通过）

继续修复排查报告中剩余 4 项「中低优先级（待进一步确认或复现）」问题，独立提交、独立验证（基线 `cbe4f7c`）：

- Slice 10（`3312c6b`）标签切换封面暂停定时器：
  - `pages/index/IndexTabsController.ets`：新增 `coverPauseTimer` 与 `pauseCoverRestoreBriefly()`；快速连续切标签时重置 350ms 定时器；`dispose()` 清理定时器并在自己持有暂停时恢复 `setCoverRestorePaused(false)`，避免定时器重叠或页面退出后仍修改共享 ViewModel。
- Slice 11（`dd14ae3`）云同步中止 `stopCloudSync` 竞态：
  - `service/CloudSyncService.ets`：`abortStaleSync()` 记录底层 `stopCloudSync()` 的 Promise（带序号避免旧 Promise 清理新状态）为 `abortStopPromise`；新增 `awaitPendingAbortStop()`；`syncNow()`/`syncSongFilesNow()` 在新同步置 `syncing=true` 前等待、等待后二次检查并发；`waitForIdleForMutation()` 在恢复判定后也等待中止完成，避免迟到的 stop 误中止新同步。
- Slice 12（`a901aad`）另存为歌词搜索隔离：
  - `viewmodel/controllers/LyricsOnlineSearch.ets`：新增独立 `saveService: LyricsService = new LyricsService()` 与 `searchLyricsForSave()`/`cancelSaveSearch()`；主检索与另存为检索共享 `searchWithService()` 逻辑但使用独立 generation/requests，互不取消。
  - `viewmodel/controllers/LyricsController.ets`：`ensureLyricsForSave()` 改用 `searchLyricsForSave()`；`resetForCacheClear()` 同时取消另存为检索；新增 `release()` 释放主/另存为检索。
  - `viewmodel/PlayerViewModel.ets`：`doRelease()` 改调 `this.lyrics.release()`。
- Slice 13（`e32d753`）导入超时/会话复位残留：
  - `common/AsyncTimeout.ets`：超时错误标记 `name='TimeoutError'` 并导出 `isTimeoutError(error)`，调用方可区分超时（底层任务可能仍在继续）与普通失败。
  - `viewmodel/controllers/ImportController.ets`：新增 `ImportAttemptResult` 与 `awaitImportAttempt()`；超时后不启动同 `songId` 的直连回退，并为迟到完成的导入结果挂清理；新增 `discardUnpublishedSong(songs)` 通过 `SongLibraryStore.deleteSong()` 清理未发布音频副本/封面/歌词缓存；`added` 提前声明并在 finally 中按 `publishedToLibrary` 清理未发布结果；当前歌导入后检测到会话失效时先丢弃当前结果再返回。
  - 新增 `entry/src/test/AsyncTimeout.test.ets`（2 用例）并注册到 `List.test.ets`。

### 自动验证（最终）

- `scripts/gate.ps1`：exit 0。
  - `devecocli check arkts`：416 files，0 errors。
  - `devecocli check lint --incremental`：0 defects（干净工作区 0 files）。
  - `devecocli build`：BUILD SUCCESSFUL（exitCode=0）。
  - encoding：507 files，0 U+FFFD；invalidation：416 files，0 violation。
  - schema：8 tables aligned；silent catch：93 marked / 0 unmarked；V1/V2：416 files，0 violation。
- 全量单测：552/552（`Tests run: 552, Failure: 0, Error: 0, Pass: 552, Ignore: 0`），`hvigorw ... test` exit 0（原 550 + AsyncTimeout 2）。
- 全量 lint（`devecocli check lint --format json`）：Issues 27，Errors 0，Warnings 21，Suggestions 6，Files checked 15（与质量收口基线一致）。
- 工作区：除未跟踪 `.ai/evidence/`（历史截图，不提交）外无未提交改动。
- 本轮提交链：`cbe4f7c`（基线）→ `3312c6b` → `dd14ae3` → `a901aad` → `e32d753`。

### 待人工验收（≤5 条）

1. 标签切换：快速连续切换多个分类标签后后台封面恢复不会被前一个定时器提前解除；离开 Index 页面时暂停状态恢复，重建后封面恢复仍正常。
2. 云同步恢复：模拟同步卡死/回前台/手动同步，旧同步被中止后新一轮同步能正常完成、不被迟到 `stopCloudSync` 误中止；开关禁用/启用正常。
3. 歌词另存为：当前歌曲歌词仍在加载时为当前或另一首歌执行另存为，当前歌曲歌词最终仍能正常显示，另存为歌词正常写入缓存；清缓存/退出时请求被取消。
4. 导入超时/中止：大文件导入超时后不复用同一 `songId` 启动回退双写；超时迟到完成或看门狗/会话复位后不残留未发布音频/封面/歌词文件，已发布歌曲不受影响，正常导入仍成功。
5. 回归抽查：上一轮 9 项高优先级修复的播放切换、曲库排序/封面、设置页销毁、云传输/同步、NAS 元数据场景仍正常。

## 模拟器验证（Pura X，本地 + WebDAV，2026-12-15，自动验证通过）

- 设备：Pura X（`127.0.0.1:5555`，API 26 Release，emulator）。覆盖安装保留既有 8 首曲库；未卸载/清数据/改签名/改系统设置；未改源码。
- 环境：本地音频位于 Download（用户已导入 8 首）；专用同步目录 `Download/NightSeaSyncTest`（用户放入 4 首）；WebDAV 使用用户提供的连接并保存为 `PuraX-Test`（凭据未落盘/未入提交/证据无密码明文）；通知权限已开通。
- 基线：`scripts/gate.ps1` exit 0（`check arkts` 416 files 0 errors；lint incremental 0 defects；build success；encoding 507 files 0 U+FFFD；invalidation 416/0；schema 8；silent catch 93/0；V1/V2 416/0）。`devecocli run --device 127.0.0.1:5555 --module entry` 安装启动成功，曲库 8 首保留。
- 证据目录：`.ai/evidence/emulator-verify-purax-20261215/`（未跟踪，不提交；约 135 个文件：`.png` 截图、`*.json` 关键 layout、`logs-*.txt` 日志）。

### 逐项结果

- **本地基础冒烟：pass**。8 首歌曲列表/封面显示；播放「新疆名歌」→ 暂停（进度保持 21375ms 不前进）→ 恢复 → 下一首「めぐる季節」→ 歌词页滑入（netease 定时歌词）→ 拖动进度 2:43→2:47 正常前进；返回曲库；强制停止重启后 8 首仍在。日志仅系统 AVSession 图像空 URI 提示；无应用级 ERROR/CRASH。
- **Slice 2 文件夹同步排序持久化：pass**。FOLDER 选择器选中 `NightSeaSyncTest`（4 首）后提示「音乐库已同步：新增 4 首」，曲库 12 首；设排序「名称」升序，顺序 Baby/Burning/Counting/Donde/Mustang/my long…。向专用目录加入新内容 `Bohemian Rhapsody - Queen.flac` 与重复内容 `CopyTest.flac`；同步后目录 5 首（重复内容按指纹跳过），曲库 13 首，Bohemian 插入名称升序正确位置，排序字段/方向保持；重启后 13 首顺序不变。移除专用目录中 Bohemian 副本（仅删该测试副本，Download 原文件保留）并同步：目录 4 首、曲库 12 首、Bohemian 消失；当前歌从被删的 Bohemian 自动切到同位置下一可见歌曲 Burning（第二遍 `removeSongsForFolderSync` 逻辑），截图确认 Burning 行绿色高亮+播放角标、迷你播放器/播放页标题 Burning、时长 4:02、歌词为 Burning 的 netease 命中结果；重启后仍 12 首且排序保持。
- **WebDAV / NAS 正常链路：pass（超时分支 limited）**。经导入菜单保存连接 `PuraX-Test`；测试连接成功（首次因输入把密码追加进用户名得到 401，修正后无错误；证据未记录凭据）。NAS 标签页出现（tab 栏横向滚动可见）；唯一连接自动进入根目录：文件夹 Music（hello.wav、second-tone.wav）与两首音频 `854932846_da2-1-192.mp3`、`Star Sky - Two Steps From Hell,Thomas Bergersen.flac`。FLAC 经系统元数据失败后走 tag fallback 成功（title/artist/album/duration 330579/cover=1）；刷新后行内显示 Star Sky / Two Steps From Hell/Thomas Bergersen - Battlecry 与内嵌封面；快速进出 Music/返回/下拉刷新/连续选歌后最终根目录元数据与封面正确、无旧任务覆盖；后续 mp3/Star Sky 元数据与封面均可补全（mp3 无标签保持文件名/未知歌手）。在线播放 Star Sky：`Audio state=initialized→prepared→playing`，进度前进，内嵌封面 artwork ready 并写播控元数据；歌词后续 netease 命中。下载并导入 Star Sky：`Import file 1/1 done added=1`、`RDB saveSongs: 13 rows`、`batch done elapsed=314ms`，本地曲库 13 首且迷你播放器可继续播放；再导入根目录 mp3：`RDB saveSongs: 14 rows`、`batch done elapsed=165ms`。
  - 观察（未修复，待评估）：首次进入/从 Music 返回根目录后，FLAC 元数据解析成功但列表标题/封面未即时回显，下拉刷新后立即显示正确；`onMetadata`/`notifyNasMetadataRow` 在 NAS 根连接路径的即时行刷新时序建议后续排查。快速切换后的最终正确性与无陈旧写入仍通过。
  - 超时分支（8s/15s/20s）未制造服务端延迟，未复现；依据 Slice 7 代码与 gate。
- **Slice 1 共享封面版本：limited**。曲库行/迷你播放器/播放页/歌词页封面显示正常（Star Sky 内嵌封面、Burning 等），但本地数据无可替换同路径封面的触发条件，未复现同路径封面更新后的 `coverVersion` 刷新；依据代码检查。
- **Slice 10 快速切标签/销毁：pass（精确重叠竞态 limited）**。hdc 快速点击（约 100ms 间隔）在 歌曲/歌单/文件夹/歌手/专辑 间切换 10 次后停止：曲库 14 首正常、界面响应、无崩溃/ERROR；再次快速切换后立即强制停止并重启，曲库 14 首恢复，文件夹页显示 NightSeaSyncTest 4 首/音乐 10 首，切标签正常。精确 350ms 定时器重叠需云端封面恢复队列触发，本地未复现，依据代码检查。
- **Slice 12 歌词另存为隔离：pass**。
  - 有歌词路径：Mustang cabriolet 行菜单「另存为」→ 系统保存面板显示「将 2 项文件保存至 NightSeaSyncTest」→ 确认返回 2 个 URI，`Save save picker returned 2 uri(s)`（音频 + `.lrc`）。
  - 真并发路径：选中无标签本地曲目 `854932846_da2-1-192`（由 NAS 下载导入），用搜索过滤至首行后以 `hdc shell uitest uiInput click` 快速执行 播放→更多→另存为。日志显示主歌词检索与另存为独立检索并发交错：主检索 `netease miss / qq no result` 约 00:27:25.1，另存检索 00:27:26.2 开始并同样走 netease/qq/lrclib；另存检索结束后打开保存面板（「将文件保存至 NightSeaSyncTest」，仅音频），主检索仍在 00:27:26.890 正常收尾 `854932846_da2-1-192: miss, networkFailed=false`，未被取消。确认保存返回 1 个 URI（音频）。`ensureLyricsForSave` 独立 `saveService` 隔离验证通过。
- **Slice 13 导入正常/超时：正常 pass，超时 limited**。正常导入路径通过文件夹同步新增（Bohemian 1 首）、重复内容去重跳过、NAS 下载导入（Star Sky、mp3）及连续多次导入；`Import batch done` 正常、门闩连续可用。120s/180s 超时路径未准备超大慢速文件，未在模拟器复现；依据 `AsyncTimeout.test`（2 用例）与 552 全量单测。
- **Slice 5 设置/窗口生命周期本地冒烟：pass**。打开设置 Sheet → 滚动至存储区 → 打开「音乐文件夹」子面板并返回 → 打开「NAS连接管理」子面板并返回 → 关闭设置回到曲库；搜索输入唤起键盘后系统返回键收起键盘；旋转屏幕到 2120x1320 横屏再恢复 1320x2120 竖屏，曲库 14 首与迷你播放器保持正常；无崩溃/重复监听/迟到状态。华为账号登录/同步销毁异步路径无法验证（账号不可用）。
- **歌单与基础页面**：切到歌单 Tab 显示 我的收藏 0 首 / 新建歌单，切回歌曲正常；无异常。
- **未验证（not_verified）**：Slice 3 投播停止竞态（无投播设备）；Slice 4 云端 only 切歌；Slice 6 云传输单飞；Slice 7 超时分支；Slice 8 云歌单待删队列；Slice 9 云变更监听；Slice 11 云同步中止等待；Slice 5 云端异步销毁部分；多设备同步。原因：模拟器无法登录华为账号/无投播设备/单模拟器。已有 gate 与 552 单测覆盖作为依据。

### 日志与收尾

- 最终 `devecocli log --level E --bundle-name com.mkdir800.nightsea` 无输出；`--crash` 返回 `No crash logs found for bundle 'com.mkdir800.nightsea'`。过程日志中的 `AVSession` / `AVMetadataHelper` 等 E 行为系统侧提示（无封面/元数据格式不支持），不属于应用崩溃/异常。
- 模拟器保持运行，应用停在歌曲曲库页（14 首，当前本地曲目 `854932846_da2-1-192`）；Download 原文件未删除，只增删了 `NightSeaSyncTest` 内测试副本及保存的测试副本（后续可由用户清理）。
- 本次无源码改动；仅文档记录与 `.ai/lessons.md` 更新。

## 修复：NAS 元数据行即时回显（2026-12-16，已完成，自动验证通过）

### 根因（代码路径 + 模拟器证据）

- `WebDavOnlineMetadataController.load()` 在 FLAC tag fallback + 封面保存成功后调用 `host.onMetadata`，`IndexBrowseController.onMetadata()` 中 `NasLibraryAdapter.applyMetadata()` 实际已原地更新 `songById` 的 `Song` 字段并写入 `metadataCache`（证据：同路径下拉刷新不再触发 tag fallback，仅重建 `Song` 对象回填即显示正确）。
- UI 不刷新：`Song` 是普通类（无 `@ObservedV2/@Trace`）；`CategoryDetailView` 的 LazyForEach key `${mode}-${song.id}-${index}-${languageVersion}-${layoutEpoch}` 与 `Song` 引用均不变；行由 `@Builder SongItem(song)` 按值传对象生成，`SongEntryView` 的 `title/artist/album/coverPath` 参数闭包不读取任何随元数据变化的 @Trace 状态，`notifyRange(index,index)`→`onDataChange(index)` 不会重新求值重渲染。置脏 300ms 校正路径的 `setItemsIfChanged` 也因元素引用相同返回 `false`，随后 `notifyRange` 同样无效；只有下拉刷新/切换目录触发 `setItems`→`onDataReloaded` 才重建行。

### 实现（`2cb65d3`）

- `viewmodel/LibraryViewState.ets`：新增 `@Trace nasMetadataRevision: number = 0`（NAS 元数据回写版本）。
- `pages/index/IndexBrowseController.ets`：`onMetadata` 在 `nasAdapter.applyMetadata(...)` 成功后自增 `this.state.nasMetadataRevision`；保留 `notifyNasMetadataRow` 与 300ms 校正路径（数据源持有旧对象时仍由 `setItems` 替换）。
- `pages/index/components/LibraryPageView.ets`：向 `CategoryDetailView` 传 `contentRevision: mode === LibraryView.NAS ? this.state.nasMetadataRevision : 0`。
- `pages/index/components/CategoryDetailView.ets` / `SongEntryView.ets`：新增 `@Param contentRevision`；在 `SongItem(song)` 的 `SongEntryView({...})` 参数中传入，使版本变化时参数更新闭包重新读取同一 `Song` 引用的最新 `title/artist/album/coverPath`，仅变化参数触发目标行局部重渲染；LazyForEach key、顺序、滚动位置与对象身份保持不变。

### 自动验证与模拟器复验

- `scripts/gate.ps1`：exit 0（`check arkts` 416 files 0 errors；lint incremental Errors 0；build BUILD SUCCESSFUL；encoding 507 files 0 U+FFFD；invalidation 416/0；schema 8 aligned；silent catch 93 marked / 0 unmarked；V1/V2 416/0）。
- 单测：552/552（Tests run: 552, Failure: 0, Error: 0）。
- Pura X（`127.0.0.1:5555`，保留既有数据与 `PuraX-Test` 连接）覆盖安装实测：
  - 重启后切入 NAS 标签，根目录 FLAC tag fallback 成功（`00:47:23.316 tag fallback ext=flac found=true ... cover=1`），不做下拉刷新，layout/截图立即显示 `Star Sky` / `Two Steps From Hell/Thomas Bergersen - Battlecry` 及内嵌封面；`854932846_da2-1-192.mp3` 行保持文件名/未知歌手。
  - 进入 `Music` 后系统返回根目录（metadataCache 清空重取，`00:47:55.700` 再次 tag fallback），不刷新立即显示正确元数据；行顺序不跳动。
  - `devecocli log --level E --bundle-name com.mkdir800.nightsea --from 2m` 无应用级 E 日志；`--crash` 无崩溃记录。
- 证据目录：`.ai/evidence/nas-metadata-immediate-refresh-20261216/`（未跟踪，不提交：截图、layout JSON、tag fallback 日志）。

## 新增功能：上传到 NAS（2026-12-16，已完成 `f879f30`）

### 实现

- `service/webdav/WebDavUploadRules.ets`：纯规则 `isNasUploadableSong` / `filterNasUploadableSongs` / `filterNasUploadableIds`、`webDavSafeUploadName` / `webDavUploadSourceName`（沙箱 `<songId>.<ext>` 时优先原始 sourcePath 文件名）、`uniqueWebDavUploadName`（大小写不敏感，扩展名前追加 ` (1)` 序号）、`webDavUploadContentType`、`joinWebDavRemotePath`、`isValidWebDavFolderName`；新增 `entry/src/test/WebDavUploadRules.test.ets` 6 条并注册 `List.test.ets`。
- `service/webdav/WebDavClient.ets`：新增原始 `put(remotePath, ArrayBuffer, contentType, onProgress, isCancelled)`（HTTP PUT + `extraData` 二进制、`dataSendProgress`、读超时 120s、自签名 `remoteValidation:'skip'`、关闭时 destroy 中止）与 `createDirectory(remotePath)`（POST + `customMethod:'MKCOL'`，200/201 成功、405 已存在返回 false）。
- `service/webdav/WebDavUploadService.ets`：`WebDavUploadRequest/Result` + 顺序上传；逐首通过 `SongSourceService.ensureAccess/openReadOnly` + `fileIo` 读入完整 `ArrayBuffer`，上传后释放；支持进度回调、单首失败继续、取消标记与取消位置；不触碰 UI 状态。
- `service/webdav/WebDavUploadController.ets`（`@ObservedV2`）：连接列表 → 目录浏览（仅文件夹）→ 新建文件夹（MKCOL 后进入）→ 上传进度/取消；代际 `session/connectToken` 防迟到结果；后台任务 `retain/releaseOnDemandTransfer`；`handleBack` 目录/连接层级返回；`dispose` 中止请求并释放资源。
- 弹层与入口：
  - `SheetKind.NAS_UPLOAD = 17`；`SheetSession.uploadSongIds`（关闭其他面板转打开时保留，`closedKind===NAS_UPLOAD` 时清空）；`IndexSheetPresenter` LARGE 高度与返回回调 `handleNasUploadBack`。
  - 新增 `pages/index/sheets/webdav/NasUploadSheet.ets`（连接列表、目录浏览、新建文件夹内联表单+键盘 inset、底部目标与上传按钮、进度条与取消）；`SheetHostView` 分支与参数；中英文 `nas_upload_*` 资源。
  - 单首：`SongActionSheet` 本地歌曲「上传到 NAS」+ `SongActionController.uploadNas()`。
  - 批量：`ManageBar` 增加「上传NAS」（本地可上传数量为 0 时置灰）、`SelectionActionController.uploadNas()`、`LibraryPageView` 新增 `nasUploadAvailable`/计数与回调。
  - `IndexAssembly` 持有 `nasUpload` 控制器与宿主：`nasUploadAvailable()`、`openNasUpload()`、`onUploadFinished`（Toast 汇总、关闭面板、若停留在目标目录则 `IndexBrowseController.onNasUploadFinished()` 刷新）。
- 已知限制/说明：`@ohos.net.http` 无流式原始 PUT 请求体，上传需整首读入 `ArrayBuffer`（每次仅一首，超大文件有内存峰值）；取消为尽力中止，服务端可能已提交正在发送中的完整文件；不自动上传 `.lrc`/封面；不上传 `onlineOnly`/`cloudOnly`；请求失败/不支持的 MKCOL/PUT 走既有错误分类 Toast。

### 自动验证

- `scripts/gate.ps1`：exit 0（`check arkts` 420 files 0 errors；lint incremental Errors 0；build BUILD SUCCESSFUL；encoding 512 files 0 U+FFFD；invalidation 420/0；schema 8 aligned；silent catch 96 marked / 0 unmarked；V1/V2 420/0）。
- 全量单测：558/558（Tests run: 558, Failure: 0, Error: 0；原 552 + `WebDavUploadRules` 6）。
- Pura X 模拟器（`127.0.0.1:5555`，保留既有数据；登录框/连接凭据未写入证据）：
  - 单首：歌曲行「更多」出现「上传到 NAS」；面板列出 `PuraX-Test`，连接后进入根目录；「新建文件夹」输入 `NightSeaUploadTest` 后 MKCOL 成功并进入新目录；上传 1 首（Baby, I Love You）完成后自动关闭并回到曲库，NAS 根出现 `NightSeaUploadTest`，目录内显示解析后的标题/歌手（`Baby, I Love You (LP版)` / `Ramones - End of the Century`）。
  - 自动重命名：重复上传同一首到同目录后该目录出现 2 条同名行（未覆盖，生成唯一远端名）；再次批量上传后为 3 条 Baby + 1 条 Burning，证明批内/跨批均重命名。
  - 批量：多选管理栏显示「收藏/加入歌单/上传NAS/屏蔽/删除」无重叠；选择 2 首后点「上传NAS」→ 目标确认按钮显示「上传 2 首到此处」，上传中布局显示「正在上传 2/2」「50%」「取消上传」。
  - 取消：批量上传瞬间点「取消上传」→ Toast「已取消上传」、面板关闭；服务端可能保留已在途的完整文件（目录由 4 项变为 5 项），无崩溃；返回/再次打开正常。
  - 返回层级：面板内从子目录系统返回到根目录、再返回到连接列表、再返回关闭面板均正常。
  - 日志：`devecocli log --level E --bundle-name com.mkdir800.nightsea` 无应用级 NightSea 异常（仅系统组件提示）；`--crash` 无崩溃记录。
- 证据目录：`.ai/evidence/nas-upload-20261216/`（未跟踪，不提交：关键 layout JSON 与日志）。
- 模拟器远端 `PuraX-Test` 根目录留下测试目录 `NightSeaUploadTest`（内含 5 个测试音频文件），待用户按需清理。

## 管理栏合并上传按钮与目标菜单（2026-12-16）

### 实现

- 新增 `common/library/ManageUploadRules.ets`：`ManageUploadAction { NONE, DIRECT_CLOUD, DIRECT_NAS, OPEN_MENU }` 与纯函数 `resolveManageUploadAction(cloudAvailable, cloudUploadableCount, nasAvailable, nasUploadableCount)`；两个目标都已配置时返回 `OPEN_MENU`（即使某一项目前可上传数量为 0，菜单中该项置灰），仅一个目标配置且可用时直达，均不可用返回 `NONE`；新增 `entry/src/test/ManageUploadRules.test.ets` 4 条并注册 `List.test.ets`。
- `components/library/ManageBar.ets`：原「上传云端」「上传NAS」两个操作项合并为单个「上传」按钮（图标 `upload`、文案 `manage_upload_short`），点击由 `resolveManageUploadAction` 决定：直达云端 / 直达 NAS / 打开菜单；菜单使用与播放页「更多」一致的 `bindPopup`（`Placement.Top`、`enableArrow:false`、`autoCancel:true`、`mask:true`、`popupColor: Theme.CARD_SOLID`、`backgroundBlurStyle: BlurStyle.NONE`、`radius: Theme.R_CARD`、`shadow: ShadowStyle.OUTER_DEFAULT_MD`、`targetSpace: 8`），内容为横向图标按钮（44×44、图标 22vp、间距 4、padding 6）：云端 `cloud-arrow-up`（新文案 `cloud_audio_upload_to_cloud` 上传到云端/Upload to cloud）、NAS `externaldrive-3`（复用 `nas_upload_song`）；不可用项降透明度并阻止点击；`@Local uploadMenuVisible` + `@Monitor` 在选中数量/可上传数量/可用性变化时关闭菜单，`aboutToDisappear` 复位；菜单项使用无参 `@Builder` 直接读取组件状态，避免 `@Builder` 按值参数不刷新。
- i18n：`base`/`en_US` 新增 `manage_upload_short`（上传/Upload）、`cloud_audio_upload_to_cloud`（上传到云端/Upload to cloud）；保留 `nas_upload_short` 与 `cloud_audio_upload_short` 资源不删。

### 自动验证

- `scripts/gate.ps1`：exit 0（`check arkts` 421 files 0 errors；lint incremental Errors 0；build BUILD SUCCESSFUL；encoding 514 files 0 U+FFFD；invalidation 421/0；schema 8 aligned；silent catch 96 marked / 0 unmarked；V1/V2 421/0）。
- 全量单测：562/562（Tests run: 562, Failure: 0, Error: 0, Pass: 562, Ignore: 0；原 558 + `ManageUploadRules` 4），`hvigorw ... test` exit 0（运行前需设 `DEVECO_SDK_HOME`）。
- 模拟器/真机 UI 验证未执行（按用户此前偏好取消测试；且模拟器无法登录华为账号，`cloudUploadAvailable=false`，双目标弹出菜单需真机人工验收；仅 NAS 场景与单按钮布局待验收）。

## 随机播放逻辑修复（2026-12-16）

### 实现

- 队列随机：`PlaybackQueue` 新增 `invalidateShuffle()` 清空 `shuffleOrder`/`shuffleVersion`，在 `setIds`、`clear`、`clearByUser` 时调用，重播同一歌单或重建队列必定重新洗牌；`PlaybackPreferencesController.setPlayMode(SHUFFLE)` 在重建曲库随机顺序的同时，经新增的 `PlaybackPreferencesHost.invalidateQueueShuffle` → `PlaybackHostContext` → `PlaybackHosts` → `PlayerViewModel` 调用 `queue.invalidateShuffle()`，切回随机模式重新生成队列随机顺序（曲库增删/排序仍只重建曲库随机顺序）。
- 曲库随机边界：`LibraryShuffle.stepIndex` 在 `currentIndex < 0` 时按 `start = step >= 0 ? -1 : 0` 起步，与 `peekIndex` 对齐，修复无当前曲时 `step=-1` 跳过随机排列末项及 rebuild 分支偏移。
- 在线（NAS）随机：`OnlinePlaybackQueue` 新增洗牌袋 `shuffleOrder`（song id 列表）+ `shuffleDirty`，`setSongs`/`clear`/`remove` 失效；`shuffleTarget(step)` 以当前曲 id（含 detached 曲）定位游标，按 `step` 环绕并跳过当前曲（单曲队列返回自身）；`peek(SHUFFLE)` 直接复用该计算，`next(SHUFFLE)`/`previous(SHUFFLE)` 基于同一随机排列步进并更新 `index`/清理 detached；删除 `randomOther()`。一轮洗牌内不重复，`previous` 回到实际上一首，预览与实际切歌一致；移除当前曲会重新洗牌（与本地队列一致）。

### 自动验证

- `scripts/gate.ps1`：exit 0（`check arkts` 421 files 0 errors；lint incremental Errors 0；build BUILD SUCCESSFUL；encoding 514 files 0 U+FFFD；invalidation 421/0；schema 8 aligned；silent catch 96 marked / 0 unmarked；V1/V2 421/0）。
- 全量单测：568/568（Tests run: 568, Failure: 0, Error: 0, Pass: 568, Ignore: 0；原 562 + 6），`hvigorw ... test` exit 0。
- 新增用例：`PlaybackQueue` 1 条（`setIds`/`invalidateShuffle`/`clear`/`clearByUser` 使随机缓存失效）；`LibraryShuffle` 1 条（无当前曲时 `stepIndex(±1)` 与 `peekIndex(±1)` 一致）；`OnlinePlayback` 4 条（随机预览与 next/previous 一致且 previous 回到原曲；一轮遍历不重复且回起点；首尾边界预览回绕；单曲队列重复自身）；`PlaybackPreferencesController` 补充队列随机失效计数（仅切入 SHUFFLE 时 +1）。
- 模拟器/真机 UI 未执行（纯导航逻辑修复，以单测覆盖）。

## 随机播放随机起始歌曲（2026-12-16）

### 实现

- `LibraryShuffle.ets` 导出 `pickShuffleStartIndex(playable, roll)`：以随机起点在 `[0, total)` 循环扫描并返回首个可播歌曲下标，空列表或全不可播返回 `-1`。
- 本地首次播放：`PlaybackNavigator.firstPlayIndex()` 在非随机模式返回 `0`（保持原行为），随机模式下：队列非空时用 `queue.nextShuffleId(1, '', getQueueSignature(), playable)` 取洗牌袋首个可播项下标；队列为空时对曲库构造 `!isBlocked && !cloudOnly` 可播数组并调用 `pickShuffleStartIndex`；`PlayerViewModel.toggle()` / `resume()` 的 `currentIndex < 0` 分支改用该下标，不再固定 `playIndex(0)`。
- 本地「全部播放」：`PlayerViewModel.playSongs(songs)` 在随机模式下对传入列表按 `indexOfId >= 0 && !blocked` 构造可播数组并随机取起始歌曲，其余模式仍从 `songs[0]` 开始；队列由 `applySongQueue` 设置并失效随机缓存，下一首按当前曲继续洗牌袋顺序。
- NAS 在线「全部播放」：`OnlinePlaybackController.playNasOnlineAll(songs)` 在随机模式下按 `song.onlineOnly` 可播数组随机选起始曲，其余模式从 `songs[0]` 开始；`PlayerViewModel.playNasOnlineAll` 转发，`IndexBrowseController.playDetailAll()` NAS 分支由 `playNasOnline(songs, songs[0].id)` 改为调用该方法。显式点选单曲（`playSongsFrom`/`playPlaylistSong`/`playSongById`/在线点选）保持不变。

### 自动验证

- `scripts/gate.ps1`：exit 0（`check arkts` 421 files 0 errors；lint incremental Errors 0；build BUILD SUCCESSFUL；encoding 514 files 0 U+FFFD；invalidation 421/0；schema 8 aligned；silent catch 96 marked / 0 unmarked；V1/V2 421/0）。
- 全量单测：573/573（Tests run: 573, Failure: 0, Error: 0, Pass: 573, Ignore: 0；原 568 + 5），`hvigorw ... test` exit 0。
- 新增用例：`LibraryShuffle` 1 条（`pickShuffleStartIndex` 固定 `roll` 的起点/回绕/边界/空与全不可播）；`PlaybackNavigator` 4 条（非随机返回 0；随机跳过 cloudOnly 首曲返回随机可播项；全不可播返回 -1；随机且队列非空时返回队列随机首个可播歌曲下标）。
- 模拟器/真机 UI 未执行（纯起始选择逻辑，由单测覆盖）。

## 审计：性能、冗余与复用（2026-12-16）

- 新增 `docs/performance-redundancy-audit.md`：基于 `master @ c96abdd` 的静态代码审查，记录运行效率问题（P-1～P-17：滚动/渲染期重复全库派生、歌单摘要按行重建、批量收藏/屏蔽 O(n²) 与逐首写库、云封面推送跳过判断过晚、统计/进度落盘放大、主线程同步 IO、排序比较器重复计算、拼音缓存全清抖动、歌词/列表渲染与 LazyForEach key 等）、冗余实现（R-1～R-11）、可复用模块/函数（U-1～U-8）、未使用/可收窄导出（D-1 8 个零调用 public 方法、D-2 候选）与后续 5 个实施切片。
- 性质：仅审计文档，不改业务代码；未做真机 Profiler/UI 测试。
- 自动验证：未运行 gate/单测/模拟器（无源码/资源变更）；文档编码与引用行号人工复核。

## 性能/冗余整改实施（2026-12-16）

### 已完成切片

- Slice 1（`8581c43`、Slice 1b、`277a3f2`）：抽取 `common/HashUtil.ets`（`fnv1aString/fnv1aBytes/formCardHash`）、`ArrayUtils.ets`（`shuffledCopy/sameArrayItems`）、`RemotePath.ets`、`AudioFormats.ets`，并统一 WebDAV 错误映射、端口/路径处理、音频扩展名/MIME、封面缓存键、UUID、`RdbUtils.runInTransaction`、`FileUtil.removeFileQuiet`、`Debouncer`；新增/扩展对应单测。
- Slice 2（`63797af`、`5a141a1`）：`SongRemovalMath.splitSongsByIds` 改 Set；新增 `PlaylistBatchRules`（`collectAddableSongIds/partitionSongIds`）与 `BlocklistBatchRules`（`collectNewBlockedIds`）；`PlaylistController` 批量成员读写与索引，`BlocklistController.blockSongs` 批量屏蔽一次处理队列/当前曲，`PlayerViewModel.likeSongs`/`SelectionActionController` 批量收藏/屏蔽。
- Slice 3（`26e44d7`、`0ac477f`、`d026473`）：滚动/字母索引直读 `groupSources/playlistsSource/detailSources`；新增 `LibraryGridLayout`、`rootGridLayout`、`RootRenderState` 与 `LibraryRootContent`；`PlayAllHeader` 改为 count/titleOnly 派生、`IndexListPresenter.playAllCountForView` 不构造歌单；新增 `PlaylistsViewItem`、`playlistSummary`；新增 `DetailViewData`/`detailSnapshot` 快照与 `CategoryDetailView` 单入口；新增 `BoundedStringCache`、`PinyinHelper.normalizeQuery/matchesNormalized`、`matchesSongQueryPrepared` 与查询预归一化。`PinyinHelper.raw` 兜底：转换结果为空时保留原文小写，避免部分环境空转换导致索引为空。
- Slice 4（`b441a21`、`ae70eb3`、`faa9191`）：`CoverMetadataStore` 来源 Map 索引；`CoverFileStore.cloudCoverPath`；`CloudCoverController` 按封面文件 size+mtime 缓存准备结果；`CoverController.refreshMissingCovers(includeMissed, trustExistingPaths)`，启动延迟任务 trusted；`PlayStatsController` 传递单曲 id；`CloudLibraryController.pushSongMetaForSong` 5 秒合并增量；`CloudUploadQueue`/`CloudSongMetaStore` 支持 `partial` 并新增 `mergeOwnedSongKeys`；`PlaybackProgressController` 去重写；`FormCardService` 文件戳缓存且写入同步更新缓存；`LyricsCacheStore` 内存索引 + 400ms 合并落盘 + `flushIndex()`，`CacheService.flush/flushSync` 触发落盘；`SongSorting` 预取统计值、歌单名比较预计算显示名。
- Slice 5（`875ca2b`、`edabf96`、`d351bc1`、`d24251e`、`2931108`）：歌词页 `LazyForEach` + `LyricLineView` 并移除 `currentLyricIndex` 传参；`CategoryDetailView`/`GroupSongsSheet`/`LyricsApplySheet` 稳定 key（封面变化用 `coverVersion` monitor reload）；`CoverArt` 缓存命中版本变化短路 + `CollectionRow/Card` 启用 `deferLoad`；新增 `MorphState`（`@ObservedV2`）与 `CoverMorphOverlay`，Index 不再读取 morph；收藏 id Set 版本索引、云下载 O(1) `AppUiState.isCloudAudioDownloading`、非当前行播放态短路；清理队列计数镜像、选择 revision、屏蔽名单/文件夹计数缓存（新增 `FolderSongCounts` 纯函数+单测）、NAS 上传目录缓存、云音频选择 Set 与按钮派生计数、WebDAV 连接 List 直出、`playFromList` 使用 `indexOfId`、`CoverController` Set/Map 与批量释放封面路径。

### 未完成 / 待人工

- Slice 5.7 部分完成：新增 `common/Dialog.ets`（`showConfirmDialog`）替换 15 处两按钮确认弹窗（3 按钮的移除文件夹弹窗保留原样）；新增 `common/FavoritePop.ets` 统一播放页/歌词页/歌曲行/歌曲卡片心形弹跳；`SongPickerEmptyState` 合并搜索空态分支；`NasUploadSheet` 两处空态改用 `EmptyStateView`。`SheetButtonRow`、`SheetTextField`、`WebDavConnectionRow` 未抽取（WebDAV 表单/登录框样式差异大，需人工视觉验收后单独实施）。
- 真机/人工验收待执行：桌面卡片歌词与快照、歌词缓存重启/清缓存、进度恢复、云封面/云元数据 partial 同步（模拟器无法登录华为账号）、各列表 tabs/二级页/滚动/字母/空态、歌词页长歌词/滚动/高亮/切歌/后台重建、morph 动画、收藏/下载状态、队列/屏蔽/文件夹/NAS 上传/云音频/WebDAV 列表、各确认弹窗与 Sheet 控件视觉。

### 自动验证基线

- 最终提交 `d24251e`（+ `2931108`）：`scripts/gate.ps1` exit 0（`check arkts` 435 files 0 errors；lint Errors 0；build BUILD SUCCESSFUL；encoding 537 files 0 U+FFFD；invalidation 435/0；schema 8 aligned；silent catch 86 marked / 0 unmarked；V1/V2 435/0）。
- 全量单测：613/613（原 573 + Slice 1 14 + Slice 2 10 + Slice 3 11 + Slice 4 3 + Slice 5 2），`hvigorw ... test` exit 0。

## 管理页上传目标半模态菜单（2026-12-16）

- 管理栏“上传”改为经 `SheetKind.UPLOAD_OPTIONS` 打开 `UploadTargetSheet`：标题“上传”，首行“上传到云端”（仅云同步可用时显示），其余行显示当前已保存 NAS 连接；云同步未启用且仅一个 NAS 连接时直接进入 NAS 上传面板并自动连接该连接。
- `ManageUploadRules` 移除 `DIRECT_CLOUD`：云同步未启用 + 单 NAS → `DIRECT_NAS`，其余可上传场景 → `OPEN_MENU`；`SelectionActionController.uploadNasToConnection` 传递目标连接，`NasUploadSheet.targetConnectionId` 在 `controller.open()` 后自动 `selectConnection`。
- `SheetSession` 保存上传菜单行可用状态与目标连接；`uploadTargetConnectionId` 按既有约定不在 `clearAfterDismiss` 中清空，仅 `NAS_UPLOAD` 关闭时清空，保证菜单关闭后排队重开 NAS 面板时目标连接不丢失。
- 自动验证：`scripts/gate.ps1` exit 0（438 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 540 0 U+FFFD；invalidation 438/0；schema 8 aligned；silent catch 86/0；V1/V2 438/0）；全量单测 614/614（`ManageUploadRules` 扩展为 5 条，`IndexSheetPresenter` 增加 `UPLOAD_OPTIONS` 高度断言）。
- 人工验收待执行：管理页进入上传菜单/隐藏云端行/单 NAS 直达自动连接/多 NAS 行选择自动连接/禁用态与无障碍视觉。

## 歌曲更多菜单上传入口合并（2026-12-16）

- 新增 `common/library/UploadTargetRules.ets`：`UploadTargetKind`（NONE/CLOUD/NAS/BOTH）、`resolveUploadTargetKind`、`uploadTargetIconName`；`ManageBar` 与 `SongActionSheet` 共用同一图标规则（云端 `cloud-arrow-up`、NAS `externaldrive-3`、两者/回退 `upload`）。
- `SongActionSheet` 将“上传”和“上传到 NAS”两行合并为单行：仅云端显示“上传到云端”，仅 NAS 显示“上传到 NAS”，两者皆可显示“上传”，都不可用隐藏；两者皆可时打开 `UPLOAD_OPTIONS` 上传目标菜单，`SheetSession.uploadMenuSongId` 区分歌曲来源与管理栏多选来源。
- `SongActionController.uploadNasToConnection` 与 `SongActionHost.openNasUpload(songIds, connectionId)` 支持单曲 NAS 上传带目标连接；目标菜单选云端走单曲云上传，选 NAS 连接关闭后排队重开 `NAS_UPLOAD` 自动连接。
- 自动验证：`scripts/gate.ps1` exit 0（439 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding/invalidation/schema/silent catch/V1V2 全通过）；全量单测 616/616（新增 `UploadTargetRules` 2 条）。
- 人工验收待执行：歌曲更多菜单四种上传目标分支的文本/图标/点击行为，以及两者皆可时目标菜单→云端/NAS 连接跳转。

## 播放页更多菜单上传入口合并（2026-12-16）

- `PlayerMenu` 将云端/NAS 两个上传图标合并为一个，复用 `UploadTargetRules`：仅云端 `cloud-arrow-up`（无障碍“上传到云端”），仅 NAS `externaldrive-3`（“上传到 NAS”），两者皆可 `upload`（“上传”并打开 `UPLOAD_OPTIONS` 目标菜单），都不可用或在线播放不显示。
- `PlayerTopBar`/`Index` 接线 `onMenuUploadMenu`，`IndexSheetRouter.uploadPlayerMenuTargets(cloudEnabled, nasEnabled)` 设置 `uploadMenuSongId = song.id` 并打开目标菜单；单曲回调复用既有 `SheetHostView` 分支（云端 `songActions.uploadCloud()`、NAS `uploadNasToConnection` 自动连接）。
- 自动验证：`scripts/gate.ps1` exit 0（439 files 0 errors；lint Errors 0；build SUCCESSFUL）；全量单测 616/616。

## 删除歌曲信息调试信息页面与入口（2026-12-16）

- 删除 `components/SongDebugDialog.ets` 与 `service/SongIdDebugService.ets`；`SongInfoSheet` 移除标题五连击入口（`onTitleTap`/计数/定时器/`debugController`）与 `contentHash` 参数；`SongInfoPresenter` 移除 `debugInfoText`/`schemeText`/`idFormatText`；`SheetHostView` 移除调试传参；`Timing.ets` 移除 `DEBUG_TAP_RESET_MS`；中英文字符串各移除 12 个调试键。
- 自动验证：`scripts/gate.ps1` exit 0（437 files 0 errors；lint Errors 0；build SUCCESSFUL）；全量单测 616/616；残留引用检索无命中。
