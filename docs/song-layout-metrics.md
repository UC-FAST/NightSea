# Song Row / Song Card 布局度量

> 单位：**vp**（密度无关像素）。
>
> 默认状态：**智感握姿为“自动”**（支持传感器的设备自动跟随握姿；未检测到左手或设备不支持传感器时索引在右），列表左/右留白为 **16 / 28**。
> 当索引切到左侧时，左右留白互换为 **28 / 16**。
> **索引侧 13vp 间距**：索引可见时，Songs 行/卡片、歌单/专辑/歌手卡片、详情页行/卡片在索引侧再增加 **13vp**（28 + 13 = **41vp**），另一侧仍 16vp；选歌器与歌单/分组根列表行模式保持 28 / 16。
> 下文的左/右均指屏幕方向；`W` 表示列表可用屏幕宽度。

## 1. 结论速查

### 1.1 Song Row

| 项目 | 值 | 说明 |
|---|---:|---|
| 列表左留白（默认索引在右） | 16vp | `Theme.PAGE_PADDING` |
| 列表右留白（默认索引在右） | 28vp | `INDEX_BAR_RESERVED_WIDTH`，索引预留 |
| 列表左/右留白（索引在左） | 28vp / 16vp | 左右互换 |
| Songs/详情行模式索引侧留白（索引可见） | 41vp | `28 + SONG_ROW_INDEX_GAP(13)`；另一侧 16vp；索引在左镜像 |
| 封面到屏幕左侧 | 16vp（索引在右）/ 28vp（索引在左，Songs/详情行模式为 41vp） | 行本身没有额外左右 padding，等于列表留白 |
| 封面尺寸 | 48vp | `Theme.ROW_COVER` |
| 封面到文字间距 | 12vp | `COVER_TRAILING_GAP` |
| 行最小高度 | 72vp | `Theme.ROW_TWO_LINE`，文字两行时可能更高 |
| 收藏图标可见宽度 | 22vp | `ACTION_ICON_SIZE` |
| 收藏点击热区 | 40vp | `Theme.HIT_SIZE` |
| 收藏按钮左右 margin | 0 / 0 | 收藏 Row 没有 margin |
| 收藏图标在热区内左右留白 | 9 / 9 | `(40 - 22) / 2` |
| 更多图标可见宽度 | 22vp | `ACTION_ICON_SIZE` |
| 更多点击热区 | 40vp | `Theme.HIT_SIZE` |
| 更多按钮左右 margin | 4 / 4 | `MORE_ACTION_GAP` / `MORE_ACTION_RIGHT_INSET` |
| 更多图标在热区内左右留白 | 9 / 9（默认）；18 / 0（Songs/详情行模式右对齐） | `(40 - 22) / 2`；右对齐时左侧 18vp |
| 更多图标到列表右边缘 | 4vp | `MORE_ACTION_RIGHT_INSET`；Songs/详情行模式同样保留 |
| 更多图标到索引条 | 17vp | 仅 Songs/详情行模式：`SONG_ROW_INDEX_GAP(13) + 4` |
| 行尾操作组总宽 | 88vp | `40 + 4 + 40 + 4`；右对齐不改变宽度 |

### 1.2 字母索引

| 项目 | 值 | 说明 |
|---|---:|---|
| 索引条可见宽度 | 24vp | `ALPHABET_BAR_WIDTH` |
| 索引条贴边 margin | 4vp | `ALPHABET_BAR_LEFT` / `ALPHABET_BAR_RIGHT`，只在实际贴屏幕的一侧 |
| 列表在索引侧基础预留 | 28vp | `INDEX_BAR_RESERVED_WIDTH = 24 + 4` |
| Songs/详情行模式及带索引卡片的总留白 | 41vp | 基础预留 + `SONG_ROW_INDEX_GAP(13)`，仅索引可见 |
| 索引 item 尺寸 | 17vp | `ALPHABET_ITEM_SIZE` |

### 1.3 Song Card

| 项目 | 值 | 说明 |
|---|---:|---|
| 列表左留白（默认索引在右） | 16vp | `Theme.PAGE_PADDING` |
| 列表右留白（默认索引在右） | 41vp | 索引预留 28 + `SONG_ROW_INDEX_GAP(13)` |
| 列表左/右留白（索引在左） | 41vp / 16vp | 左右互换 |
| 卡片自身左右外边距 | 0 | 卡片直接放在 Grid 列内 |
| 卡片列间距 | 12vp | `GRID_GAP` |
| 列表可用宽度（索引可见） | `W - 16 - 41 = W - 57` | 总留白 57vp |
| 单卡宽度（索引可见） | `Wc = (W - 57 - 12 × (列数 - 1)) / 列数` | 由 `GridMetrics` 计算 |
| 卡片最小宽度 | 92vp（窄屏）/ 150vp（宽屏） | `GRID_CARD_MIN_WIDTH_NARROW` / `GRID_CARD_MIN_WIDTH` |

> 卡片宽度不是固定值：随屏幕宽度、列数和最小卡宽变化；文档给公式，不写死单机宽度。
> 索引隐藏时左右留白恢复 16 / 16：列表可用宽度 `W - 32`，单卡宽度 `Wc = (W - 32 - 12 × (列数 - 1)) / 列数`。
> 第一张卡左边缘 = 16vp；最后一张卡右边缘 = `W - 41vp`（索引可见）；卡与卡之间 12vp。

## 2. 示意图

### 2.1 Song Row（默认：索引在右）

```text
x=0                                                                              x=W
|<-16->|<--48-->|<-12->|<-- 标题 / 副标题（弹性） -->|< 收藏 40 >|<4>|< 更多 40 >|<4>|<-28->|
        封面48              文本列                        22       22         索引槽28
                                                        ^9/9^   ^9/9^
```

- 左留白 16vp 就是封面到屏幕左侧的距离。
- 右侧 28vp 是字母索引预留；更多按钮的右 margin 4vp 在预留内侧。
- 收藏和更多图标各 22vp，居中在 40vp 热区里，热区内左右各 9vp。
- **Songs/详情行模式特例**：右侧留白为 41vp（28 + 13），更多图标右对齐（热区内 18/0），图标到列表右边缘 4vp、到索引条 17vp；见 2.6。

### 2.2 Song Row（索引在左）

```text
x=0                                                                              x=W
|<-28->|<--48-->|<-12->|<-- 标题 / 副标题（弹性） -->|< 收藏 40 >|<4>|< 更多 40 >|<4>|<-16->|
        封面48                                                                      页面padding
```

- 索引换到左侧后，封面到屏幕左侧 = 28vp（Songs/详情行模式为 41vp），右侧恢复 16vp。

### 2.3 行尾图标细节

```text
[ 收藏热区 40 ]  4  [ 更多热区 40 ]  4
|<-9->| icon22 |<-9->|    |<-9->| icon22 |<-9->|

收藏按钮 margin：0 / 0
更多按钮 margin：左 4 / 右 4
图标在热区内：默认左右各 9；Songs/详情行模式更多图标为左 18 / 右 0
```

行尾从右往左的实际 x 位置（默认索引在右，屏幕右边缘为 `W`）：

```text
W-116      W-76    W-72      W-32   W-28   W
  |          |       |         |      |     |
[收藏热区40][4][更多热区40][4][索引槽28]
 图标右边缘 W-85  图标右边缘 W-41
```

> Songs/详情行模式：列表右边缘 W-41，更多图标右对齐后右边缘 W-45（距列表边缘 4vp），距索引条 17vp。

### 2.4 Song Card（默认：索引在右）

```text
x=0                                                                              x=W
|<-16->|[ 卡片 Wc ]|<12>|[ 卡片 Wc ]|<12>| ... |<-41->|
        封面 + 文字           封面 + 文字        索引槽28 + 间距13

可用宽 = W - 16 - 41 = W - 57
Wc = (W - 57 - 12 × (列数 - 1)) / 列数
```

- 卡片自身没有左右外边距；16 / 41 是 GridSurface 的内容 padding（索引隐藏时恢复 16 / 16）。
- 索引在左时同样是 41 / 16 互换，卡片公式中的总留白仍为 57vp。

### 2.5 字母索引槽

```text
右侧索引槽（索引在右）：
屏幕右边缘
|<-- 24 索引条 -->|<-4->|
                  贴边 margin

左侧索引槽（索引在左）：
|<-4->|<-- 24 索引条 -->|
贴边 margin          屏幕左边缘
```

- 可见条宽 24vp；贴边 margin 4vp；索引侧基础预留 28vp；Songs/详情行模式（以及带索引的卡片）列表侧总留白 41vp。
- 索引 item 17vp。

### 2.6 Songs/详情行模式特例（索引在右）

```text
x=0                                                                              x=W
|<-16->|<--48-->|<-12->|<-- 标题 / 副标题（弹性） -->|< 收藏 40 >|<4>|< 更多 40 >|<4>|<-13->|<-28->|
        封面48              文本列                        22       22           gap  索引槽28
                                                         ^9/9^   ^18/0^
```

- 列表内容右边缘 = `W - 41`（28 基础预留 + 13 间距）。
- 更多热区右 margin 仍 4vp；图标在热区内右对齐，右边缘 = `W - 45`。
- 索引条左边缘 = `W - 28`，所以图标到索引条 17vp，列表内容到索引条 13vp。
- 收藏仍在热区内居中；两图标可见间距因此变为 31vp。

## 3. 布局链说明

### 3.1 Song Row

1. `SongEntryView` 在 `listRowsLayout = true` 时渲染 `SongRow`，否则渲染 `SongCard`。
2. `SongRow` 使用 `MediaRow` 作为行骨架；`MediaRow` **没有额外左右 padding**，所以行的左右内容边缘就是外层 `GridSurface` 的 padding 边缘。Songs/详情行模式下，`LibraryRootGrid` / `CategoryDetailView` 在索引侧 padding 上再加 13vp（28 + 13 = 41vp，仅索引可见）。
3. 行尾 `Trailing`：
   - 收藏：`Row` 宽 `Theme.HIT_SIZE = 40`，无 margin，内部 `Icon` 22vp。
   - 更多：`Row` 宽 40，margin 左 4 / 右 4，内部 `Icon` 22vp；Songs/详情行模式 `moreAlignRight` 为 true 时图标在热区内右对齐（18/0），默认仍居中 9/9。
4. 封面在 `Leading` 中，尺寸 48vp，右侧留 12vp 给文字列。

### 3.2 Song Card

1. `LibraryRootGrid` 把 `paddingLeft` / `paddingRight` 传给 `GridSurface`；`CategoryDetailView` 同理。
2. `GridSurface` 的 `Grid` 使用该 padding；`SongCard` 作为 `GridItem` 内容，宽度等于 `coverSize`（由 `GridMetrics` 计算），没有额外外边距。
3. `GridMetrics` 已在卡片宽度/列数的可用宽度里额外扣除 `SONG_ROW_INDEX_GAP(13)`；实际 Grid padding 由 `LibraryRootGrid`（`indexListGap`）和 `CategoryDetailView`（`indexSidePadding()`）负责，两边不重复扣。
4. 卡片之间的间距由 `GridSurface.columnsGap = GRID_GAP = 12` 提供。

### 3.3 索引侧与留白

`LibraryRootGrid`：

```ts
paddingLeft: this.indexDisplayOnLeft ? this.indexSidePadding() : Theme.PAGE_PADDING,
paddingRight: this.indexDisplayOnLeft ? Theme.PAGE_PADDING : this.indexSidePadding(),
```

- `indexSidePadding() = this.paddingRight + (indexBarVisible() ? indexListGap : 0)`。
- 索引可见时 `this.paddingRight` 来自 `INDEX_BAR_RESERVED_WIDTH = 28`。
- Songs 行/卡片 `indexListGap = SONG_ROW_INDEX_GAP = 13`；其它 tab 卡片模式为 13、行模式为 0；选歌器为 0。
- `CategoryDetailView` 的 `indexSidePadding()` 在索引可见时同样加 13vp，行/卡片模式都生效。
- 默认智感握姿为“自动”且未检测到左手 / 固定右手 → 索引在右 → 左 16 / 右 28；带索引的 Songs/详情行与卡片为左 16 / 右 41。
- 索引在左 → 默认左 28 / 右 16；带索引的 Songs/详情行与卡片为左 41 / 右 16。

### 3.4 卡片宽度

`GridMetrics`：

```text
availableWidth = W - PAGE_PADDING(16) - rightPadding(28) - cardIndexGap(13) = W - 57
columns = floor((availableWidth + 12) / (minCardWidth + 12))
Wc = (availableWidth - 12 × (columns - 1)) / columns
```

- `GridMetrics` 在卡片宽度/列数计算里额外扣除 13vp；`LibraryRootGrid` / `CategoryDetailView` 只负责实际 padding，避免重复。
- 详情卡片的 `detailAvailableWidth()` 同样按详情侧 padding（28）再减 13vp，得到 `W - 57`。
- 索引隐藏时 `cardIndexGap = 0`、`rightPadding = 16`，可用宽恢复 `W - 32`。
- 窄屏 `minCardWidth = 92`；宽屏 `minCardWidth = 150`。
- 列数还会受最大列数限制；具体列数按设备宽度计算。

## 4. 源码位置

| 文件 | 相关值 |
|---|---|
| `entry/src/main/ets/common/Theme.ets` | `PAGE_PADDING = 16`、`ROW_TWO_LINE = 72`、`ROW_COVER = 48`、`HIT_SIZE = 40`、`ACTION_ICON = 20` |
| `entry/src/main/ets/common/library/LibraryConstants.ets` | `GRID_GAP = 12`、`INDEX_BAR_RESERVED_WIDTH = 28`、`SONG_ROW_INDEX_GAP = 13`、`ALPHABET_ITEM_SIZE = 17`、`ALPHABET_BAR_WIDTH = 24`、`ALPHABET_BAR_LEFT/RIGHT = 4`、`GRID_CARD_MIN_WIDTH = 150`、`GRID_CARD_MIN_WIDTH_NARROW = 92` |
| `entry/src/main/ets/components/SongRow.ets` | `ACTION_ICON_SIZE = 22`、`COVER_TRAILING_GAP = 12`、`MORE_ACTION_GAP = 4`、`MORE_ACTION_RIGHT_INSET = 4`；收藏/更多热区 `Theme.HIT_SIZE`；`moreAlignRight` 控制 Songs/详情行模式更多图标右对齐 |
| `entry/src/main/ets/components/SongCard.ets` | 卡片宽度 `coverSize`，无左右外边距；卡片内收藏图标 20vp、更多悬浮图标 15vp / 容器 27vp / margin 8vp |
| `entry/src/main/ets/components/MediaRow.ets` | 行骨架无额外左右 padding；最小高度 `Theme.ROW_TWO_LINE` |
| `entry/src/main/ets/pages/index/components/LibraryRootGrid.ets` | `paddingLeft` / `paddingRight` 的侧别切换；`indexListGap` 只在索引可见时累加到索引侧 |
| `entry/src/main/ets/pages/index/GridMetrics.ets` | `rightPadding = 28`、`cardIndexGap = 13`、可用宽 `W - 57`、卡片宽度公式；详情可用宽同样减 13 |
| `entry/src/main/ets/pages/index/components/CategoryDetailView.ets` | `indexSidePadding()` 在索引可见时加 13vp；行模式 `moreAlignRight` |
| `entry/src/main/ets/pages/index/components/PlaylistsView.ets` | 卡片模式传 `indexListGap = 13`，行模式为 0 |
| `entry/src/main/ets/components/library/AlphabetIndexBar.ets` | 索引条 24vp、左右 margin 4vp、item 17vp |
| `entry/src/main/ets/components/library/AlphabetIndexHost.ets` | 左右索引槽 28vp |
| `entry/src/main/ets/pages/index/components/SongEntryView.ets` | row / card 模式切换；`moreAlignRight` 仅透传给 SongRow |
| `entry/src/main/ets/pages/index/components/SongListView.ets` | 歌曲列表的 `GridSurface` / `LazyForEach`，行模式为单列、卡片模式多列；Songs 行/卡片传 `moreAlignRight` 与 `indexListGap`，其它 tab 仅卡片模式传 `indexListGap` |

## 5. 备注

- **单位**：以上均为 vp；实际像素 = vp × 屏幕密度。
- **行高**：72vp 是 `minHeight`，标题两行时行高可能增加。
- **图标宽度**：22vp 是图标可见宽度；点击热区是 40vp，二者不要混用。
- **索引宽度**：24vp 是可见条宽；列表基础预留 28vp 包含贴边 margin 4vp；Songs/详情行模式及带索引卡片在索引可见时为 41vp。
- **Songs/详情行模式特例**：索引侧 41vp（28 + 13）；更多图标右对齐（热区 18/0），距列表右边缘 4vp、距索引条 17vp。选歌器仍 28vp、更多图标居中 9/9；卡片和详情索引可见时为 41vp；详情行模式更多图标右对齐。
- **SongCard 图标**：卡片内的收藏图标是 20vp（`Theme.ACTION_ICON`），不是行模式的 22vp；卡片右上更多按钮为 27vp 容器 / 15vp 图标 / 8vp margin。
- **详情/选歌器**：`CategoryDetailView` 索引可见时左右为 16 / 41（索引在左时互换），行/卡片模式都加 13vp；`PlaylistSongEditor` 仍为 16 / 28。详情卡片列宽由详情页自己的 `GridMetrics` 计算（已含 13vp）。
- **默认侧别**：智感握姿默认“自动”，未检测到左手时索引在右 → 16 / 28；自动检测到左手或固定左手后索引在左 → 28 / 16。Songs/详情行模式及带索引卡片在索引可见时索引侧为 41（另一侧 16），左右镜像。
