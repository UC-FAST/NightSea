# 失效层架构规则（V2 版）

> 本文件是重构后新增代码的强制约束。违反即视为 bug，不是风格问题。
> 旧版（Token / lane 计数）已作废，见 `REFRESH-MATRIX.md` 的 V0 记录。

## 背景

`@Observed` / `@ObjectLink` 能通知"对象变了"，但**不能保证派生结果被重算**。
历史上每个数据变更都要手工做对 5 件事：改数据 → bump 版本号 → 写 AppStorage 镜像 → 改字符串缓存键 → 手动 setItems。
漏任何一步就是一次"UI 不自动刷新"。

V2 的做法是删掉手写缓存，让框架算：`@Trace` 负责"变了"，`@Computed` 负责"重算并缓存"。

## 铁律

### 1. 可观察状态只能用 `@Trace`，且必须挂在真正变化的那一层

```ts
@ObservedV2
export class PlayerViewModel {
  @Trace songs: Song[] = [];
  @Trace blockedIds: string[] = [];
  @Trace favoriteIds: Set<string> = new Set<string>();
}
```

禁止：

```ts
// ① 普通字段：写入不通知，任何派生都不会失效
songs: Song[] = [];

// ② @Observed + @ObjectLink（V1）：无法被 @ComponentV2 接收，编译错
@Observed class X {}

// ③ 把 @ObservedV2 对象塞进 AppStorage：运行时 crash
AppStorage.setOrCreate('vm', vm);   // ❌
```

**`Song` / `Playlist` / `SongGroup` / `LyricsLine` 保持普通类，不加 `@ObservedV2`。**
行组件（`SongRow` / `SongCard` / `SongEntryView` / `CollectionRow`）已经只接收原语 + 回调，
把 model 类改成可观察只会把 V2 面扩散到全部叶子组件，收益为零。

### 2. 派生数据不写缓存；优先 `@Computed`，初始化时序不允许时用 build 内即时派生

```ts
@Computed
get filteredSongs(): Song[] {
  return filterUnblockedSongs(this.songs, this.blockedIds, this.appliedSearchText);
}
```

禁止新增字符串缓存键：

```ts
const key = `${this.vm.libraryVersion}|${this.sortMode}|...`;   // ❌
if (key === this.lastKey) { return this.cached; }
```

**实测约束（2026-11-30）**：`@Computed` 在 `@ComponentV2` 创建时就会求值，
而本项目的 `PlayerViewModel.init()` 在 `Index.aboutToAppear` 中才加载曲库；
因此组件级 `@Computed` 首次求值读到空数据后会保持旧值，首屏出现「所有歌曲已被屏蔽」。
当前方案：
- **组件内派生**：不写 `@Computed`，在 `build()` 里调用 presenter 的纯计算函数；
  纯函数直接读 `this.vm.songs` / `blockedIds` / `sortMode` 等 `@Trace` 字段，
  读取即建立 V2 依赖，数据变化会正常重渲染；只删缓存，不删响应性。
- **类内派生**（`@ObservedV2`）：同样只在初始化完成后读取；
  若类实例在数据加载前创建，避免用 `@Computed` 缓存首批数据（如 `favoriteIds` 改为即时查询）。
- 新增派生逻辑时优先写成**无状态纯函数**，由 build 或 `@Monitor` 调用；
  只有确认初始化时序安全时才使用 `@Computed`。

**性能红线**：任何派生都不得依赖 `positionMs` / 播放进度等高频字段（每 200ms 变化）。
进度只允许走叶子组件的 `@Param`。

**歌曲列表的派生不得依赖 `coverVersion`**——云封面分批恢复时会对全库反复重算过滤与分组。
分组列表（歌手/专辑/文件夹）可以依赖封面版本（presenter 内 `noteGroupCoverDependency` 显式读取）。

### 3. 禁止在同一同步块内「写 `@Trace` 后立刻读 `@Computed`」

这是 V0 Spike 实测出来的硬约束，不是猜测：

```ts
this.vm.songs = next;
const filtered = this.filteredSongs;   // ❌ 返回旧值
```

原因：`@Trace` 的失效通知是批量的，`@Computed` 的重算排在 UI 刷新批次里。
正确做法是写入后让界面或后续任务去读；确需同步读时，先 `await Promise.resolve()` 让出当前宏任务。

### 4. `@Monitor` 是方法装饰器，不是属性装饰器

```ts
// 合法
@Param @Require currentSongId: string = '';
@Monitor('currentSongId')
onSongChanged(mon: IMonitor): void { ... }

// 非法：@Monitor 不能挂在属性上
@Param @Monitor('currentSongId') currentSongId: string = '';   // ❌
```

- 一个 handler 可以监听多条路径：`@Monitor('a', 'b', 'c')`
- 嵌套路径用点号：`@Monitor('vm.coverVersion')` / `@Monitor('appState.cloudLastSyncAt')`
- 回调参数必须是 `(mon: IMonitor)`，取新值用 `mon.value<T>()?.now`（**不是** `.after`）

### 5. `@ComponentV2` 的每个入参都必须有装饰器

| 场景 | 写法 |
|---|---|
| 父传子的值 | `@Param x: T`（无默认值时追加 `@Require`） |
| 父传子的回调 | `@Event onXxx: () => void = () => {}` |
| 子组件内部状态 | `@Local x: T = ...` |
| 组件自己持有的只读对象 | `@Param store: Store` |

> 未装饰的普通成员**禁止在调用处赋值**，否则报 `regular-property-init`，
> 且漏改时往往表现为「点了没反应」而不是编译错误。

### 6. 单向数据流：`@Link` 一律改为 `@Param` + `@Event`

V2 没有 `@Link`。子组件要改父组件的状态时：

```ts
// 子
@Param activeSheet: SheetKind = SheetKind.NONE;
@Event onActiveSheetChange: (value: SheetKind) => void = () => {};
// 内部
this.onActiveSheetChange(SheetKind.NONE);

// 父
@Local private activeSheet: SheetKind = SheetKind.NONE;
// SheetHostView({ activeSheet: this.activeSheet, onActiveSheetChange: (v) => { this.activeSheet = v; } })
```

`Refresh` 的 `$$this.refreshing` 同样要拆成 `@Param refreshing` + `.onRefreshing(callback)`，
由父组件负责刷新状态的两段式切换：用户下拉触发后**先把 `refreshing` 置 `true`**，
完成后（或至少延迟一帧）再置回 `false`。V2 已无 `$$` 两向绑定，只写 `false`
不会产生状态变化，`Refresh` 收不到 `true→false`，刷新头会停留在下拉偏移处，
表现为列表整体下移不回收（见 `REFRESH-MATRIX.md` 失败记录 3）。

### 7. 跨页面标志位走 `AppUiState`（`@ObservedV2` 单例），不再写 AppStorage

`AppStorage` 是 V1 观察体系，**不能存 `@ObservedV2` 实例**。
服务层（`CloudSyncService` / 文件夹同步 / `EntryAbility`）不是组件，用不了 `AppStorageV2.connect`，
因此统一使用模块级 `@ObservedV2` 单例：

```ts
@ObservedV2
export class AppUiState {
  @Trace cloudSyncEnabled: boolean = false;
  @Trace cloudAudioCount: number = 0;
}
export const appUiState: AppUiState = AppUiState.getInstance();
```

服务侧直接 `appUiState.cloudSyncEnabled = true;`；V2 组件在 `build()` 里读该字段即可建立依赖。

> **V1 完成后，`AppStorage` 里的版本键已全部删除**（`libraryVersion` / `playlistVersion` /
> `blockedVersion` / `coverVersion` / `folderSyncVersion` / `languageVersion` / ……）。
> 当前 `AppStorage` 已无应用状态键；下载中集合由 `AppUiState.cloudAudioDownloadingIds` 提供，
> `SongEntryView` 直接读取该 V2 单例。新增代码禁止再写任何 `AppStorage` 状态键。

### 8. 不要给渲染缓存加 `@Observed`

`PlayerViewModel.ets` 的警告仍然有效：行渲染/滚动回调里写运行时状态时不能触发状态通知，
否则会与 `@Monitor` 重入形成栈溢出。派生数据已全部改为 `@Computed` / 即时计算，
模块级 `NightSeaPlayerRuntimeState` 只保留统计重排与账号状态等非派生字段，且保持普通类。

### 9. 普通类嵌套状态必须显式读版本字段建立依赖

`Song` / `Playlist` 保持普通类，`@Trace playlists: Playlist[]` 只观测数组引用与数组操作，
**观测不到 `playlist.songIds.push()` 这类嵌套修改**。因此：
- 派生方法（presenter / `@Computed`）必须显式读一次 `playlistVersion` / `blockedVersion` /
  `libraryVersion` / `coverVersion`，否则成员增删不会触发重算；
- 列表数据源更新走 `ArrayDataSource.setItemsIfChanged()`，内容未变时不动列表；
- 管理态选择集合 `LibrarySelection.selectedSet` 必须是 `@Trace`，并在 `replace()` 中整体替换引用：
  行组件在 build 中调用 `isSelected()`，只有读到 `@Trace` 字段才能建立渲染依赖；
- `syncVisibleItemStates()` 必须覆盖歌曲、歌单根列表、分组根列表与二级页四类数据源，
  否则复选框只会在重新进入页面后恢复；歌单根列表的可见范围由 `onScrollIndex(first,last)` 回传；
- Index 对 `vm.songs` / `vm.playlists` / `vm.blockedIds` 同时保留 `@Monitor` 兜底：
  即使某条写入路径漏 bump 版本号，数组引用替换也会触发数据源同步；
- UI 收藏状态用 `vm.isFavoriteForUi()`（读 `@Computed favoriteIds`，建立渲染依赖）；
  播放器元数据等同步路径用 `vm.isFavorite()`（直接查收藏歌单，避免同批次写入后读到旧值）。

### 10. `@Computed` 只读，不在 getter 内写状态

`@Computed` 的 getter 里禁止 bump 版本、改 `@Local`、写缓存。派生方法只做读取与纯计算；
需要副作用时放在 `@Monitor` 或事件回调里。

### 11. `@ObservedV2` 单例必须惰性创建

**禁止**在静态字段初始化器里直接 `new`：

```ts
// ❌ 实例可能在 @ObservedV2 装饰器生效前创建，@Trace 写入不通知 UI
private static readonly instance: PlayerViewModel = new PlayerViewModel();
```

必须延迟到 `getInstance()` 首次调用：

```ts
private static instance: PlayerViewModel | undefined = undefined;
static getInstance(): PlayerViewModel {
  if (PlayerViewModel.instance === undefined) {
    PlayerViewModel.instance = new PlayerViewModel();
  }
  return PlayerViewModel.instance;
}
```

症状：**数据已写入、重新进入页面能看到新值，但当前页面不自动刷新**。
历史版本号（`@StorageProp('*Version')`）会掩盖此问题，删除版本号协议后必须确保单例被正确观测。
`PlayerViewModel` 与 `AppUiState` 均已改为惰性单例。

## 机械转换对照表

| V1 | V2 | 备注 |
|---|---|---|
| `@Component` | `@ComponentV2` | `@Entry @Component` → `@Entry @ComponentV2` |
| `@State` | `@Local` | |
| `@Prop` | `@Param` | |
| `@ObjectLink obj: X` | `@Param obj: X` | 同一实例，不拷贝 |
| `@Param x: T;`（无默认值） | `@Require @Param x: T;` | 否则报 `param-requires-require` |
| `@Link x: T` | `@Param x: T` + `@Event onXChange` | V2 无 `@Link` |
| `@StorageProp('k')` | `appUiState.k` 或父组件 `@Param` | 禁止在 V2 组件里保留 |
| `@Watch('h') x` | `@Monitor('x') h(mon: IMonitor)` | 方法装饰器 |
| 未装饰回调成员 | `@Event onXxx` | 漏标 = 点击无反应 |
| `@Observed` class | `@ObservedV2` + 每个可观察字段 `@Trace` | 两者不能混用于同一个类 |
| `AppStorage.setOrCreate` | `appUiState.x = v` | 存 V2 对象会 crash；版本键已全部删除 |
| `LazyForEach` + `IDataSource` | 保留（S3 已验证）+ `setItemsIfChanged` | 内容未变时不 reload |
| 派生函数 + 字符串缓存键 | `@Computed get xxx()` | 缓存与失效由框架统一管理 |

## 原子性约束（已完成）

V1 装饰器不能接收 `@ObservedV2` 实例（编译错），因此 `PlayerViewModel` 翻 V2 时所有接收它的组件
已在同一轮完成翻转（约 28 个 `@ComponentV2`）。**后续新增组件若接收 `PlayerViewModel`，必须使用
`@ComponentV2` + `@Param`，不得再引入 V1 装饰器。**

**不要试图用 `UIUtils.makeV1Observed` / `enableV2Compatibility` 做半程迁移**：双重代理问题比一次性翻转更难排查。

## 当前迁移状态

| 阶段 | 状态 | 说明 |
|---|---|---|
| V1 状态核心 | 完成 | `PlayerViewModel` / `LibrarySelection` / `PlaylistPickerController` 均 `@ObservedV2`；版本号协议删除；`check arkts` + `build` 通过 |
| V2 派生层 | 完成（按当前契约） | Index 的 filtered/groups/indexLetters/playAll/visiblePlaylists/detail 改为 build 内即时派生；presenter 的字符串键缓存与 `LibraryListModel` 删除。**实际代码 0 个 `@Computed`**，勿按旧描述新增 |
| V3 弹层/设置页 | 完成 | `SheetSession` + `SheetHostView` 路由壳；`QueueSheet`/`PlaylistSongEditor` 去版本参数；`SongInfoSheet` 去扁平化版本入参；`SettingsPage` 1215→529 行，5 Section + 3 Sheet 拆到 `pages/settings/` |
| V4 单体拆分 | 部分 | 已抽出 `LibraryActionRowView`、`LibraryRootView`、`LibraryFloatingHeaderView`、`LibraryPageView`（Tabs+悬浮页头+ManageBar+二级页/选歌面板）与 `LibraryViewState`（19 个视图 @Local 收敛为 `@ObservedV2`）；`Index` 3439→约 2860 行。剩余 `RootContent` 内页与 `PlayerViewModel` 的 PlayerState/PlayerServices 拆分待后续。 |
| V5 全量 V2 迁移 | 完成 | App UI 与 Widget 全部 `@ComponentV2`；`@StorageProp`/`AppStorage`/`@Watch`/`@Observed` 清零；V1/V2 门禁接入 `scripts/gate.ps1`；check/build + 模拟器 smoke 通过。 |

**当前失效机制（以此为准）**：`@Trace` 字段仍是真值；版本号保留为 `@Trace` 失效信号。所有领域版本号只能通过 `PlayerViewModel.bumpRevision(RevisionDomain.X)` 自增；语言版本走 `appUiState.bumpLanguage()`，歌单封面版本走 `state.bumpPlaylistCover()`。完整的域→字段→触发动作→消费方映射见 [INVALIDATION-MAP.md](INVALIDATION-MAP.md)。`scripts/check-invalidation.mjs` 会禁止任何绕过入口的直接写入。

## 提交前自检

1. `devecocli check arkts` 无新增错误
2. `devecocli build` 通过
3. `git grep -n "AppStorage.*Version"` 为空
4. `git grep -n "@StorageProp"` 为空（全部 App UI + Widget 已迁 V2）
5. `git grep -n "@Monitor('" -- <已翻 V2 的文件>` 全部出现在方法上，不在属性行
6. 若改动涉及列表/计数/空态，跑 `refactor/REFRESH-MATRIX.md` 对应项
