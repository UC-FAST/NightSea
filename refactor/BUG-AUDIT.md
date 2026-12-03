# NightSea 全应用 BUG 审计（2026-11-30）

> 本轮目标：完成歌词清除持久化与歌词小修，并对应用做一次刷新/交互审计。
> 结论分三部分：本轮已修复并验证、20 项矩阵执行结果、静态审计 backlog。
> P2/P3 审计项已在用户确认后全部修复，修复与验证记录见第七节。

## 环境与门禁

| 项 | 值 |
|---|---|
| 设备 | Mate 90 Pro 模拟器 `127.0.0.1:5561`（1280×2832） |
| 曲库 | 13 首；当前歌曲 `Le Festin` / `Camille` |
| 编译 | `devecocli check arkts`：无新增错误 |
| 构建 | `devecocli build`：BUILD SUCCESSFUL |
| 本地单测 | 项目未配置可用的 CLI runner（`devecocli` 无 test 子命令），本轮未执行 `entry/src/test` |
| UI 工具 | `devecocli ui layout/click/longclick/swipe`（full JSON） |
| 视觉验证 | `verify_ui` / `recognize_ui_components` 模型不可用（403 InvalidModel），未生成视觉走查结论 |

## 一、本轮已修复并验证（歌词）

| 项 | 验证方式 | 结果 |
|---|---|---|
| 清除后旧歌词行残留 | 歌词页菜单 → 清除 → 读取 full layout | PASS：只出现「暂无歌词」「重新搜索」，无任何歌词文本 |
| 清除状态跨重启 | 清除 → `devecocli run --skip-build` → 歌词页 | PASS：仍为空态；`log --keyword Lyrics` 无在线检索日志 |
| 清除后重新点播 | 重启后从队列点回同一首歌（`playIndex`） | PASS：仍为空态，不自动回填 |
| 显式重搜恢复 | 空态点「重新搜索」 | PASS：歌词恢复并居中；成功写入缓存并解除清除态 |
| 重搜后跨重启 | 重搜成功 → 重启 → 歌词页 | PASS：歌词从缓存正常显示 |
| 清除状态按歌曲隔离 | 下一首切到 `I Hate Myself for Loving You` | PASS：新歌歌词正常加载；切回 `Le Festin` 仍为空态 |
| 歌曲信息页来源文案 | 代码审查（UI 入口未实际走查） | 已改为「已清除」，替代“未加载” |
| 无时间轴标记复位 | 代码审查 | `applyLyrics` 现在按 `parsed.hasTimeline` 显式写 `lyricsNoTimeline` |
| 解析为空清空旧行 | 代码审查 | `applyLyrics` 0 行时清空 `lyricsLines` / 索引 / 播控歌词 |
| 无播放器时首次播放加载歌词 | 代码审查 | `toggle()` 的 `!hasPlayer()` 分支已补 `lyrics.loadLyrics`，与 `resume()` 一致 |
| 另存为 / 手动选源 / 本地 .lrc / 清除缓存 | 代码审查 | 成功写歌词会解除清除态；另存为在清除态下跳过歌词，保存音频 |

## 二、REFRESH-MATRIX 20 项执行结果

本轮实际执行了可安全准备数据的项目；其余项按原因标记，未伪造 PASS。

| # | 项目 | 结果 | 说明 |
|---|---|---|---|
| 1 | 文件夹导入新歌 | BLOCKED | 需要新增外部音频/文件夹，本轮未准备 |
| 2 | 从曲库移除歌曲 | TODO | 破坏性数据操作，未在实机上执行 |
| 3 | 收藏/取消收藏 | TODO | 未执行（网格行内收藏入口需逐项定位） |
| 4 | 屏蔽/恢复歌曲 | TODO | 未执行 |
| 5 | 排序改为标题 | TODO | 未执行（header 图标无文本标签，误触风险高） |
| 6 | 排序升/降序 | TODO | 同上 |
| 7 | 搜索收敛 | TODO | 未执行 |
| 8 | 四个 Tab 切换 | PASS（部分） | 歌曲 ↔ 歌单切换正常；歌单页显示「播放全部 3」「新建歌单」 |
| 9 | 列表/网格布局切换 | TODO | 未执行 |
| 10 | 歌单新建/改名/删除 | TODO | 未执行 |
| 11 | 歌单详情增删歌曲 | TODO | 未执行 |
| 12 | 操作菜单状态新鲜度 | TODO | 网格长按进入管理态而非操作菜单；需要切列表布局再走查 |
| 13 | 歌曲信息/歌词来源 | 部分 | 来源文案代码已审查；入口未实际打开 |
| 14 | 播放队列 | PASS | 队列显示 13 首；点 `Le Festin` 可切歌并触发 `playIndex` |
| 15 | 文件夹同步进度 | BLOCKED | 未准备文件夹数据 |
| 16 | 云封面恢复滚动 | BLOCKED | 需要云同步/账号数据 |
| 17 | 云端上传/下载 | BLOCKED | 同上 |
| 18 | 切到下一首 | PASS（部分） | 下一首 `I Hate Myself for Loving You` 正常加载标题与歌词 |
| 19 | 歌词清除/重新加载 | PASS | 清除→空态→重启→重播→重搜→再重启全链路通过 |
| 20 | 系统语言切换 | BLOCKED | 未修改系统语言 |

## 三、静态审计发现

> 以下为审计当时的原始发现；P2/P3 均已在本轮修复，状态见第七节。

### P2（建议下一轮修复）

1. **QueueSheet 的空态/行数仍依赖镜像 `totalCount`**
   - 位置：[QueueSheet.ets](entry/src/main/ets/pages/index/sheets/QueueSheet.ets:45)
   - 现象/风险：`onQueueVersionChanged` 把 `source.totalCount()` 写入 `@Local totalCount`，List 与空态都依赖这个镜像。与歌词页修复前的结构同类；若 `@Monitor` 漏触发，清空队列后可能残留行或空态不出现。
   - 建议：build 直接读取 `vm.currentQueueSongs().length` 建立依赖，或用 V2 直读列表（如实际复现再切换渲染方式）。
2. **无歌词歌曲每次播放都会重复发起三源检索**
   - 位置：[LyricsController.loadLyrics](entry/src/main/ets/viewmodel/controllers/LyricsController.ets:196)、`markLyricsMissed`
   - 现象/风险：`isLyricsMissed` 只用于歌曲信息页展示，`loadLyrics` 不读取；未缓存且曾经 miss 的歌曲每次播放仍会发起 netease/lrclib/qq 请求。
   - 建议：自动检索前检查 miss 标记并加冷却；“重新搜索”和手动选源仍强制检索。
3. **LyricsPage 的非空歌词仍通过 `ArrayDataSource` 镜像**
   - 位置：[LyricsPage.ets](entry/src/main/ets/pages/LyricsPage.ets:253)
   - 现象/风险：清除的空态已由 build 直读 `lyricsLines.length` 保证；非空内容仍依赖 `@Monitor('vm.lyricsLines')` 同步数据源。本次重启/重播/重搜均未复现问题，但保留为同结构风险。
   - 建议：若后续出现“有歌词但空白/旧行”再改为 build 内直接 `ForEach(this.vm.lyricsLines)`；本轮为保持歌词跟随滚动的懒加载性能未切换。

### P3（低优先级/清理）

1. `LyricsCacheStore.deleteForSong` 对不存在的 `.lrc` 调用 `unlinkSync`，异常会打 warn 日志（清除无缓存歌词时噪声）。建议先 `accessSync` 再删。
2. [SongActionSheet.ets](entry/src/main/ets/pages/index/sheets/SongActionSheet.ets:33) 的 `onOpenLyricsMenu` 已声明并由 SheetHostView 传入，但面板内没有任何调用点，属于死回调。
3. [LyricsPage.ets](entry/src/main/ets/pages/LyricsPage.ets:75) 的 `@Param private languageVersion` 未被读取，且 `@Param` + `private` 不符合项目装饰器规范，可随下次清理删除。
4. Preferences 写入是 `putSync` + 异步 `flush`；清除后立刻强杀进程的理论窗口内，`lyricsUserCleared` 可能尚未落盘。正常退出/重启已验证通过，风险低。

### 正向结论

- 所有 `LazyForEach` 容器均已有空态卸载或父层空态：`QueueSheet`、`CloudAudioSheet`、`PlaylistSongEditor`、`LibraryRootView`（含 `PlaylistsView` / `CategoryDetailView`）；歌词页本轮补上 gate 后不再有“列表始终挂载 + reload 归零”的孤例。
- 代码中没有任何实际 `@Computed` 装饰器（注释除外），不存在派生缓存依赖 `positionMs` 的高频重算风险。
- 本轮未发现 P0/P1 崩溃或数据丢失问题；启动日志只有系统侧 `CONCUR` / `PixelMap` / `NAPI` 噪声，无应用级 crash。

## 四、Backlog

| 优先级 | 项 | 来源 | 状态 |
|---|---|---|---|
| P2 | QueueSheet 镜像行数/空态 | 静态审计 | 已修复并验证 |
| P2 | 歌词 miss 重复三源检索 | 静态审计 | 已修复并验证 |
| P2 | LyricsPage 非空列表镜像残留风险 | 静态审计 | 已修复并验证 |
| P3 | deleteForSong 缺文件 warn | 静态审计 | 已修复（代码审查） |
| P3 | SongActionSheet 死回调 | 静态审计 | 已修复（grep + build） |
| P3 | LyricsPage 未用 languageVersion | 静态审计 | 已修复（grep + build） |
| P3 | 墓碑写入 flush 窗口 | 静态审计 | 已修复（代码审查 + 重启验证） |
| TODO | 矩阵 #1–#7、#9–#13、#15–#17、#20 | 动态审计 | 需数据/账号或人工走查 |

## 五、P2/P3 修复记录（2026-11-30）

| 项 | 改动 | 验证 |
|---|---|---|
| P2-1 QueueSheet | 删除 `@Local totalCount`；新增 `queueCount()`（读 `vm.queueVersion` + `currentQueueSongs().length`）；标题、保存按钮、空态直读 | 队列 13 首 → 删除一条 → 12 首；清空 → `共 0 首` + `播放列表为空`，无残留行 |
| P2-2 歌词 miss | `loadLyrics(force=false)` 在墓碑判断后增加 `isLyricsMissed` 早退；增加诊断日志；`force`/选源/另存为不受影响 | 日志 `[Lyrics] NSVerify_A: skip auto search (missed)`，未发起三源检索 |
| P2-3 LyricsPage | 删除 `ArrayDataSource` / `lineSource` / `syncLyricsLineSource`；`ForEach(this.vm.lyricsLines)` 直读；保留空态 gate 与重新居中 monitor | 下一首 `Le Festin` 歌词显示；清除→空态；重启→空态；重搜→歌词恢复 |
| P3-1 deleteForSong | `accessSync` 后再 `unlinkSync` | 代码审查；构建通过 |
| P3-2 死回调 | 删除 `SongActionSheet.onOpenLyricsMenu` 与 `SheetHostView` 传参 | `grep onOpenLyricsMenu` 仅剩歌词页/播放页自身入口；构建通过 |
| P3-3 @Param private | LyricsPage / PlayerPage 删除未使用 `languageVersion`；SettingsPage 改公开 `@Param` 并由 Index 补传 `appState.languageVersion` | `grep @Param private` 为 0；构建通过 |
| P3-4 墓碑 flush | `PreferencesStore.putAndFlush`（`putSync` + `flushSync`）用于 `lyricsUserCleared` | 代码审查；清除后重启仍为空态 |

## 六、复现命令

```powershell
devecocli check arkts <changed-files>
devecocli build
devecocli run --skip-build --device 127.0.0.1:5561
devecocli ui layout --device 127.0.0.1:5561 --format json --mode full --depth 0
devecocli ui click <x> <y> --device 127.0.0.1:5561
devecocli log --device 127.0.0.1:5561 --bundle-name com.mkdir800.nightsea --keyword Lyrics --from 3m
```

## 七、变更记录

- 2026-11-30：创建审计报告；完成歌词清除持久化、歌词小修、20 项矩阵可执行子集与静态审计。
- 2026-11-30：P2/P3 全部修复；QueueSheet 计数/空态、歌词 miss 跳过、LyricsPage 直读渲染、P3 清理与墓碑同步落盘均通过构建与实机关键路径验证。

## 八、2026-12-02 复核与剩余缺陷修复

> 本轮复核上一轮未提交的桌面歌词/偏移/卡片修复后，修复 5 项 P2 与 7 项 P3。
> 静态门禁、构建与可执行实机项均通过；无法安全构造的项只记录代码审查，不伪造 PASS。

| 级别 | 缺陷 | 修复 | 验证 |
|---|---|---|---|
| P2 | 文件夹同步重导侧车 `.lrc` 会重置歌词偏移 | `AudioImportStore.importLyricsFromUri` 增加 `preserveOffsetMs`；`MusicFolderSyncController.importSidecarLyrics()` 在重导前读取旧偏移 | **BLOCKED**：设置页「音乐文件夹」为“未选择”，无侧车同步数据；代码审查通过 |
| P2 | 无卡片时先播放，后添加卡片缺毛玻璃背景 | `FormCardService.repairBackdrop()` 在 `onAddForm` 异步补生成并推送新卡片 | PASS：删除 backdrop 后新增紧凑卡片，2 秒内恢复 `form-card-backdrop-*.jpg` |
| P2 | 多卡片旧推送可能覆盖新状态 | `FormCardService.push` 增加 `syncVersion` 门禁，逐卡推送前校验 | PASS：快速播放/暂停 5 次后快照与卡片图标一致 |
| P2 | 关闭歌词气泡的 show 保护窗内事件被忽略 | `onDesktopLyricVisibilityChanged` 只用 hide 保护窗；删除 show 保护窗 | 回归 PASS：切歌 3 次、暂停恢复不误关；关闭路径未复现——模拟器点气泡 X 只收起卡片/保留歌词，未产生 visibility 回调 |
| P2 | 播放/加载失败后播控与卡片仍显示播放中 | 新增 `handlePlaybackFailure()`，失败路径隐藏歌词并 `updateSessionState()` | 代码审查；未安全构造坏文件 |
| P3 | 暂停时屏蔽当前曲，歌词写入旧 assetId 且无替身展示 | 暂停分支先 `stop()`，再 `setDisplaySong(B)` 后加载 B 歌词 | PASS：屏蔽 I Am You 后 App/卡片为 Hop 暂停态；日志 metadata 写 Hop；已恢复屏蔽状态 |
| P3 | 无时间轴歌词重算后未发布到 AVSession | `retimeForDuration` 重建标准 LRC 并 `audio.setLyrics` | 代码审查（无纯文本歌词样本） |
| P3 | 手动选源抛异常会卡住 loading | 控制器 catch 清理 token/loading；`SongActionController` try/finally | 代码审查 |
| P3 | `initSession` 失败泄漏 AVSession | catch 中销毁已创建 session；token 失效分支补 destroy | 代码审查 |
| P3 | `release()` 未显式隐藏歌词气泡 | release 在销毁 session 前 `setDesktopLyricVisible(false)` | 部分：退出 Ability 未成功（Back 停在根页），未构造 graceful destroy；代码审查 |
| P3 | 2×2 与 2×4 卡片同名同描述 | 2×4 改为「宽幅播放 / 大封面与完整播放控制」，2×2 描述改为「封面、歌曲信息与播放控制」 | PASS：卡片选择器四项名称为 紧凑播放/播放控制/正在播放/宽幅播放 |
| P3 | 歌词菜单不跟随自动切歌 | `SheetHostView @Monitor('currentSongId')` 在歌词菜单打开时重绑 `actionSong` | PASS：Hop 设置 +0.5s 后用卡片切到 I Am You，偏移面板变 0.0s |

补充说明：

- 本轮为定位歌词气泡关闭行为，在 `AudioService` 增加两条 visibility 诊断日志（回调参数、用户关闭判定）。
- 实机验证时额外添加了一张紧凑卡片用于 backdrop 修复测试；模拟器桌面未暴露移除入口，该重复卡片仍在桌面，需手动清理。
- 偏移测试产生的 +0.5s 已重置为 0；屏蔽测试已全部恢复；桌面布局已还原为网格。
- 追加日志、`AudioService`、`FormCardService`、`AudioImportStore`、`MusicFolderSyncController`、`BlocklistController`、`LyricsController`、`SongActionController`、`SheetHostView`、中英文文案均已通过 `check arkts` 与 `build`。
