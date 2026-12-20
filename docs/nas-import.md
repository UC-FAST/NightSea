# NAS 连接管理与播放（WebDAV / SMB / DLNA）

## 范围

- 支持 WebDAV（HTTP/HTTPS + Basic Auth）、SMB2/3（libsmb2 + 用户名/密码或访客）与只读 DLNA。
- WebDAV 与 SMB 支持目录浏览、下载导入、上传、在线播放与在线元数据/封面；DLNA 只读浏览/播放/下载。
- SMB 在线播放经 `MediaSourceLoader` 直接读取远端分块，在线元数据/封面经直连 SMB Range 读取标签区并复用已认证连接。
- 设置页与导入菜单中的 NAS 入口负责连接的新增、编辑、删除。
- NAS 标签页负责远端目录浏览、下载导入与上传目标浏览。
- FTP、SFTP、NFS 不在本期范围。
- WebDAV 同步文件夹功能已移除；本地音乐文件夹同步不受影响。

## HarmonyOS 26 公开 API 支持矩阵

| 协议 | 协议级公开 API | 可用能力 | 本期 |
|---|---|---|---|
| WebDAV | 无专用客户端 | `@ohos.net.http` 的 `customMethod`（API 23+）发送 PROPFIND；`requestInStream` 流式读取/下载 | 做（浏览/在线播放/下载/上传） |
| FTP | 无 | `TCPSocket` 自行实现协议 | 不做 |
| DLNA | 无浏览 API（AVSession 只有投播） | `MulticastSocket` + HTTP 自行实现 SSDP/ContentDirectory | 做（只读浏览/播放/下载） |
| SMB | 无 | 集成 libsmb2 源码，经 OHOS NDK CMake 编译 `libsmb2.so` + NAPI `libnightsea_smb.so`（arm64-v8a 真机与 x86_64 模拟器）；播放走 `MediaSourceLoader`，元数据走直连 Range | 做（浏览/下载/上传/在线播放/在线元数据；双 ABI 原生库） |
| SFTP | 无 | 需移植 libssh2 | 不做 |
| NFS | 无 | 需移植 libnfs | 不做 |

## HTTP / 证书

- 纯 HTTP：Network Kit 默认允许明文，当前工程没有 `network_config.json`。
- 自签名 HTTPS：连接表单开启「允许自签名证书」后，请求设置 `remoteValidation: 'skip'`（API 18+）。
- 更安全的替代方案是 `caData` / `caPath` 信任单张证书；`skip` 会关闭全部服务端身份校验。
- HTTP Basic 的密码在局域网明文传输；UI 已提示优先使用 HTTPS。

## 架构

> 代码命名：跨协议 NAS 抽象统一使用 `Nas*`，仅真正 WebDAV 协议逻辑保留 `WebDav*`；旧名→新名映射与保留值见 `docs/naming-compatibility.md`。

- `model/NasConnection.ets`：连接/目录项/错误模型与归一化（支持 `webdav` / `smb` / `dlna`）。
- `common/NasPath.ets`：远端路径与连接副标题；`service/nas/WebDavUrl.ets`：WebDAV URL 编码与 href 转换（协议专用）。
- `common/NasDedup.ets`：导入去重稳定键（SMB 按独立协议键隔离）。
- `service/nas/WebDavXml.ets`：纯 ArkTS XML 事件扫描 + 207 Multi-Status 解析。
- `service/nas/NasClient.ets`：单连接门面，按协议分派 WebDAV/DLNA/SMB。
- `service/nas/HttpDownloader.ets`：`requestInStream` 流式写入文件。
- `service/nas/NasConnectionStore.ets`：RDB 保存连接元数据。
- `service/nas/NasSecretStore.ets`：Asset Store Kit 保存密码。
- `service/nas/NasImportController.ets`、`NasBrowseController.ets`、`NasDownloadController.ets`：连接、NAS 浏览/下载/导入状态机。
- `pages/index/sheets/nas/*`：连接列表、协议选择（WebDAV/SMB/DLNA）与新增/编辑表单。
- `entry/src/main/cpp/libsmb2/`：vendored libsmb2 源码与 LGPL 许可文件。
- `entry/src/main/cpp/CMakeLists.txt`、`smb_bridge.*`、`smb_napi.cpp`：构建无版本 `libsmb2.so` 与 NAPI 模块 `libnightsea_smb.so`，提供连接、列目录、分块读写、建目录、改名、删除的 Promise 接口；通过 `-Os`、函数分段、`--gc-sections`、去符号与 `-Wl,--version-script=libsmb2.map` 裁剪未使用代码。
- `entry/src/main/cpp/libsmb2.map`：libsmb2 导出符号白名单，仅导出 `smb_bridge.cpp` 使用的 25 个 API（`local: *;`）；SMB 服务端、共享枚举、notify/lock/echo/copychunk 等未使用 API 不再导出并被链接器回收。
- `entry/src/main/cpp/types/libnightsea_smb/`：NAPI 类型声明与本地 ohpm 包描述。
- `entry/src/main/ets/common/SmbRules.ets`：SMB 根路径（共享名/基准目录）、路径映射、目录项过滤排序、原生错误码映射与 ABI 能力判断 `isSmbAbiSupported`。
- `entry/src/main/ets/service/smb/SmbNativeLoader.ets`：按 `deviceInfo.abiList` 判断运行环境，ABI 列表包含 `arm64-v8a` 或 `x86_64`（arm64 真机与 x86_64 模拟器）时通过 `loadNativeModule('libnightsea_smb.so')` 按需加载并缓存原生模块；其他 ABI 直接返回 `SMB_RUNTIME_UNSUPPORTED`，不触发 `.so` 加载。
- `entry/src/main/ets/service/smb/SmbClient.ets`：SMB 客户端，负责共享内路径换算、256KB 分块上传/下载、进度/取消与临时文件清理；构造时不加载原生库，首次连接时经 loader 按需获取。
- `entry/src/main/ets/service/smb/SmbDiscoveryRules.ets`、`SmbDiscoveryService.ets`：SMB 局域网发现（mDNS `_smb._tcp` + 同网段 IPv4 TCP 445 探测、候选合并、表单回填字段）。
- `entry/src/main/ets/service/smb/SmbHttpBridge.ets`、`SmbClientPool.ets`、`SmbHttpRules.ets`：按随机 token 登记 SMB 流源；在线播放通过 `MediaSourceLoader` 回调分块读取，在线元数据通过 `NasStreamSource.readRange` 直连读取；已认证 `SmbClient` 按连接池复用，token 释放/删除连接时关闭文件句柄并归还或清理连接。
- `entry/src/main/ets/service/nas/NasOnlineMetadataController.ets`：SMB 源跳过 `AVMetadataExtractor`，直接按扩展名解析 mp3/flac/ogg 标签并读取内嵌封面；FLAC/OGG 前缀读取按解析器 `requiredBytes` 增量补读，避免从偏移 0 重复下载。
- `entry/src/main/ets/service/nas/WebDavDiscoveryService.ets`：mDNS 查询 `_webdav._tcp` / `_webdavs._tcp`。
- `entry/src/main/ets/service/dlna/DlnaDiscoveryService.ets`：SSDP 组播发现 DLNA MediaServer。
- NAS 标签页复用连接与远端目录模型，提供浏览、下载导入与上传；SMB 在线播放经 `MediaSourceLoader`、在线元数据/封面经直连 Range 加载。

## 入口

1. 设置 → 存储 → NAS连接管理：连接列表、新增、编辑、删除。
2. 导入音乐 → 新增 WebDAV 连接：连接列表与新增/编辑表单，不进入目录浏览。
3. NAS 标签页：连接数量大于 0 时显示；唯一连接直接进入该连接目录；多个连接显示连接根列表。

## NAS 标签页约定

- NAS 目录与文件不写入本地曲库；在线播放使用内存队列。
- 下载导入到 `cacheDir/webdav/<uuid>.<ext>`（NAS 标签页操作为 `cacheDir/webdav-tab/<uuid>.<ext>`；目录名为历史保留值，见 `docs/naming-compatibility.md`），导入完成后删除临时文件。
- `Song.sourcePath` 写 `webdav://<connectionId><remotePath>`，并保留用于导入层与在线播放。
- `Song.sourceFolder` 写 `webdav://<connectionId><basePath>`。
- 远端文件名去扩展名后作为无内嵌标题时的展示标题。
- 下载前去重按稳定远端身份匹配：协议 + 主机 + 有效端口 + 用户名 + basePath + 远端路径；connectionId 只用于把历史歌曲映射回连接，不参与最终键。
- 同一次运行内删除连接会保留连接元数据快照，重新添加同一端点后仍可匹配；快照不持久化，重启后删除再添加会重新下载。
- 稳定身份不比较 ETag、大小或修改时间，也不检查本地文件是否丢失；远端改名/移动或同内容不同路径仍由下载后的内容指纹兜底去重。
- NAS 目录管理模式中的「下载并导入」仍可用。
- NAS 音频行/卡片的「更多」菜单只提供「下载并导入」与「歌曲信息」；在线歌曲不提供收藏、队列、歌单、分享或删除操作。
- NAS 在线播放的播放页/歌词页右上角「更多」同样只提供「下载并导入」与「歌曲信息」；本地歌曲的播放菜单不受影响。
- 在线播放队列面板支持「清空播放列表」与单行移除：清空或删除当前曲后当前歌曲继续播放；删除当前曲仅从列表移除，上一首/下一首仍按原位置继续；删到空列表后只提示播放列表为空。
- 在线切歌后自动应用会话内歌词缓存；无缓存时自动按网易云/QQ/LRCLIB 检索。
- 列表循环模式下，最后一首自然播完或手动点「下一首」都会回到第一首继续播放；顺序播放模式下自然播完停在最后一首末尾，手动点「下一首」Toast「已经是最后一首」，不改变播放状态。
- 播放页/播控中心「上一首」与本地一致：当前进度超过 10 秒先回到本曲开头；列表循环模式在第一首回到最后一首，顺序播放模式在第一首 Toast「已经是第一首」，清空队列后 Toast「播放列表为空」；Mini 播放器/滑动切歌仍为强制切歌，列表循环下前后预览会在队列两端回绕。
- NAS 根连接列表与目录详情下拉刷新保持现有列表可见，刷新头显示 LoadingProgress；首次进入连接/目录仍显示整页加载态。
- NAS 连接行/卡片在连接与首次列目录期间显示 LoadingProgress；连接期间选择其他连接会中止当前请求并立即尝试新连接；被取消的旧尝试不弹错误 Toast，同一行重复点击不会重复发起请求。
- NAS 列表行下载/导入时，封面遮罩、LoadingProgress 与环形进度共用封面框：环直径不得超过封面，避免覆盖层整体偏离封面中心；网格卡片沿用内缩环。
- NAS 元数据加载只更新行内标题/歌手/专辑/封面等内容，不改变当前列表顺序；仅在手动排序/切换方向、下拉刷新/重新进入目录或搜索条件变化时重新排序。
- NAS 排序面板新增「文件顺序」：升序保持 NAS 返回顺序，降序反向；每次进入 NAS 页面自动切回该排序，首次默认升序，方向沿用现有状态。
- 在线歌曲信息展示文件名、格式、时长、大小、平均码率、连接名与远端路径，不读取本地文件、歌词或响度信息。

## 已移除能力

- 设置页 NAS 文件浏览：连接行点击改为编辑，不再进入远端目录。
- 全局 WebDAV 入口的目录浏览与下载：入口只做连接管理。
- WebDAV 同步文件夹：不再显示同步区块、不再扫描/自动同步；历史同步配置不再读取。
- 已导入本地的歌曲保留；`nightsea_webdav_sync` 旧配置成为未使用数据。
- 本地音乐文件夹同步（导入音乐 → 同步文件夹、设置页音乐文件夹）保持不变。

## 手工验证

1. 设置 → 存储显示「NAS连接管理」。
2. 打开 NAS连接管理：只显示连接列表/新增/编辑/删除；没有同步文件夹区块。
3. 点击连接行：进入编辑表单，不进入目录、不触发下载。
4. 导入音乐 → 「新增 WebDAV 连接」：面板标题一致；保存后回连接列表，不出现目录浏览。
5. 添加/编辑连接 → 保存：只做本地校验并持久化，不发起 PROPFIND。
6. 编辑已有连接 → 测试连接：密码留空时沿用已保存密码；成功提示「连接成功」。
7. NAS 标签页：可浏览连接目录、在线播放、下载并导入。
8. 导入音乐 → 同步文件夹：本地音乐文件夹同步仍正常。
9. 重启应用：连接仍在，密码可继续使用；不触发 WebDAV 同步。
10. NAS 音频播放后进入播放页/歌词页：右上角「更多」显示「下载并导入」与「歌曲信息」两项；本地歌曲播放菜单保持原样。
11. 列表循环模式下在线播放到最后一首：自然播完自动回到第一首，手动点「下一首」也回到第一首；顺序播放模式下自然播完停在末尾，手动点「下一首」Toast「已经是最后一首」。
12. 在线切歌：新歌有会话歌词缓存时立即显示，无缓存时自动检索。
13. 播放队列面板：在线队列显示「清空」；清空后列表为空、当前歌曲继续播放，再点「下一首」提示播放列表为空。
14. 在线播放超过 10 秒点「上一首」：回到本曲开头；不足 10 秒切上一首；列表循环模式第一首回到最后一首，顺序播放模式第一首提示「已经是第一首」。Mini 播放器上一首保持强制切歌；左右滑动预览在列表循环下队首显示最后一首、队尾显示第一首。
15. 播放队列中删除 NAS 歌曲：非当前曲直接消失；删除当前曲后歌曲继续播放且仅移出列表；删空后上一首/下一首提示播放列表为空。
16. NAS 根连接列表/目录详情下拉刷新：已有列表保持可见，顶部显示加载图标；刷新失败时旧列表保留；首次进入连接/目录仍显示整页加载态。
17. NAS 连接中：对应行/卡片显示 loading；连接不存在 IP 时等待期间可点击其他连接，旧尝试被取消且不弹错误，新连接立即开始并成功打开目录。
18. NAS 元数据加载：行内标题/歌手/封面原地更新，列表位置不跳动；手动排序/切换方向、下拉刷新或搜索变化时才重新排序。
19. NAS 排序：进入目录默认「文件顺序」，升序与服务器返回顺序一致，降序反向；离开 NAS 再进入自动切回该排序。
20. NAS 列表行下载/导入：遮罩、loading 与进度环三者同心，环贴住 48vp 圆形封面边缘，无整体偏移；排队为空环 + download 图标居中；网格卡片内缩环不变。
21. 添加连接 → 协议选择显示「SMB / Samba」卡片；新建 SMB 表单默认端口 445、隐藏 TLS/自签名选项，根路径提示首段为共享名；根路径为 `/` 时保存/测试提示需填写共享名。
22. SMB 连接保存/重启/云同步后仍在；测试连接成功/认证失败/共享不存在/主机不可达分别显示对应错误；认证失败时可使用就地登录框更新用户名密码后重试浏览。
23. SMB 目录只显示目录与音频文件、目录优先排序；进入/返回/下拉刷新正常；点击 SMB 音频播放或「全部播放」可进入在线播放并持续播放，进度正常推进，切换下一首正常；可见范围歌曲的在线元数据（标题/歌手/专辑）与内嵌封面更新且无明显逐首卡顿。
24. SMB 音频「下载并导入」：进度/取消/部分失败提示与 WebDAV 一致，取消或失败不留半文件，重复导入按稳定键跳过；导入后的本地歌曲可正常播放。
25. 上传到 SMB：选择 SMB 连接浏览目录、新建文件夹、上传单首/多首、重名自动加 `(1)`；上传中取消/失败后远端 `.part` 临时文件 best-effort 清理；临时文件改名不覆盖已有文件；认证失败后登录框重试续传。
26. 日志中不出现 SMB 密码；操作期间界面不因原生 SMB I/O 明显卡顿。
27. 协议选择页「局域网设备」可同时出现 WebDAV、SMB、DLNA 候选；SMB 候选带 SMB 徽标，mDNS 广播设备显示设备名，仅 445 探测到的主机显示 IP。
28. 点击 SMB 候选进入新建 SMB 表单：回填名称、主机与端口（445 不预填），根路径保持 `/` 并提示需填共享名；点「停止搜索」/「重新扫描」后旧候选清空且不卡顿。
29. 真机（arm64-v8a）安装 HAP：SMB 协议卡片、发现、连接、浏览、下载导入、上传/新建文件夹/改名/删除均正常；日志无 `libnightsea_smb.so`/`libsmb2.so` 加载或未定义符号错误。
30. x86_64 模拟器安装同一 HAP：安装成功（不再报 9568347）、应用正常启动；协议选择页显示 SMB 卡片，可按需加载 `libnightsea_smb.so`/`libsmb2.so` 并连接/浏览/播放 SMB（有可访问的 SMB 服务时）；日志无 native 加载或未定义符号错误。
31. 打包产物同时包含 `libs/arm64-v8a/` 与 `libs/x86_64/` 原生库（各含 `libnightsea_smb.so`、`libsmb2.so`、`libc++_shared.so`），不含其他 ABI；HAP 内 `libsmb2.so` 无 share_enum/echo/lock/notify/server 等未使用导出。

## SMB 约定与实现要点

- 连接协议为 `smb`，默认端口 445；`rootPath` 首段为共享名，其余为共享内子目录（如 `/music`、`/music/专辑`），不支持根目录共享枚举。
- 远端路径在 `SmbRules`/`SmbClient` 中由连接内逻辑路径换算为共享内绝对路径；目录项只保留目录与音频文件，排序与 WebDAV 一致。
- 原生层以 OHOS NDK CMake 编译 `libsmb2.so`，NAPI 模块 `libnightsea_smb.so` 暴露 Promise 接口（连接/stat/列目录/openRead/read/openWrite/write/closeFile/mkdir/rename/unlink/close）；每个连接串行化底层调用，读写/列目录在原生 worker 线程执行。
- 下载/上传使用 256KB 分块与进度回调，取消在每个分块前生效；上传完成后使用不覆盖目标的 rename；失败/取消 best-effort 删除临时 `.part` 文件。
- 连接与密码：密码仅保存在 `NasSecretStore` 和内存中，不写入 `protocolConfig`/云同步表/日志；libsmb2 的随机数来源优先使用系统 `/dev/urandom`。
- 去重稳定键对 SMB 使用独立的 `smb` 协议前缀 + host + port + username，并由 `rootPath` 区分共享名与子目录；WebDAV 旧键格式保持不变。
- libsmb2 为 LGPL-2.1，源码与 `COPYING`/`LICENCE-2.1` 保留在 `entry/src/main/cpp/libsmb2/`，作为独立 `libsmb2.so` 打包以便替换。
- SMB 局域网发现：mDNS 查询 `_smb._tcp`（发现广播服务名与地址）；同时取默认网络 IPv4 地址做 TCP 445 端口探测（并发 24、单次超时 500ms、总预算 6 秒、`/24` 以下限制为本地 `/24`、最多 254 个地址）。探测只建立 TCP 连接并立即关闭，不发送凭据或 SMB 报文。
- 候选按 `host:port` 去重，mDNS 名称优先于 IP 字面量名称；发现阶段不枚举共享名，因此点击候选回填后根路径仍为 `/`，共享名与账号密码由用户填写。
- ABI 与模拟器：`entry/build-profile.json5` 的 `abiFilters` 为 `arm64-v8a` 与 `x86_64`，HAP 同时打包两套原生库（`libnightsea_smb.so`、`libsmb2.so`、`libc++_shared.so`）；`SmbNativeLoader` 依据 `deviceInfo.abiList` 判断是否包含 `arm64-v8a` 或 `x86_64`，其他 ABI 不调用 `loadNativeModule`，不会加载 `libnightsea_smb.so`/`libsmb2.so`。非支持环境隐藏 SMB 协议卡片并跳过 SMB 发现，已有 SMB 连接操作返回 `SMB_RUNTIME_UNSUPPORTED`（文案“当前环境不支持 SMB”）。x86_64 模拟器包含匹配 ABI 的原生库，不再触发安装器 9568347（install parse native so failed）。
- 原生库裁剪：`libsmb2.map` 白名单只导出 bridge 使用的 25 个符号；CMake 对 `smb2`/`nightsea_smb` 启用 `-Os -ffunction-sections -fdata-sections` 与 `-Wl,--gc-sections -Wl,-s`，并从构建中排除当前配置下为空的 `quic.c`、`smbdirect.c`、`krb5-wrapper.c`。未删除 vendored 源码，保留独立 `libsmb2.so` 可替换性与 LGPL 对应源码。
- SMB 在线播放：`SmbHttpBridge` 用随机 token 登记流源并生成仅承载 token 的 URL；`AudioService` 保留 `MediaSourceLoader` 与 `MediaSource` 引用并注册 loader delegate，播放器通过 open/read/close 回调按 64KB 分块 `respondData`，响应头 `content-length` 使用小写、仅在文件末尾 `finishLoading(SUCCESS)`；不依赖本机 HTTP 监听或系统代理绕过。
- SMB 在线元数据与封面：`NasOnlineMetadataController` 检测到 `NasStreamSource.readRange` 后跳过 `AVMetadataExtractor` 与 `HttpRangeReader`，直接经 SMB 分块读取标签区；`SmbClientPool` 按连接复用已认证客户端（每连接最多 2 个空闲、120s TTL，连接删除或读取失败时清理），避免每首歌重新握手认证。
- 体积基线（default debug HAP）：改造前 HAP 14,055,209 字节（arm64 `libsmb2.so` 443,688、`libnightsea_smb.so` 224,392；另有 x86_64 两份共 643,696）；裁剪后 HAP 11,703,242 字节（arm64 `libsmb2.so` 164,696、`libnightsea_smb.so` 104,560；无 x86_64 库）；恢复双 ABI 后 HAP 13,454,221 字节（arm64 `libnightsea_smb.so` 104,560、`libsmb2.so` 164,696；x86_64 `libnightsea_smb.so` 104,056、`libsmb2.so` 168,272；另 x86_64 `libc++_shared.so` 1,294,904）。

## 已知限制

- WebDAV 仅 Basic Auth；不支持 Digest / NTLM / 2FA。
- SMB 仅支持 SMB2/SMB3（libsmb2 默认协商），不支持 SMB1、Kerberos、独立域名字段与共享列表枚举；不支持需要客户端未编译加密算法/OpenSSL 的服务器配置。
- SMB 局域网发现不枚举共享名、不做 NetBIOS 名称查询与 IPv6 子网扫描；Windows 默认不广播 `_smb._tcp`，依赖 445 探测；若路由器开启 AP 隔离、防火墙拦截 445 或网络为 IPv6-only，可能发现不到，仍可手动填写连接。
- 445 探测只证明端口开放，不验证服务是否为 SMB；发现阶段不会向主机发送任何账号密码，点击候选后仍需用户手动填写共享名并保存/测试连接。
- SMB 支持 arm64-v8a 真机与 x86_64 模拟器（HAP 同时打包两套原生库）；其他 ABI（如 armeabi-v7a）不提供 SMB（按 ABI 判断，不依赖未公开的模拟器标识）。
- SMB 在线元数据仅解析 mp3/flac/ogg/oga/opus 标签，不调用系统 `AVMetadataExtractor`；其他扩展名不提供在线元数据/封面。SMB 在线播放依赖 API 18+ `MediaSourceLoader`。
- 不做断点续传、失败自动重试。
- 单目录条目较多时使用 ForEach 渲染；如遇超大目录再切换 LazyForEach。
- 密码依赖 Asset Store Kit；不可用时保存会提示失败，不会降级为明文。
- 历史 WebDAV 同步配置不会自动删除，但不再被读取或执行。
