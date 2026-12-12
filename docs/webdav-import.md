# WebDAV 连接管理与 NAS 播放

## 范围

- 只支持 WebDAV（HTTP/HTTPS + Basic Auth）。
- 设置页与导入菜单中的 WebDAV 入口只负责连接的新增、编辑、删除。
- NAS 标签页负责远端目录浏览、在线播放与下载导入。
- SMB、DLNA、FTP、SFTP、NFS 不在本期范围。
- WebDAV 同步文件夹功能已移除；本地音乐文件夹同步不受影响。

## HarmonyOS 26 公开 API 支持矩阵

| 协议 | 协议级公开 API | 可用能力 | 本期 |
|---|---|---|---|
| WebDAV | 无专用客户端 | `@ohos.net.http` 的 `customMethod`（API 23+）发送 PROPFIND；`requestInStream` 流式读取/下载 | 做 |
| FTP | 无 | `TCPSocket` 自行实现协议 | 不做 |
| DLNA | 无浏览 API（AVSession 只有投播） | `MulticastSocket` + HTTP 自行实现 SSDP/ContentDirectory | 不做 |
| SMB | 无 | 系统级 Samba 能力不对三方开放，需移植 libsmb2 | 不做 |
| SFTP | 无 | 需移植 libssh2 | 不做 |
| NFS | 无 | 需移植 libnfs | 不做 |

## HTTP / 证书

- 纯 HTTP：Network Kit 默认允许明文，当前工程没有 `network_config.json`。
- 自签名 HTTPS：连接表单开启「允许自签名证书」后，请求设置 `remoteValidation: 'skip'`（API 18+）。
- 更安全的替代方案是 `caData` / `caPath` 信任单张证书；`skip` 会关闭全部服务端身份校验。
- HTTP Basic 的密码在局域网明文传输；UI 已提示优先使用 HTTPS。

## 架构

- `model/WebDavConnection.ets`：连接/目录项/错误模型与归一化。
- `common/WebDavPath.ets`：远端路径、URL 编码、href 转换、去重键。
- `service/webdav/WebDavXml.ets`：纯 ArkTS XML 事件扫描 + 207 Multi-Status 解析。
- `service/webdav/WebDavClient.ets`：PROPFIND 列目录、连接测试、下载。
- `service/webdav/HttpDownloader.ets`：`requestInStream` 流式写入文件。
- `service/webdav/WebDavConnectionStore.ets`：Preferences 保存连接元数据。
- `service/webdav/WebDavSecretStore.ets`：Asset Store Kit 保存密码。
- `service/webdav/WebDavImportController.ets`：连接、NAS 浏览/下载/导入状态机。
- `pages/index/sheets/webdav/*`：连接列表与新增/编辑表单。
- NAS 标签页复用连接与远端目录模型，提供在线播放与下载导入。

## 入口

1. 设置 → 存储 → NAS连接管理：连接列表、新增、编辑、删除。
2. 导入音乐 → 新增 WebDAV 连接：连接列表与新增/编辑表单，不进入目录浏览。
3. NAS 标签页：连接数量大于 0 时显示；唯一连接直接进入该连接目录；多个连接显示连接根列表。

## NAS 标签页约定

- NAS 目录与文件不写入本地曲库；在线播放使用内存队列。
- 下载导入到 `cacheDir/webdav/<uuid>.<ext>`，导入完成后删除临时文件。
- `Song.sourcePath` 写 `webdav://<connectionId><remotePath>`，用于跨会话去重。
- `Song.sourceFolder` 写 `webdav://<connectionId><basePath>`。
- 远端文件名去扩展名后作为无内嵌标题时的展示标题。
- 重复导入先按远端键过滤；远端改名/移动时由现有内容指纹兜底去重。
- NAS 目录管理模式中的「下载并导入」仍可用。
- NAS 音频行/卡片的「更多」菜单只提供「下载并导入」与「歌曲信息」；在线歌曲不提供收藏、队列、歌单、分享或删除操作。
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

## 已知限制

- 仅 Basic Auth；不支持 Digest / NTLM / 2FA。
- 不做断点续传、失败自动重试。
- 单目录条目较多时使用 ForEach 渲染；如遇超大目录再切换 LazyForEach。
- 密码依赖 Asset Store Kit；不可用时保存会提示失败，不会降级为明文。
- 历史 WebDAV 同步配置不会自动删除，但不再被读取或执行。
