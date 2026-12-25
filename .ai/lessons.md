# 错题本

## hvigorw 单测

- 场景：在 NightSea 项目根目录跑 hypium 单测。
- 错误写法：`.\hvigorw.cmd --mode module -p module=entry@default -p product=default -p buildMode=debug test`
  （项目根没有 hvigorw wrapper，且当前 shell 未设置 `DEVECO_SDK_HOME`）。
- 正确写法：

  ```powershell
  $env:DEVECO_SDK_HOME='C:\Program Files\Huawei\DevEco Studio\sdk'
  & 'C:\Program Files\Huawei\DevEco Studio\tools\hvigor\bin\hvigorw.bat' --mode module -p module=entry@default -p product=default -p buildMode=debug test
  ```

- SDK 配置错误时先执行 `...hvigorw.bat --stop-daemon` 再重跑。历史已知失败的 `FolderSyncGuard.test.ets:18` 已修复；2026-12-15 全量单测 544/544 通过。

## devecocli UI 坐标

- 场景：根据 `ui screenshot` 目测点击，平板/手机坐标与 `ui click` 实际坐标不一致。
- 错误写法：直接使用截图上的像素坐标点击。
- 正确写法：先 `ui layout --depth 20 --format json`，用节点 `bounds` 计算中心点再 `ui click`；截图可能被缩放，不能作为点击坐标来源。

## Git Bash 调用 pwsh 的引号

- 场景：在 Git Bash（Claude Code 的 Bash 工具）里转调 pwsh 执行 devecocli。
- 错误写法：`pwsh -NoProfile -Command "& \"$env:APPDATA\npm\devecocli.cmd\" build"`
  （外层双引号让 bash 先展开 `$env`，变成 `:APPDATA\npm\...`，pwsh 报 term not recognized；且 `echo $?` 仍可能是 0，误判成功）。
- 正确写法：外层用单引号，交给 pwsh 展开：

  ```bash
  pwsh -NoProfile -Command '& "$env:APPDATA\npm\devecocli.cmd" build; exit $LASTEXITCODE'
  ```

## devecocli check lint 指定路径

- 场景：想只检查新建（未跟踪）的 .ets 文件是否引入 lint 告警。
- 错误写法：`devecocli check lint entry/src/main/ets/service/audio/Foo.ets`（或目录）
  （实测不按路径收敛：要么 `Files checked: 0`，要么报出无关目录的文件；`--incremental` 只看 git 已知改动，未跟踪的新文件不一定被检查）。
- 正确写法：全量跑并输出 JSON，再按文件过滤：

  ```bash
  pwsh -NoProfile -Command '& "$env:APPDATA\npm\devecocli.cmd" check lint --format json --output-path "$env:TEMP\lintout\full.json"; exit $LASTEXITCODE'
  ```

   JSON 为嵌套数组，条目含 `file/line/severity/rule`；用 node 递归展开后按路径过滤。历史上有 17 个既有 error，2026-12-15 已清零；门禁仍以 `--incremental` 与 `check arkts`（414 files）为准。

## Git Bash heredoc 里写含中文/乱码注释的 Python 脚本

- 场景：用 `python - <<'PYEOF' ... PYEOF` 直接在 Bash 工具里跑多段替换脚本，脚本字符串里带有源码中的 `�?` 乱码注释。
- 错误写法：整段脚本塞进 heredoc（实测报 `unexpected EOF while looking for matching ''`，脚本根本没执行）。
- 正确写法：先用 Write 工具把脚本写到 `$TEMP/xxx/edit.py`，再 `python "$TEMP/xxx/edit.py" <目标文件>`；含乱码的注释行用正则 `/\*\*[^\n]*\*/` 匹配，不要逐字匹配。

## node -e 内联脚本里的反斜杠

- 错误写法：`node -e "...replace(/\\/g,'/')..."`（bash 双引号先吃掉一层反斜杠，node 报 SyntaxError）。
- 正确写法：把过滤脚本写成文件再 `node file.js args`；路径归一化用 `split('\').join('/')`。

## 管道后的退出码

- 错误写法：`node scripts/check-x.mjs | tail -3; echo $?`（拿到的是 tail 的退出码）。
- 正确写法：`node scripts/check-x.mjs >/dev/null 2>&1; echo $?`，或用 `${PIPESTATUS[0]}`。

## devecocli check lint --output-path 已存在

- 错误写法：重复使用同一个 `--output-path "$env:TEMP\lintout\full.json"`（第二次报 `Output file already exists`，退出码 1）。
- 正确写法：每次先删再写，或换新文件名：

  ```bash
  pwsh -NoProfile -Command '$o="$env:TEMP\lintout\x-full.json"; Remove-Item -Force -ErrorAction SilentlyContinue $o; & "$env:APPDATA\npm\devecocli.cmd" check lint --format json --output-path $o; exit $LASTEXITCODE'
  ```

## 过滤脚本里的反斜杠（更正上文）

- 错误写法：JS 里写 `split('\')`（这是未闭合字符串，node 报 SyntaxError）；用 sed 去改反斜杠转义也屡次失败。
- 正确写法：用 Write 工具直接写 .js 文件，路径归一化写 `split(String.fromCharCode(92)).join('/')`，彻底不出现反斜杠字面量。

## 工作区文件与 HEAD 比对（autocrlf）

- 场景：重构前备份工作区文件，再用 `git show HEAD:path | diff -q - backup` 确认备份即 HEAD。
- 错误写法：直接 `diff -q`（`core.autocrlf=true`，工作区是 CRLF、HEAD blob 是 LF，报 differ 误判为有未提交改动）。
- 正确写法：`diff --strip-trailing-cr -q <(git show HEAD:path) backup`；新建文件写 LF 即可，git 会按 autocrlf 处理。

## 公共成员自检要限定在类体内

- 场景：拆分时把文件顶部的 enum / host interface 挪到新文件并 `export { ... } from` 重新导出，再用 `grep '^  name('` 比对 HEAD 与新文件的公共成员。
- 错误写法：对整个文件 grep（enum 成员 `LIST = 0`、interface 成员 `getContext: () => ...` 也是两格缩进，会被误报为"公共成员减少"）。
- 正确写法：先截取类体再比对，例如 `awk '/^export class Foo/,0' file | grep ...`；HEAD 侧用 `sed -n '<类起始行>,$p'`。

## bash -c 里的 `$'\r$'`

- 场景：在 for 循环里用 `grep -c $'\r$' $f` 统计 CRLF 行。
- 错误写法：直接写在 Bash 工具命令里（一次报 `unexpected EOF while looking for matching ')'`；另一次计数等于总行数，结果是假的）。
- 正确写法：把统计逻辑写进 .sh 文件，用 `CR=$(printf '\r'); grep -c "${CR}\$" "$f"`，再 `bash file.sh <files>`。本仓库 .ets 工作区多为 LF，git 的 "LF will be replaced by CRLF" 警告是正常提示，不代表改坏了换行。

## 本地单测里的 util.generateRandomUUID

- 场景：给 `common/IdUtil.ets` 的 `generateUuid()` 写 hypium 断言（格式合法、两次不同）。
- 现象：本地单测运行时下 `util.generateRandomUUID()` 返回值不满足 UUID 格式且两次相同（被桩替换），两条用例失败；且 hvigorw test 退出码仍为 0。
- 正确做法：只对纯函数（如 `isUuidFormat`）写单测；随机/系统 API 包装不进本地单测。结果一律以 `test_result.txt` 的 `Failure` 计数为准，不能只看退出码。

## devecocli 有两个版本（PATH vs APPDATA npm）

- 场景：跑 `scripts/gate.ps1` 或需要 `check arkts`。
- 错误写法：在脚本里优先调用 `& "$env:APPDATA\npm\devecocli.cmd"`（1.3.0-stable，无 `check arkts`，报 `unknown command 'arkts'`）。
- 正确写法：直接调用 PATH 上的 `devecocli`（当前 1.3.4，支持 `check arkts` 414 files / `check lint`）；`scripts/gate.ps1` 已按此保留。

## 全量 lint 现状与判断方式（2026-12-15 更新）

- 现象：全量 `check lint --format json` 的 `Files checked` 只有 15~19（不是全仓 414），且即使有 error 退出码也可能为 0。
- 正确做法：判定以 JSON `issues` 里 `severity=Error` 计数为准。2026-12-15 已将 7 个既有 `@typescript-eslint/await-thenable` 清零（当前 0 error / 21 warning / 6 suggestion），warning/suggestion 保留为基线；全仓检查以 `check arkts`（414 files）+ `--incremental` lint 为主。

## 注释乱码门禁

- 场景：`.ets` 注释出现 `�?`（U+FFFD），多由错误编码读写导致。
- 修复：只改注释行并逐文件用 `git diff -U0` 校验改动行均为注释；按行号替换并保持原换行（LF）。
- 门禁：`node scripts/check-encoding.mjs` 扫描 `entry/src/main/ets` 与 `entry/src/test` 的 `.ets/.ts`，0 命中才通过；已纳入 `scripts/gate.ps1`。

## 增量 lint 会带出被编辑文件的既有错误（历史；2026-12-15 已清零）

- 场景：拆分 CloudSyncService 时顺手在 `service/cloud/CloudPlaylistDeleteQueue.ets` 里换成纯函数调用（一行改动）。
- 现象：当时 `check lint --incremental` 报该文件 2 个既有 `@typescript-eslint/await-thenable` Error（`await store.beginTransaction()/commit()`）。现已修复：`beginTransaction`/`commit` 是同步 API，去掉 `await`；`store.delete` 仍保留 `await`。
- 正确做法：编辑前先看目标文件是否在全量 lint 既有错误清单里；确认 API 同步/异步语义后再改，不要为消 lint 改掉异步时序；纯函数改放到新文件/其他调用点。

## 确认 build 的 ArkTS 告警是否涉及改动文件

- 场景：第二次 `devecocli build` 增量命中缓存，输出里看不到改动文件的 ArkTS WARN，无法判断是"无告警"还是"未重新编译"。
- 正确做法：先 `touch` 改动文件再 build，并确认输出含 `Finished :entry:default@CompileArkTS`；再用 `Select-String` 过滤文件名。

## 判断文件换行风格（CRLF/LF）

- 错误写法：`od -c file | head -2 | grep -c '\r'`（对 LF 文件也返回非 0，误判为 CRLF，随后把整个文件转成 CRLF）。
- 正确写法：`python -c "b=open(p,'rb').read(); print(b.count(b'\r\n'), b.count(b'\n'))"`；改写文件后按原风格写回。本仓库 `MusicFolderSyncController.ets`、`List.test.ets` 均为 LF。

## CodeLinter 对 await 字段 Promise 的 await-thenable 误报

- 场景：在 async 方法内 `await this.abortStopPromise`（字段显式为 `Promise<void> | undefined`，已在 `if` 中判空；局部变量也同样触发）。
- 现象：`devecocli check lint --incremental` 报 `Unexpected await of a non-Promise`，但 build 与 check arkts 均通过。
- 正确做法：抽成返回 `Promise<void>` 的私有方法（`const pending = this.x; if (pending !== undefined) return pending; return Promise.resolve();`），调用处 `await this.awaitPendingAbortStop()`，lint 即清零；`scripts/gate.ps1` 只看 lint 退出码，必须读输出确认 Errors 0。

## ArkTS 中 Error 子类传给回调类型报 structural typing

- 场景：定义 `class TimeoutError extends Error {}`，在 `reject(new TimeoutError(...))` 中传给形参类型为 `Error` 的回调。
- 现象：`devecocli check arkts` 报 `Structural typing is not supported (arkts-no-structural-typing)`。
- 正确做法：直接 `const timeoutError: Error = new Error(message); timeoutError.name = 'TimeoutError'; reject(timeoutError);`，用 `error.name === 'TimeoutError'` 判断。

## HarmonyOS 系统文件夹选择器（FOLDER 模式）确认方式

- 场景：模拟器上验证「导入音乐 → 同步文件夹 → 添加文件夹」。
- 错误写法：进入目标文件夹后点右上角 ✓/X 或直接点文件夹图标，结果取消/只进入目录，`picker` 返回 `errorcode -1`。
- 正确写法：选择器「浏览」→ 进入目标文件夹的父目录 → 点右上角菜单图标 → 「多选」→ 勾选目标文件夹（或底部「全选」）→ 点右上角 ✓ 确认；返回 URI 后应用才提示「音乐库已同步：新增 N 首」。系统保存面板同理需先导航到目标目录再点右上角 ✓。

## 模拟器底部行更多按钮被定位悬浮按钮遮挡

- 场景：Pura X 模拟器列表滚到底部，点击最后一行右侧「更多」无响应。
- 原因：悬浮定位按钮 `[1104,1640,1212,1748]` 叠在最后一行更多按钮所在区域。
- 正确写法：先用搜索过滤目标歌曲使其位于首行再操作，或避免点击被遮挡的底部行按钮；每个点击坐标必须来自当时 layout bounds。

## `devecocli ui click` 单次开销与快速连点

- 场景：需要 <350ms 间隔快速切标签，或复现「歌词加载中立即另存为」并发窗口。
- 做法：`devecocli ui click` 每条命令约 1s 开销；快速操作改用 `hdc -t <serial> shell "uitest uiInput click x y"`（仍用 layout bounds 坐标），并在打开底部菜单后留约 500ms 等待 Sheet 展开/动画完成，避免点到下层行。
- 文本清理/键盘：`hdc shell "uitest uiInput keyEvent Back"` 收键盘或取消选择器；`keyEvent 2082` 移到末尾、`keyEvent 2055` 退格；密码等输入在弹出键盘后表单会缩放，先收键盘再按当前 layout 定位。

## WebDAV 表单输入与凭据安全

- 场景：模拟器验证 WebDAV 连接；键盘弹出时 Sheet 收缩且内部 `Scroll` 仅露出部分字段。
- 错误写法：按全屏坐标连续输入用户名/密码，键盘导致滚动后内容追加进同一字段（如用户名变 `webdavtest` 触发 401）。
- 正确写法：每个字段重新取 layout 的 `TextInput` bounds 再输入；密码字段先点击聚焦再执行不带坐标的 `ui text <text>`；保存/测试前用 `layout` 只打印脱敏字段值确认；证据、提交和 state 不写密码，持久化布局 JSON 不得包含密码字段。

## await / as 计数自检会数到注释

- 现象：重构后 `grep -oE '\bawait\b'` 计数比 HEAD 多 1，原因是新写的文档注释里出现了 "await" 一词。
- 正确做法：注释里避免出现 `await`/`as` 关键字（改写为"异步等待点"等），或计数前先剔除注释行；不一致时先 `grep -n await | grep -v 'await [a-zA-Z(]'` 找出非代码命中。

## WebDAV 原始 PUT / MKCOL 与上传方式

- 场景：为 NAS 增加上传本地音频。
- 错误写法：使用 `@ohos.request.uploadFile` / `request.agent` 上传（默认 `multipart/form-data`，不符合 WebDAV 原始 PUT）；或 `http.request` 不设置 `extraData`。
- 正确写法：`http.createHttp()`，`method: RequestMethod.PUT`，`extraData: ArrayBuffer`（二进制原始 body），headers 带 `Authorization`/`Content-Type`；MKCOL 使用 `method: POST` + `customMethod: 'MKCOL'`，目录 URL 带尾斜杠；监听 `dataSendProgress` 更新进度，关闭/取消时 `destroy()` 中止并映射为 `WebDavErrorKind.CANCELLED`。`@ohos.net.http` 不支持流式原始 PUT 请求体，需整文件读入 `ArrayBuffer`（每次仅一首）。

## SheetSession 关闭后排队重开时的待处理数据

- 场景：从歌曲更多菜单（`SONG_ACTIONS`）关闭后立即打开「上传到 NAS」面板并携带 `uploadSongIds`。
- 错误写法：在 `SheetSession.clearAfterDismiss()` 里清空 `uploadSongIds`（`onSheetDisappear` 先 `clearAfterDismiss` 再执行排队的 reopen，会丢掉待上传歌曲）。
- 正确写法：待处理数据在关闭→重开期间保留，在 `IndexSheetRouter.onSheetDisappear` 按实际关闭面板类型清理（`closedKind === SheetKind.NAS_UPLOAD` 时清空 `uploadSongIds`）。

## LazyForEach 同 key + 普通对象原地修改 + @Builder 按值参数不刷新

- 场景：NAS 元数据异步回写直接修改普通类 `Song` 字段后，`dataSource.notifyRange(index,index)`（`onDataChange`）未让行内标题/歌手/封面更新，必须下拉刷新触发 `setItems`（`onDataReloaded`）才显示。
- 原因：LazyForEach key 与 `Song` 引用均未变；行由 `@Builder SongItem(song)` 按值传对象生成，`SongEntryView` 的 @Param 表达式未读取任何随数据变化的 @Trace 状态，参数更新闭包不会重新求值。
- 正确做法：在 `@ObservedV2` 视图状态增加 `@Trace` 版本号，数据回写成功后自增，并作为 `@Param` 传进行组件参数初始化表达式（`SongEntryView({ contentRevision: this.contentRevision, title: song.title, ... })`），使闭包重新求值并读取原地修改的 `Song` 字段；不改变 key/顺序/对象身份，避免整表 reload 或重建行。

## 合并上传按钮的 popup 菜单项刷新

- 场景：`ManageBar` 合并为单个「上传」按钮，弹出云端/NAS 两个菜单项。
- 正确做法：菜单项用无参 `@Builder` 直接读取 `this.cloudUploadAvailable`/`this.cloudUploadableCount` 等状态，避免 `@Builder` 按值参数在状态变化后不刷新；禁用态用 `opacity` + `onClick` 入口判断并补 `accessibilityStateDescription`，不要依赖 `.enabled(false)`（会叠加系统禁用样式）；`@Local uploadMenuVisible` 配合 `@Monitor` 在选中计数/可用性变化及 `aboutToDisappear` 时关闭，防止菜单悬空。

## 随机播放顺序缓存的失效时机

- 场景：队列模式随机播放切到列表再切回随机、或重新播放同一歌单时随机顺序不变。
- 原因：`PlaybackQueue` 随机缓存只按队列 id 签名（`ids.join('\u0001')`）与长度判断命中；`setIds`/`clear` 未清缓存，且 `setPlayMode(SHUFFLE)` 只重建了 `LibraryShuffle`，没有通知队列重新洗牌。
- 正确做法：随机缓存必须在「新队列开始」（`setIds`）、清空队列（`clear`/`clearByUser`）与「重新进入随机模式」（`setPlayMode(SHUFFLE)` 经独立宿主端口触发 `queue.invalidateShuffle()`）时失效；不要把队列随机失效塞进 `rebuildShuffleOrder`（曲库增删/排序也会调用它，会误打乱队列随机顺序）。

## 在线播放随机导航

- 场景：NAS 在线队列在 SHUFFLE 模式下预览与实际切歌不一致、上一首也是随机、可能连续重复。
- 正确做法：与本地随机一致使用预生成洗牌袋（`shuffleOrder` + `shuffleDirty`），按当前曲 id（含 detached 曲）无状态定位游标，`peek/next/previous` 共用同一 `shuffleTarget(step)` 计算；`setSongs`/`clear`/`remove` 时失效，`setIndex` 直接跳转无需失效（下一次按当前 id 重新定位）。

## 随机播放起始歌曲选择

- 规则：随机模式下“首次按播放/全部播放/NAS 目录全部播放”不固定第一首，应用统一导出的 `pickShuffleStartIndex(playable, roll)` 从随机位置循环取首个可播歌曲；显式点选单曲仍从用户所选歌曲开始，非随机模式保持原起点。
- 可播口径：曲库/在线导航统一跳过 blocked 与 cloudOnly（本地首次播放）；`playSongs` 的队列可含云端可下载歌曲，因此只过滤 blocked 以保留既有 `playIndex` 的 cloudOnly 下载播放语义；在线全部播放仅取 `onlineOnly` 歌曲。
- 单测用固定 `roll` 验证起点/回绕/全不可播，并通过“首曲不可播时结果不为 0”断言避免随机值导致的抖动。

## 局部单测环境拼音转换返回空串

- 场景：`detailSnapshot` 的字母索引测试在本地测试环境始终返回空字母（`PinyinHelper.initial` 得到 `#`）。
- 原因：单测环境 `Transliterator.transform` 可用但可能返回空串，`PinyinHelper.raw` 直接采用空结果，导致拉丁化文本为空。
- 正确做法：`raw` 仅在转换结果非空时覆盖原文小写结果；拉丁化与首字母仍按原规则过滤，中文转换失败时仍自然降级。

## V2 高频 morph 状态隔离

- 场景：播放页/歌词页跟手滑动时 `coverMorph/morphActive` 每帧变化，若留在 `Index` 的 `@Local` 并驱动 `RootOverlayView`，会带动整棵 `Index.build` 重算。
- 正确做法：将高频状态放入独立 `@ObservedV2 MorphState`，由 `CoverMorphOverlay` 在自身 build 中读取并计算几何；`PlayerDock` 直接接收 `MorphState` 读取 `coverMorph`；`Index` build 不读取这些字段，仅在回调里读写并做 epsilon/布尔变化判断。

## partial 云元数据写回 owned keys

- 场景：播放统计只推送单曲 songmeta 增量时，若直接以本次 desired keys 覆盖 owned keys，会丢失其它歌曲归属记录，导致后续增量删除语义错误。
- 正确做法：`CloudSongMetaStore.applySongMeta(..., partial=true)` 保存 owned keys 时使用 `mergeOwnedSongKeys(loadOwnedKeys(), desiredKeys)`；`CloudUploadQueue` 按 songKey 合并 pending，partial 合并并保留标记，`fullUpload && !partial` 才整体替换并清空 partial 标记。

## LazyForEach 稳定 key 与封面版本

- 二次页/歌词 Apply/GroupSongs 列表 key 不再包含 index/coverVersion，行被回收复用更稳定；封面版本变化改由 `@Monitor('coverVersion')` 调用数据源 `reload()` 刷新行参数，避免 key 变化导致整列表重建抖动。

## 文件戳缓存与写入同步

- `FormCardService` 对快照/卡片 id/类型文件使用 `statSync` 的 `size_mtime` 戳缓存解析结果；写入成功后必须同时刷新对应缓存与戳，读缓存返回的对象在可变写路径先拷贝，避免写失败时内存缓存与磁盘不一致。

## ArkTS 对象字面量赋值给 class 参数会报类型不匹配

- 现象：`showConfirmDialog(ui, { title, message, ... })` 报 `not assignable to parameter of type 'ConfirmDialogOptions'`。
- 原因：ArkTS 严格模式下对象字面量不能直接实例化为 class；即使参数/变量已有类类型上下文也会报错。
- 正确做法：把纯参数容器定义为 `interface`（可选字段配默认值在函数内部兜底），或显式 `new Class()` 后逐字段赋值；回调入参同样优先用 interface 承载对象字面量。

## gate / hvigorw 输出重定向导致命令挂起

- 场景：`powershell -File scripts/gate.ps1 *> log` 或 `hvigorw ... test *> log` 在新建 hvigor daemon 后命令不返回；日志实际已完成，但 daemon（node/java）继承 PowerShell 管道写端，PowerShell 一直等待 EOF。
- 错误写法：`powershell ... *> .ai\evidence\gate.log; $LASTEXITCODE`（PowerShell 管道捕获子进程输出）。
- 正确写法：`cmd /c "powershell -NoProfile -ExecutionPolicy Bypass -File scripts\gate.ps1 > .ai\evidence\gate.log 2>&1"`，或 `cmd /c '"...\hvigorw.bat" ... test > log 2>&1'`；用 cmd 的 OS 文件重定向，不创建 PowerShell 输出管道，命令立即返回且 `$LASTEXITCODE` 有效。

## cmd 重定向日志被 hvigor daemon 占用（同上场景的副作用）

- 场景：用 `cmd /c "... gate.ps1 > .ai\evidence\gate.log 2>&1"` 跑完首次 gate 后，立即重跑并覆盖同一日志文件。
- 错误写法：直接重跑，cmd 报 `The process cannot access the file because it is being used by another process`，退出码 1（首次启动的 hvigor daemon 继承了日志文件写句柄，日志未被覆盖）。
- 正确写法：先查 `Win32_Process` 中 `CreationDate` 对应本次运行的新 hvigor daemon（node/java）并 `Stop-Process` 停掉，释放句柄后重跑；或本次改用新日志文件名。判定 build 是否真正重编译仍以日志含 `Finished :entry:default@CompileArkTS` 为准（先 touch 改动文件）。
- 已内置修复：`scripts/gate.ps1` 现在每个外部命令（devecocli/node）都经 `cmd /c "... > 临时日志 2>&1"` 执行并回显输出，常驻 daemon 只继承临时日志句柄，不再持有 gate 管道；因此 `powershell -File scripts/gate.ps1 *> log` 可直接使用且结束后立即返回，无需再手动停 daemon。

## devecocli check arkts 调用路径

- 场景：在 NightSea 项目根目录运行 `devecocli check arkts`。
- 错误写法：`& "$env:APPDATA\npm\devecocli.cmd" check arkts <files...>` → `error: unknown command 'arkts'`（该路径是旧版 1.3.0，不含 arkts 子命令）。
- 正确写法：直接用 PATH 中的 `devecocli check arkts <files...>`（1.3.4，位于 `C:\Users\ywt-y\.cache\deveco\bin\devecocli.cmd`）。

## pwsh 7 下 gate.ps1 用 `*>` 重定向仍会挂住（2026-12-21 复现）

- 场景：`pwsh -NoProfile -ExecutionPolicy Bypass -File scripts/gate.ps1 *> .ai\evidence\gate-loudness-native.log; $LASTEXITCODE`。门禁实际已全部跑完（日志末尾 `Static gates passed.`，且 HAP / `libnightsea_loudness.so` 时间戳已更新），但命令一直不返回，被误判为编译卡死并中止。
- 原因：即使 `scripts/gate.ps1` 内部已用临时日志文件隔离 daemon，`pwsh 7` 外层的 `*>` 仍可能让 hvigor/devecocli 常驻进程继承该输出句柄，PowerShell 一直等待 EOF；不是编译/代码卡死。
- 错误写法：对 `scripts/gate.ps1` 使用 `*>`、`>` 或 `| Tee-Object` 等 PowerShell 重定向/管道；遇到长时间无输出时直接中止，不看已写入的日志和产物时间戳。
- 正确写法：直接运行 `pwsh -NoProfile -ExecutionPolicy Bypass -File scripts/gate.ps1`（不重定向、不接管道），以输出末尾 `Static gates passed.` 和 `$LASTEXITCODE -eq 0` 判定；确需落盘日志时改用前述 `cmd /c "... gate.ps1 > 新日志 2>&1"` 并避免复用被 daemon 占用的旧日志。若已发生挂起：先看 `.ai/evidence/*.log` 末尾是否已 `Static gates passed.`、检查新生成 HAP/`.so` 时间戳，确认完成即可，不要重复跑长编译或误杀其他进程。

## 构建策略：默认增量 / Hot Reload，避免反复 clean

- 用户要求（2026-12-22）：日常改动优先快速验证，默认流程：
  - 改完 ArkTS 先 `devecocli check arkts <改动文件>`。
  - 需要设备/模拟器查看改动时优先增量部署：
    - Hot Reload：后台 `devecocli run --module entry --device <设备> --hotreload`，改动列表写入 `.hvigor/changes.txt`，再执行 `devecocli run --module entry --device <设备> --hotreload-apply changes.txt`；结束后停止后台进程并执行 `devecocli run --hotreload stop`。
    - 重启式增量部署：`devecocli run --module entry --device <设备> --apply changes.txt`（首次需完整 `devecocli run` 一次生成 `buildConfig.json`）。
  - 非热重载改动（资源、原生 C++、状态装饰器结构、manifest、签名等）才用完整 `devecocli run` / `devecocli build`。
- **需要 build 时默认直接 `devecocli build` 增量构建，不要每次都 `devecocli build clean`**；只有出现异常情况（如 `.tsbuildinfo` ENOENT 等缓存/构建产物错误、资源/manifest/native 改动未生效、怀疑旧产物混装）才 clean 后重建。
- Gate 分两档（V1/V2 gate 保留）：
  - 默认 `scripts/gate.ps1` 为轻量 gate：`check lint --incremental` + `check arkts` + encoding/invalidation/schema/silent catch/V1-V2，**不执行 build**，适合日常/改完代码快速校验。
  - `scripts/gate.ps1 -Full` 为完整 gate：`check lint --incremental` + 增量 `devecocli build` + 上述轻量门禁（跳过重复 `check arkts`），适合提交前/里程碑；仍默认不 clean。
- 全量单测仍在里程碑、提交前或需要完整回归时运行；纯 UI/文案/布局/动画改动可跳过，不要每次小改动都 clean + 全量验证。
- Hot Reload 限制：单模块；仅 ArkTS 非状态代码（UI 属性值、文案、方法体、表达式）可热重载；`@State`/状态结构、资源、native、`feature`/`hsp` 依赖改动不可热重载。
- 场景（2026-12-26）：按门禁说明执行 ArkTS 静态检查时 `devecocli check arkts` 报 `unknown command 'arkts'`。
  - 错误写法：`devecocli check arkts <files>`（当前 devecocli 版本仅支持 `check compat` 与 `check lint`）。
  - 正确写法：单独检查用 `devecocli check lint <file>`；完整类型/编译校验用 `devecocli build` 或 `scripts/gate.ps1 -Full`。
