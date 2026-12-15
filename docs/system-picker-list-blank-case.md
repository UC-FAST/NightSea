# 系统选择器打开时音乐列表空白：排查记录

> 日期：2026-12-04
> 项目：NightSea / 夜海音乐（HarmonyOS / ArkTS）
> 状态：已定位根因；2026-12-15 人工复测（列表/网格布局、4 个选择器入口、二级详情页与歌单歌曲编辑面板）**已不再出现列表空白**。当前版本 `LibraryPageView` 的 `linearGradientBlur` 已在后续「曲库顶部布局统一」重构中删除；`GridSurface` / `ListSurface` 的 `fadingEdge` 仍保留，作为待观察项，本次未改代码。

## 1. 现象

在以下入口拉起系统文件选择器时，音乐列表的行区域会变成空白：

- 导入菜单 → 选择文件导入
- 导入菜单 → 选择文件夹导入
- 歌曲操作 → 选择本地歌词
- 歌曲操作 → 另存为

关键特征：

- **只有列表行区域空白**；顶部标题、搜索/加号/设置、“播放全部”操作行、底部五个分类标签、定位按钮、底部迷你播放器都正常显示。
- 背景封面模糊层仍然可见，说明页面没有整体白屏。
- **只在系统选择器打开期间出现**；选择器关闭后列表立即恢复。
- 手动把系统选择器拖到底部、保持打开时，列表仍然空白，不是只有过渡动画的一两帧。
- “播放全部 159”等计数正常，说明曲库数据没有丢失。
- 打开 App 自己的底部面板（导入菜单、歌曲操作菜单）时，列表上方区域正常，不是 bindSheet 本身导致的。

## 2. 最终定位

根因是列表页上应用的两处**离屏渲染效果**：

1. `LibraryPageView` 对每个 `TabContent` 的整个列表内容应用了：

   ```ts
   .linearGradientBlur(this.host.floatingHeaderBlur(), { ... })
   ```

2. `GridSurface` 对列表 `Grid` 应用了：

   ```ts
   .fadingEdge(true, { fadingEdgeLength: ... })
   ```

系统文件选择器作为半模态系统窗口覆盖 App 时，这些离屏效果层没有参与合成/绘制，导致**整个效果子树（即列表内容）消失**；而页头、操作行、底部标签、迷你播放器都不在该效果子树内，所以仍然正常。

关键结论：

- **不是曲库数据被清空**，也不是导入流程或文件夹同步删除了歌曲。
- **不是 `windowEvent` / `onBackground` 能可靠捕获的场景**；系统半模态选择器不一定把窗口失焦事件送到 App。
- **把模糊半径设为 0、把 `fadingEdge` 设为 `false` 并不等于移除效果层**。效果节点仍然存在时，列表仍然会空白；必须**完全不应用该 modifier**，或让列表内容不处于该效果子树中。

## 3. 排查过程

### 3.1 先排除数据/导入流程

- 用户确认选择器关闭后列表立即恢复，没有重新导入或重启。
- “播放全部 159”、迷你播放器等依赖曲库的内容保持正常。
- 结论：数据未丢，问题在列表内容层绘制/合成。

### 3.2 尝试窗口失焦事件（失败）

思路：窗口失焦时关闭列表效果。

实现：

- `AppUiState` 增加 `windowActive`。
- `IndexWindowController` 监听 `window.on('windowEvent')` 的 `WINDOW_INACTIVE/WINDOW_ACTIVE`。
- `EntryAbility.onBackground` 兜底置 false。
- `LibraryPageView` / `GridSurface` 按 `windowActive` 把模糊设为 0、`fadingEdge` 设为 false。

结果：无效。

原因分析：

- 系统半模态选择器没有可靠触发窗口焦点事件，`windowActive` 可能一直为 true。
- 即使触发了，数值 0 / false 仍可能保留离屏效果节点。

### 3.3 显式选择器会话（失败）

思路：不依赖窗口事件，在打开选择器前显式进入会话。

实现：

- `AppUiState` 增加 `systemPickerActive`。
- `beginSystemPickerSession()`：置 true，等待 50ms 让 UI 重绘。
- `endSystemPickerSession()`：选择器关闭后延迟 400ms 恢复。
- 在导入文件、导入文件夹、本地歌词、另存为四个入口前后包裹会话。
- 列表效果在会话期间设为模糊半径 0 / `fadingEdge(false)`。

结果：仍然空白。

原因分析：

- 结合后续诊断，确认“设为 0 / false”仍保留了离屏效果层，所以列表层仍然不绘制。

### 3.4 决定性诊断：彻底移除效果（列表恢复）

把 `LibraryPageView` 的 `linearGradientBlur` 和 `GridSurface` 的 `fadingEdge` **完全删除**（不是设为 0 / false），重新构建。

结果：**列表出现了**，系统选择器拖到底部时也正常。

由此确认根因就是列表内容上的离屏效果层。

### 3.5 尝试安全顶部模糊（列表正常，但视觉降级）

目标：列表不套效果，顶部单独做一个不包住列表的毛玻璃覆盖层。

尝试过两种结构：

1. 独立 Column 做 `backdropBlur`，上方用 `DST_OUT` 渐变遮罩。
2. 把 `backdropBlur` 放在覆盖层 Stack 自身，再用 `DST_OUT` 渐变遮罩。

结果：

- 列表正常，不再空白。
- 但顶部只有**均匀模糊**，没有原来的“从上到下渐隐”渐变。
- ArkUI 的 `DST_OUT` 渐变遮罩不能作用于 `backdropBlur` 的模糊输出，渐变无法实现。

### 3.6 尝试条件重建恢复原渐变（未采纳）

思路：

- 正常状态恢复原来的 `linearGradientBlur`。
- 进入选择器会话时，通过 `if/else` 使用无效果布局，彻底移除效果层。
- 关闭后延迟 400ms 再切回渐变布局。

结果/风险：

- 技术上可以同时保留原渐变并让选择器期间列表正常。
- 但 `if/else` 分支切换会让列表组件重建，存在打开/关闭选择器时列表闪一下、滚动位置跳动/需要恢复的风险。
- 用户评估后选择撤销全部改动，恢复原状。

## 4. 最终状态

- 本次排查产生的所有源代码改动已撤销。
- 2026-12-04 当时：仓库中只剩用户原本的本地修改（`SettingsPage.ets`、`SettingsSheets.ets`）和未跟踪文件，未被改动。
- 已重新执行 `devecocli build`，构建成功。
- 2026-12-04 当时：问题回到原始状态，系统选择器打开时列表仍会空白。
- 2026-12-15 复核：当前代码已无 `linearGradientBlur`（后续「曲库顶部布局统一」重构删除），用户人工复测列表/网格布局、4 个选择器入口、二级详情页与歌单歌曲编辑面板均不再空白；本次未修改 UI 代码，剩余 `fadingEdge` 保留为待观察项（如后续复现，按第 5 节方案从 `GridSurface` 开始结构性移除）。

## 5. 给后续修复的建议

### 5.1 必须遵守

- **列表本体不要放在离屏效果子树中**。对音乐库这种包含 `LazyForEach` + `Grid` 的大列表，避免在它的父容器上使用：
  - `linearGradientBlur`
  - `fadingEdge`
  - `blendMode(..., BlendApplyType.OFFSCREEN)`
  - 其他会生成离屏图层的效果
- **设为 0 / false 不等于移除效果**。如果必须按状态关闭，应该用结构分支完全移除 modifier，而不是传 0。
- **不要依赖 `windowEvent` / `onBackground` 来判断系统选择器是否打开**。系统半模态选择器场景下这些事件不可靠。
- 需要可靠的“选择器打开”信号时，使用**显式会话**：在调用 picker 前进入会话，picker Promise 结束后退出。

### 5.2 可行的视觉方案

- **方案 A（推荐，稳定）**：列表本身无效果；顶部单独放均匀 `backdropBlur` 覆盖层。
  - 优点：列表绝不空白，无重建。
  - 缺点：顶部没有原渐变，视觉略简化。
- **方案 B（最简）**：列表和顶部都不做模糊，只保留页头自身的渐变底色。
  - 优点：最稳定、性能最好。
  - 缺点：失去毛玻璃视觉。
- **方案 C（视觉最接近，风险较高）**：条件分支：正常用原 `linearGradientBlur`，系统选择器期间走无效果布局。
  - 优点：正常时视觉完全还原。
  - 缺点：分支切换导致列表重建，需要验证滚动位置恢复和是否闪动。

### 5.3 回归验证清单

每次修改后至少验证：

1. 导入菜单 → 选择文件导入 → 系统选择器拖到底部并保持：列表行完整可见。
2. 导入菜单 → 选择文件夹导入：同上。
3. 歌曲操作 → 选择本地歌词：同上。
4. 歌曲操作 → 另存为：同上。
5. 正常前台滚动长列表：顶部视觉正常，无明显掉帧、硬边或分界。
6. 打开/关闭选择器后：滚动位置基本保持，不出现明显跳动或列表重建闪烁。
7. 记录曲库总数（如“播放全部 159”）前后不变，确认没有数据问题。

## 6. 涉及文件

- `entry/src/main/ets/pages/index/components/LibraryPageView.ets`
  - 原 `linearGradientBlur` 所在位置。
- `entry/src/main/ets/components/GridSurface.ets`
  - 原 `fadingEdge` 所在位置。
- `entry/src/main/ets/viewmodel/AppUiState.ets`
  - 曾用于 `windowActive` / `systemPickerActive` 实验，已回退。
- `entry/src/main/ets/pages/index/IndexWindowController.ets`
  - 曾用于 `windowEvent` 实验，已回退。
- `entry/src/main/ets/entryability/EntryAbility.ets`
  - 曾用于 `onBackground` 兜底，已回退。
- `entry/src/main/ets/viewmodel/controllers/ImportController.ets`
- `entry/src/main/ets/viewmodel/controllers/MusicFolderRegistry.ets`
- `entry/src/main/ets/viewmodel/controllers/LyricsController.ets`
- `entry/src/main/ets/viewmodel/PlayerViewModel.ets`
  - 曾用于选择器会话包裹，已回退。

## 7. 一句话结论

系统文件选择器打开时，列表页的 `linearGradientBlur` / `fadingEdge` 离屏效果层不参与合成，导致整个列表行区域消失；数据没有丢失。修复时不能让列表本体处于离屏效果子树中，必须使用独立覆盖层或条件移除效果，并做完整的打开/关闭/滚动回归。
