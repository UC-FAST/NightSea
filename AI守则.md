# 给 AI Agent 的话（HarmonyOS / ArkTS · 无人值守）

## 工作模式
默认自己闭环：能自己验证的，不要问我。


## 环境
- Shell 一律 `pwsh`。用 `$env:`、管道、`Select-String` 等 PS 写法。
- 执行策略禁 .ps1：`npm`/`ohpm`/`hvigorw`/`devecocli` 一律走 `.cmd`/`.bat`。
- `devecocli` 不在 PATH，写全：`& "$env:APPDATA\npm\devecocli.cmd" <子命令>`。
- `hdc` 已在 PATH；`ohpm` 在 `C:\Program Files\Huawei\DevEco Studio\tools\ohpm\bin\ohpm.bat`。
- **一切以退出码为准**（`$LASTEXITCODE -eq 0`）。不是 0 就是失败，别猜。
- 长命令（首次编译、模拟器启动、镜像下载）放后台任务 + 超时；超时按失败处理并记录。
- 出现 `EPERM` / `spawn` / 权限类错误：立刻按第 7 节停下上报，不要换姿势硬试。
- 命令参数不确定先 `<cmd> --help`，不要凭记忆构造。



## 验证手段（从省到贵，优先用上面的）
1. 涉及到UI的验证，先询问用户是否使用自动化测试，得到许可后才进行自动测试
2. `build` / `check lint` / `check compat` —— 零 UI
3. `devecocli ui layout --depth 3 --format json` → `ConvertFrom-Json` 取文本做断言，只打印命中结果，不要整棵树贴出来
4. `devecocli log --level E --tail 100 --bundle-name <bundle>` —— 抓异常
5. `devecocli ui screenshot --path .ai/evidence/<步骤>.png` —— **只存盘不读**，layout 判断不了时才读 1 张
6. 必须点击时：先从 layout 取目标节点的 bounds 算中心 → `ui click x y` → 重新 layout 确认状态变化。禁止盲点坐标。


## 测试设备
- 先 `hdc list targets` 确认；不在就 `devecocli emulator start <name>`，最多等 120s，仍不在就停。
- 所有命令显式带 `--device`。
- 不 `--uninstall`、不清数据、不改系统设置、不改签名配置。
- 收尾时模拟器留在可用状态，方便我早上直接看。

## 工程规矩
- ArkTS：不用 `any`/`unknown`、不用对象字面量当类型、不用 `obj["k"]`、不用 `var`。
- 导入用 Kit（`@kit.ArkUI` 等）；状态管理不混用 V1/V2，跟模块现有写法一致。
- **业务逻辑抽成纯函数 + hypium 单测**（任务名用 `hvigorw tasks` 查），逻辑正确性靠单测兜，UI 只做冒烟。
- 文案全部 `$r('app.string.xxx')`，中英双份；新增页面注册 `main_pages.json` 或 route_map；新增权限改 `module.json5`。
- 不碰 `build/`、`.hvigor/`、`oh_modules/`、`local.properties`、签名材料、SDK 版本。
- 不 `reset --hard`、不顺手重构无关文件。
- API 拿不准先 `devecocli docs search <关键词> --limit 5` → `docs read <id>`。



## 总结（每次结束必给）
1. 结论：done / partial / blocked
2. 改动清单：`路径:行` + 每个文件一句话
3. 自动验证逐条结果：build / lint / 每条 spec ✅❌。"完成" = 所有自动验证项 ✅，不是"我觉得改完了"。
4. 证据：`.ai/evidence/` 里的截图文件名
5. 待我验收的视觉项，最多 5 条，每条写"看哪里 + 期望什么"
6. 如果没做完：我下一步该做什么

## 连续性
- 状态写 `.ai/state.md`（做到哪、下一步、已知坑）。新会话先读它，不要重新摸整个工程。
- 中间过程别长篇输出，每个阶段一行进度即可。

## 错题本
- 把执行命令但因为语法原因失败的案例总结并归纳到一个文件中，以在后续session中避开这些错误
- 把不清楚命令执行方式，如使用-h查看用法的，总结并归纳到一个文件中，以在后续session中避开这些错误

## 其他
1. 始终使用Powershell 7，命令是pwsh
2. 仅涉及到UI的改动，不要进行测试，我会代劳手动测试，只需告诉我测试步骤就行
3. 涉及到可能消耗大量Token的测试动作，如点击按钮、访问页面、切换语言等，可以由我代劳。
4. 查找可用的模拟器或实体机的命令是 devecocli device list

