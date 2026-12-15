项目：C:\Users\ywt-y\Documents\DevEco\NightSea（HarmonyOS / ArkTS + DevEco，NightSea）。
开工前先读：AI守则.md、.ai/lessons.md、.ai/state.md（重点看「歌曲列表封面加载性能优化」等已有记录）。

现象：
1. 平板横屏（分辨率：2800*1840，曲库约150首）下，曲库「歌曲」页切到 SongRow 列表布局（listRowsLayout=true，SongEntryView -> SongRow，宽屏多列 GridSurface）时，一屏条目很多；上下快速滑动（含惯性甩动）出现明显卡顿/掉帧。
2. 点击 LibraryLocateButton（Index.ets 的 locateCurrentSong / locateInPlaylists / scrollDetailToSong）定位当前播放歌曲也很卡顿：包括歌曲页 scrollToIndex(flatIndex, true, ScrollAlign.CENTER) 的长距离平滑定位，以及分组/歌单/专辑/歌手/文件夹/NAS 路径下先打开二级页、延迟后再平滑定位的路径。

请先定位根因、再修复：
- 先给出主线程 / 渲染 / CPU / IO 层面的根因与代码证据（文件:行、调用链、触发频率），不要只凭猜测改代码；若无法真机 profile，说明判断依据和后续验证方法。
- 重点排查但不限于：SongRow 单行构建与滚动中的更新成本（MediaRow、PlayingBadge、CloudStateBadge、CoverDownloadRing/CoverArt、手势/长按、无障碍文本、I18n、每行读取的 vm 状态与云同步角标计算等）；LazyForEach 的 item 生成与 key、GridSurface 的 cachedCount、SongEntryView/SongRow 的参数传递；onScrollIndex/onVisibleRange 与字母索引；封面加载（CoverCacheStore/CoverDecodeQueue/CoverArt、缩略图/大图内存池、deferLoad 90ms、并发解码、PixelMap 回写与 Image 绑定、LRU 淘汰）；定位动作里的 scrollToIndex 平滑动画、打开二级页时的列表重建与延迟任务。
- 可以做结构性优化（减少每行节点/无效刷新、拆分或复用组件、调整定位策略等），但必须保持现有交互语义：定位仍进入正确页面并居中当前歌曲，失败 Toast 与失败图标行为不变。

约束：
- 严格遵守 AI守则.md；ArkTS 不用 any/unknown/as/动态属性，V1/V2 状态管理不混用；不改数据库 schema、权限、资源语义；不碰 build/、.hvigor/、oh_modules/、SDK/签名配置；不顺手重构无关文件。
- 背景：之前尝试过「滚动期间暂停封面加载」并已撤销，当前代码没有该逻辑，不要假设它存在；已有优化见 .ai/state.md，先理解再决定保留或调整。
- 涉及 UI 的自动测试或点击操作先问我，经同意再做；不要擅自安装/卸载、清数据或改系统设置。

验收标准：
- 给出可对比的依据（掉帧/帧耗时日志、定位耗时或明确的人工验证步骤与预期）。
- 平板横屏 SongRow 布局上下快滑明显改善；点击 LibraryLocateButton 定位无明显卡顿/长冻帧，且仍能找到并居中当前播放歌曲（含歌曲页、分组页、歌单页、NAS 在线等分支）。
- 无回归：SongCard 网格、竖屏/手机/折叠屏、各 Tab、详情页与弹层、管理/选择模式、收藏/更多/长按、播放中与云/NAS 徽标、封面显示、字母索引、定位失败 Toast/失败图标。
- 交付：根因说明、改动清单（路径:行）、build / lint / 单测结果、最多 5 条待人工验收项（每条写清看哪里 + 期望什么）。
