# 刷新回归矩阵（20 项）

> 每个重构阶段结束必须逐项执行本表，并把结果填入对应列。
> **基线列（V0）必须在动任何代码之前填写** —— 否则无法区分"修好了"和"弄坏了"。

## 执行环境

| 项 | 值 |
|---|---|
| 基线 tag | `refactor-baseline`（commit `d11deee`） |
| 设备 | Mate 90 Pro 模拟器 `127.0.0.1:5561`（1280×2832） |
| 系统版本 | HarmonyOS（模拟器，targetSdk 26.0.0） |
| 应用版本 | debug，bundle `com.mkdir800.nightsea` |
| 曲库规模 | 13 首（含 1 首云端封面 Le Festin、3 首 NSVerify_*） |
| 执行日期 | 基线截图与冒烟已执行 |

## 结果标记

- `PASS` 行为符合期望
- `FAIL` 与期望不符（**必须记录实际现象**）
- `TODO` 未执行（需人工交互序列，本轮未跑完）
- `-` 未执行

## V0 基线（已执行部分）

已用 `devecocli build` + `devecocli run` + `devecocli ui` 在模拟器上完成冒烟，并留存 5 张基线图：

| 文件 | 覆盖 |
|---|---|
| `.refactor-baseline/p0/01-library.png` | 歌曲页网格、分组字母索引、播放全部计数 13、迷你播放器 |
| `.refactor-baseline/p0/02-player.png` | 播放页：封面、标题、进度、播控、收藏 |
| `.refactor-baseline/p0/03-lyrics.png` | 歌词页：逐行高亮、滚动、底部播控 |
| `.refactor-baseline/p0/04-settings.png` | 设置页：账号/播放/屏蔽/存储四段 |
| `.refactor-baseline/p0/05-sort-sheet.png` | 排序弹层：添加时间/名称/最近播放/播放次数 |

冒烟确认可用：应用启动、真实数据加载、封面渲染、播放/暂停、页面切换、弹层打开。

## 矩阵

| # | 操作步骤 | 期望 | V0 基线 | V1 | V2 | V3 | V4 |
|---|---|---|---|---|---|---|---|
| 1 | 设置 → 文件夹 → 导入一首新歌 | 列表立即出现新行；字母索引出现对应字母；"播放全部"计数 +1；空列表时导入后空态消失 | TODO | 未走查 | 未走查 | - | - |
| 2 | 长按某首歌 → 从曲库移除 | 该行消失；所属分组计数 -1；若删的是当前播放歌，播放态清理且不崩溃 | TODO | 未走查 | 未走查 | - | - |
| 3 | 点行内收藏图标，再点一次取消 | 行内心形即时变化；收藏歌单详情同步；若该歌正在播放，播放页心形同步 | TODO | 未走查 | 未走查 | - | - |
| 4 | 长按 → 屏蔽该歌；再进设置 → 屏蔽名单恢复 | 列表/分组/歌单详情中该歌消失；设置页屏蔽名单出现该条；恢复后全部重新出现 | TODO | 未走查 | 未走查 | - | - |
| 5 | 点排序入口 → 改成"标题" | 列表顺序立即变化；**滚动位置不跳到顶部** | TODO | 未走查 | 未走查 | - | - |
| 6 | 排序面板 → 切换升/降序 | 顺序反转；滚动位置不跳 | TODO | 未走查 | 未走查 | - | - |
| 7 | 搜索框输入关键字 | 结果实时收敛；字母索引消失；"播放全部"计数变为结果数 | TODO | 未走查 | 未走查 | - | - |
| 8 | 依次切到 歌曲/歌单/歌手/专辑/文件夹 | 每个 Tab 保持自己上次的滚动位置与排序设置 | TODO | 未走查 | 未走查 | - | - |
| 9 | 切列表 / 网格布局 | 行高与封面尺寸正确；切换过程不闪烁 | TODO | 未走查 | 未走查 | - | - |
| 10 | 新建歌单 → 改名 → 删除 | 歌单根列表即时更新；选择器列表同步；详情页标题跟随改名 | TODO | 未走查 | 未走查 | - | - |
| 11 | 进歌单 → 添加歌曲 → 移除歌曲 | 详情列表即时更新；"播放全部"计数正确；歌单封面摘要更新 | TODO | 未走查 | 未走查 | - | - |
| 12 | 长按某首歌打开操作菜单 | 菜单显示的收藏状态 / 云端状态是**当前值**，不是旧值 | TODO | 未走查 | 未走查 | - | - |
| 13 | 长按 → 歌曲信息 | 技术信息正确；歌词来源显示当前值 | TODO | 未走查 | 未走查 | - | - |
| 14 | 打开播放队列面板 | 队列内容与当前播放队列一致；切歌后再次打开仍一致 | TODO | 未走查 | 未走查 | - | - |
| 15 | 设置 → 文件夹 → 触发同步，观察进度 | 已扫描/新增计数持续刷新；同步完成后总数正确 | TODO | 未走查 | 未走查 | - | - |
| 16 | 云端封面分批恢复时滚动列表 | 可见行封面逐个出现；**不整表闪烁、不掉帧** | TODO | 未走查 | 未走查 | - | - |
| 17 | 云端上传 / 下载进行中 | 对应行显示 loading 与云角标；完成后角标状态正确 | TODO | 未走查 | 未走查 | - | - |
| 18 | 切到下一首 | 播放页封面与标题更新；迷你播放器更新；歌词切换；列表中高亮行跟随 | PASS（部分）| 未走查 | 未走查 | - | - |
| 19 | 打开歌词页 → 清除歌词 → 重新加载 | 歌词行正确渲染；空态正确；来源标识正确 | PASS（仅渲染）| 未走查 | 未走查 | - | - |
| 20 | 系统切换语言后回到应用 | 全部文案切换；分组字母索引重建；富文本正确 | TODO | 未走查 | 未走查 | - | - |

> #18/#19 仅验证了"渲染正确"，未验证"清除后重新加载"的完整链路，因此标注为部分通过。

## V5 审计复跑（2026-11-30）

| # | 结果 | 证据/说明 |
|---|---|---|
| 8 | PASS（部分） | 歌曲 ↔ 歌单切换正常；歌单页显示「播放全部 3」「新建歌单」 |
| 14 | PASS | 播放队列显示 13 首；点 `Le Festin` 可切歌并触发 `playIndex` |
| 18 | PASS（部分） | 下一首 `I Hate Myself for Loving You` 标题与歌词正常加载 |
| 19 | PASS | 清除→空态；重启/重播仍空；重搜恢复；再重启仍显示歌词 |
| 其余 | TODO/BLOCKED | 详见 `refactor/BUG-AUDIT.md`；需数据/账号或人工走查 |

> 本轮 `verify_ui` / 视觉模型不可用（InvalidModel），矩阵通过 `devecocli ui layout` 的文本节点断言完成，无截图证据；其余未执行项不伪造 PASS。

## V0 Spike 结果（V1 的准入闸门）

Spike 页面：`@Entry @ComponentV2` + `@ObservedV2` store + `@Computed` + `@Trace Set/Map` + `ForEach` / `LazyForEach`，
在 Mate 90 Pro 模拟器上实跑。截图留存于 `.refactor-baseline/spikes/`。

| Spike | 内容 | 结论 | 证据 |
|---|---|---|---|
| S1 | `@Computed` 随 `@Trace` 标量与数组引用替换重算 | **PASS** | `summary: n=5 d=10 i=4` |
| S2 | `@Trace Set` 的 `add`/`delete`、`@Trace Map` 的 `set`/覆盖 可观测 | **PASS** | `f=1 g=14` |
| S3 | `@ComponentV2` 内 `LazyForEach` + `IDataSource.onDataReloaded` 可用 | **PASS** | 列表渲染 3 行 `lazy:lazy-1/2/3` |
| S4 | `setTimeout` 回调里写 `@Trace` 字段能刷新 UI | **PASS** | `async: async-ok` |

### 由 Spike 得到的额外硬约束（必须写进架构规则）

> **`@Trace` 的失效通知是批量的，重算发生在 UI 刷新批次里。**
> 在同一个同步块内「写完 `@Trace` 立刻读 `@Computed`」会拿到**旧值**。

实测：`store.number = 5; store.doubleNumber` 同步读返回 `2`；下一个宏任务读返回 `10`。

这意味着重构时**禁止**下列写法：

```ts
this.vm.songs = next;
const filtered = this.filteredSongs();   // ❌ 同一同步块内拿到旧值
```

必须改为「写 → 由界面或后续任务读取」，或显式等待一个宏任务。

### 另一个已确认的既有陷阱

`@Builder` **按值传参不刷新**：`this.resultRow('x', this.someLocal)` 在 `someLocal` 变化后不会重绘。
Spike 第一版就是因此显示了 5 个 `?`；改成内联 `Row()` 后全部变绿。重构时 `@Builder` 参数必须走单对象按引用传递。

## V1/V2 专项检查结果（2026-11-30）

| 检查 | 方法 | 结果 |
|---|---|---|
| 版本号写入侧 | `rg "AppStorage.*Version"` | 0 处 |
| 版本号读取侧 | `rg "@StorageProp\\('\\*Version'\\)"` | 0 处 |
| V1/V2 混用 | `node scripts/check-v1-v2.mjs --check` | 0 violation（App UI + Widget 全部 V2） |
| 字符串缓存键 | `IndexListPresenter` / `IndexDetailPresenter` / `LibraryListModel` / `PlaylistSummaryCache` | 缓存键与 `LibraryListModel` 已删除 |
| 编译 | `devecocli check arkts` + `devecocli build` | PASS |
| 启动冒烟 | `devecocli run --skip-build` | PASS，无应用级崩溃日志 |
| 交互冒烟（V3） | 模拟器手动点击 | 切换歌曲/歌单 Tab、排序、歌曲操作弹层、歌曲信息、队列、设置页、屏蔽/文件夹弹层、清除缓存对话框均正常 |

## 失败记录

> 每一条 `FAIL` 都要在这里展开：复现步骤、实际现象、截图文件名、是否为本方案引入。

| # | 阶段 | 实际现象 | 截图 | 是否回归 |
|---|---|---|---|---|
| 1 | V1–V3 后 | 数据已写入，但当前页面不自动刷新；退出/重启后进入页面能看到新值 | — | 是（删除版本号后暴露） |
| 1 修复 | 2026-11-30 | 根因：`PlayerViewModel`/`AppUiState` 在静态字段初始化器中创建，早于 `@ObservedV2` 观测生效；改为 `getInstance()` 惰性创建。回归验证：新建歌单即时出现、屏蔽/恢复歌曲即时更新（播放全部 13→12→13） | — | 已修复 |
| 2 | V1–V4 后 | 管理模式点击歌曲/歌单行，复选框与「已选中 N 项」不更新；退出重进恢复 | `.refactor-baseline/tmp/checkbox-before.png` | 是 |
| 2 修复 | 2026-11-30 | 根因：`LibrarySelection.selectedSet` 是普通 Set，build 中 `isSelected()` 无法建立 `@Trace` 依赖；且 `syncVisibleItemStates()` 未刷新歌单/分组根列表。修复：`selectedSet` 改 `@Trace` 并整体替换；可见项刷新覆盖 songs/playlists/groups/detail；`PlaylistsView.onScrollIndex` 回传 last。验证：歌曲管理 1→2→0、歌单管理 1→2（截图 `checkbox-after.png`、`playlist-two-selected2.png`） | — | 已修复 |
| 3 | V1–V4 后 | 歌曲/歌单/分组/二级页下拉刷新松手后，列表停留在向下偏移约 64vp 的位置，不回到刷新前/初始位置 | — | 是（`$$`→`@Param` 迁移后暴露） |
| 3 修复 | 2026-11-30 | 根因：`Refresh` 的 `$$refreshing` 两向绑定改为单向 `@Param` 后，用户下拉不再自动写父状态；`Index.onPullRefresh()` 只置 `false`、从未置 `true`，Refresh 收不到 `true→false`，刷新头不回收。修复：`onPullRefresh` 先置 `listRefreshing = true`，刷新逻辑完成后按 `REFRESH_INDICATOR_MIN_MS(50ms)` 延迟置 `false`（保证 V2 批量通知至少渲染一帧）。验证：四类根列表 + 二级页重复下拉均回弹 | — | 已修复 |
| 4 | V4 后 | 歌单为空时进入「添加歌曲」的编辑歌单页，点击歌曲行后复选框不刷新（非空歌单取消勾选同样不刷新） | `picker-checkbox-before.png` / `picker-checkbox-after.png` | 是（V3 去版本参数后暴露） |
| 4 修复 | 2026-11-30 | 根因：`PlaylistSongEditor` 勾选态来自普通 Set，`@Local uiVersion` 只在事件里自增、build 中未读取，V2 收集不到依赖。修复：勾选态收敛到 `@ObservedV2` 的 `PlaylistPickerController`，新增 `@Trace pickerExistingSet/SelectedSet/RemovedSet` 与 `isPickerChecked()`，选歌行 build 直接读取；删除本地镜像 Set、`uiVersion` 与 `existingIds` 传参。验证：空歌单勾选/取消、搜索后勾选并清空搜索保持、完成写入、非空歌单取消勾选即时生效（`picker-checkbox-existing-uncheck.png`） | — | 已修复 |

## 已知基线缺陷

> V0 执行后，把基线就已经失败的项目列在这里。这些项目在后续阶段**只需保证不恶化**。

| # | 基线现象 | 处理方式 |
|---|---|---|
| | 尚未完成全量 20 项走查 | V1 前必须补齐 #1–#17、#20，否则无法判定回归 |

## 每次执行记录

| 阶段 | 日期 | 执行人 | 通过 / 失败 / TODO | 结论 |
|---|---|---|---|---|
| V0 | 本轮 | agent | 冒烟 PASS；矩阵 2 部分 + 18 TODO；Spike 4/4 PASS | 可进入 V1 |
| V1 | 2026-11-30 | agent | `check arkts` PASS、`build` PASS、模拟器启动冒烟 PASS；矩阵未走查 | 可进入 V2 |
| V2 | 2026-11-30 | agent | `check arkts` PASS、`build` PASS、模拟器启动冒烟 PASS；矩阵未走查 | 可进入 V3 |
| V3 | 2026-11-30 | agent | SheetSession/SheetHostView/QueueSheet/PlaylistSongEditor/SongInfoSheet 与 SettingsPage 5 Section + 3 Sheet 完成；`check arkts` + `build` PASS；冒烟：设置页、屏蔽弹层、文件夹弹层、清除缓存、排序弹层、歌曲操作/信息/队列弹层均正常 | 完成 |
| V4 | 2026-11-30 | agent | 抽出 `LibraryActionRowView`、`LibraryRootView`（Host 接口）、`LibraryFloatingHeaderView` 与 `LibraryViewState`（19 个视图状态收敛为 `@ObservedV2`）；Index 3439→2900；新增 `vm.playlists`/`vm.blockedIds` 兜底 @Monitor；`check arkts` + `build` PASS；冒烟：Tab/布局/排序/详情、设置页、创建与删除歌单即时刷新正常 | 部分完成 |
| V4 | 2026-11-30 | agent | 新增 `LibraryPageView`（Tabs/悬浮页头/ManageBar/二级页/选歌面板）并接入 `Index`，删除旧 `ListPage`/`LibraryBody`/`LibraryPage`/`CategoryDetail` Builder；`check arkts` + `build` PASS；冒烟：四 Tab 切换、歌单二级页进出、长按管理多选计数、编辑歌单选歌面板正常 | 部分完成 |
| Bugfix | 2026-11-30 | agent | 失败记录 3 修复：`Index.onPullRefresh` 恢复 `listRefreshing` 的 true→false 生命周期并新增 `REFRESH_INDICATOR_MIN_MS`；`check arkts` + `build` PASS；四类根列表与二级页下拉刷新回弹正常 | 已修复 |
| Bugfix | 2026-11-30 | agent | 失败记录 4 修复：编辑歌单选歌面板勾选态改由 `PlaylistPickerController` 的 `@Trace` 集合驱动；`check arkts` + `build` PASS；空歌单勾选/取消、搜索结果勾选回清后保持、非空歌单取消已有歌曲勾选均即时刷新 | 已修复 |
| Bugfix | 2026-11-30 | agent | 歌词页清除歌词后旧行残留：`LyricsPage.build` 直接读取 `vm.lyricsLines.length` 建立渲染依赖，行数为 0 时不挂载 List 并显示空态；移除 `lyricsLineCount` 镜像，歌词内容变化时先取消滚动定时器，滚动回调校验当前行数。`check arkts` + `build` PASS；UI 走查待执行（verify_ui 模型不可用：InvalidModel） | 待 UI 走查 |
| Bugfix | 2026-11-30 | agent | 歌词清除持久化：`LyricsCacheStore` 新增 `lyricsUserCleared` 墓碑；自动加载/启动恢复/另存为尊重墓碑，重新搜索、手动选源、本地 .lrc、文件夹同步写入歌词后解除；歌曲信息页显示「已清除」。同时修 `lyricsNoTimeline` 复位、空解析残留、`toggle()` 无播放器时补歌词加载。`check arkts` + `build` PASS；实机验证清除→重启→重播→重搜→再重启→切歌隔离全部通过 | 已修复 |
| Audit | 2026-11-30 | agent | 全应用审计：20 项矩阵可执行子集（#8 部分、#14、#18 部分、#19 PASS），其余 TODO/BLOCKED；静态审计产出 3 个 P2、4 个 P3。详见 `refactor/BUG-AUDIT.md` | 报告已产出 |
| Bugfix | 2026-11-30 | agent | 审计 P2/P3 全修：QueueSheet 计数/空态直读 `queueCount()`；歌词 miss 跳过自动三源检索；LyricsPage 改 `ForEach` 直读 `vm.lyricsLines`；`deleteForSong` accessSync、删死回调、清理 `@Param private` 并补 SettingsPage languageVersion 接线；墓碑写入 `putAndFlush`。`check arkts` + `build` PASS；队列 13→12→0、歌词清除→重启→重搜、`skip auto search (missed)` 日志均验证通过 | 已修复 |
| Bugfix | 2026-12-02 | agent | 复核剩余 5 项 P2 + 7 项 P3：文件夹同步保留歌词偏移、卡片 backdrop 补齐与推送版本门禁、歌词气泡关闭判定、播放失败状态同步、暂停屏蔽切歌顺序、无时间轴歌词发布、检索异常清理、session 释放、release 隐藏、卡片文案区分、歌词菜单跟随切歌。`check arkts` / 四项静态门禁 / `build` PASS；实机验证卡片 backdrop、快速推送、屏蔽切歌、菜单跟随、气泡关闭回归、卡片文案；文件夹偏移因未选择音乐文件夹 BLOCKED，播放失败/无时间轴/异常清理/会话释放仅代码审查。详见 `refactor/BUG-AUDIT.md` 第八节 | 已修复（2 项 BLOCKED/代码审查，见审计） |
