# Changelog

## 1.6.369-hm7 — 2026-12-18

**后端渲染保留 + 仓库隐私清理**（此前一次「去掉后端」的误改已全部回滚；后端功能没有被删）。

### 后端（保持 hm3–hm6 的全部能力）
- 设置 → 渲染方式：`本地渲染 / Local`、`后端渲染 / Backend` 两卡片；`后端连接`（地址 / 端口 / API Token）、
  `测试连接`、`从后端载入画布`、`后端接入说明 / Backend Guide`、`清空` 全部保留。
- 节点库保留 `AI 提示词 / Prompt`、`文本编码 / Text Encode`、`扩散采样 / Sampler`、`超分 / Upscale`、`图像描述 / Describe`；
  后端运行、混合画布警告、启动自动探测、状态徽标（本地模式 / 后端未配置 / 后端在线 / 后端未连接）均保留。
- [docs/后端接入指南.md](docs/后端接入指南.md)、[tools/mock_backend.py](tools/mock_backend.py)、[docs/api-contract.md](docs/api-contract.md) 保留；
  hm7 没有改动后端协议或 mock。
- 回滚说明：期间做过一版 local-only（纯本地）试验并构建过一次试验包（未提交、未推送），已整体 `git restore` 回滚；
  现在仓库与平板上的构建都是带后端的版本。

### 隐私清理（工作树 + 全部 git 历史）
- 设备序列号不再出现在 `run.ps1` / README / 移植报告；UDID 片段从文档移除；测试机局域网 IP 改为示例地址。
- `run.ps1`：`$env:NM_HDC_TARGET` → 否则取 `hdc list targets` 第一台；启动时打印 `[device] …`，不再写死序列号。
- **签名 HAP 不再入库**：debug profile 会内嵌签名设备的 UDID，且 profile 绑定签名机；`release/` 只留说明
  （[release/README.md](release/README.md)），产物只在本机 `out/entry-default-signed.hap`（已 gitignore）。
- 用 `git filter-branch` 重写全部提交并 **force-push** `main`；清理 `refs/original`、reflog 并 `gc --prune=now`。
  校验：所有提交里设备序列号 0 处、UDID 0 处、`*.hap` 对象 0 个。
- 版本号 `1.6.369-hm7`。

### 验证（恢复构建后，真机）
- 顶栏 `本地模式 / Local`；设置页 `渲染方式 / 后端连接 / 后端接入说明` 全部在；节点库含 `AI 提示词` 与模型节点。
- 本地 4 节点画布（输入图片→缩放→调色→输出）运行成功：1 张 512×512 结果（`docs/screenshots/00-final.jpeg`）。

## 1.6.369-hm6 — 2026-12-18

澄清「AI 提示词 / Prompt」节点（回应「提示词是什么玩意？正向提示词框为什么是一串英文？」）：

### 原因
`core.prompt` 节点沿用了上游示例的默认值 `a lovely cat holding a sign that says Nightmare`（一只猫举着写有 Nightmare 的牌子），
在本地模式下它只是一个不参与计算的输入框，却预填了一句英文；字段还叫"正向/负向提示词"，对不熟悉 AI 出图的用户不友好。

### 改动
- **默认值清空 + 旧数据迁移**：`core.prompt` 的 `prompt` 默认改为空；加载旧画布/flow 时若值等于那句英文示例则自动清空
  （保留用户自己写的内容）。
- **输入框占位符改成中文示例 + 英文对照**：`例如：一只橘猫举着写有 Nightmare 的牌子 (e.g. a ginger cat holding a sign that says Nightmare)`；
  负向框占位 `不想出现的内容，可留空 / What to avoid (optional)`；TextArea/TextInput 加边框、占位字号 12、TextArea 高度 96。
- **节点改名与文案**：`AI 提示词 / Prompt`；描述「写你想让 AI 画什么；只有后端模型节点会读它。 / What the AI should draw; backend nodes only.」；
  调色板描述同步。
- **字段改名**：`描述文字 / Prompt`、`不想要的内容 / Negative`（不再用"正向/负向提示词"术语）。
- **本地模式提示**：选中该节点时，检查器顶部显示「这是给 AI 的文字描述（提示词），本地渲染用不到 / Not used in Local mode」
  + 中文说明（"你想让 AI 画什么，用一句话写下来，中英文都行；本地图像节点不需要它；切到后端渲染、画布里有扩散采样等模型节点时才会读取"）
  + 英文说明。
- 帮助面板第 ④ 步的"提示词取自…"改为「AI 提示词 / Prompt」；文档（README §2.3、指南、NOTICE、移植报告）同步。
- 版本号 `1.6.369-hm6`；截图 `25-prompt-explained.jpeg`。

### 真机验证（hm6）
- 旧画布（含预填英文示例的 `core.prompt`）启动后该字段自动清空，显示中文示例占位
- 选中后检查器显示说明框与双语字段，文本输入框可正常输入、自动保存；本地 5 节点画布运行正常

## 1.6.369-hm5 — 2026-12-18

界面中英双语（中文 / English），把原来"孤零零的英文参数名"都配上中文、中文标签配上英文：

### 双语覆盖
- **节点库**：分类 `输入 / Input`、`图像 / Image`、`模型 / Model`、`工具 / Tools`、`输出 / Output`；
  18 个节点标题双语（`缩放 / Resize`、`扩散采样 / Sampler`、`输出 / Output` …），描述各加一行英文。
- **节点卡**：标题双语；端口 `图像 / Image`、`文本 / Text`、`潜变量 / Latent`、`信息 / Info`、`图像 A / Image A`、`图像 B / Image B`；
  摘要用中文短名（`宽:512 高:512`、`亮度:0.5 对比度:0`、`步数:20 CFG:7`）。
- **参数面板**：`亮度 / Brightness`、`对比度 / Contrast`、`饱和度 / Saturation`、`步数 / Steps`、`引导系数 / CFG`、
  `种子 / Seed`、`调度器 / Scheduler`、`重绘幅度 / Denoise`、`缩放倍率 / Scale`、`模型 / Model`、`提示词 / Prompt`…
  选项：`拉伸 / Stretch`、`等比 / Cover`、`水平 / Horizontal`、`垂直 / Vertical`、`双向 / Both`、
  `欧拉 / Euler`、`DPM++`、`DDIM`、`LCM`、`中文 / Chinese`、`英文 / English`、`90°` 等；提示行也双语。
- **顶栏 / 按钮**：`本地模式 / Local`、`后端未配置 / Not set`、`后端在线 / Online · … · 空闲 / Idle`、
  `▶ 运行 / Run`、`▶ 后端运行 / Run`、`适应 / Fit`、`保存 / Save`、`收起 / Hide`、`节点库 / Nodes`、`设置 / Settings`。
- **画布提示 / 结果栏 / 检查器**：平移/缩放/连线提示双语；`结果 / Results`、`节点 / Node n3`、`删除 / Delete`、
  `✓ 上次运行成功 / OK`、`这个节点没有可调参数 / No parameters`；模型节点的「需要后端 / Needs backend」提示中英各一段。
- **设置 / 帮助 / 关于**：`渲染方式 / Render Mode`、`本地渲染 / Local`、`后端渲染 / Backend`、`测试连接 / Test`、
  `从后端载入画布 / Load flow`、`清空 / Clear`、`主题色 / Accent`、`画布 / Canvas`、`关于 / 许可 · About / License`；
  帮助面板标题/步骤标题双语 + 英文摘要；「关于」增加英文许可与非官方声明段。
- **状态与日志**：`Backend.info` 的 busy 文案双语；关键状态加英文（`已恢复 / Restored…`、`完成 / Done…`、`已连接 / Linked…`）。

### 实现与兼容
- 新增 `model/Layout.ets` 的 `widgetLabel / widgetShort / optionLabel / portLabel`；`Catalog.ets` 的标题/分类/描述/提示双语。
- **flow 存储格式不变**：节点 `type`、端口 `name`、widget `name`、option 存储值仍是原版词汇（`image.resize`、`image`、`brightness`、`拉伸`…），
  只改显示层，因此与原版互通的 `format 2` JSON 和本地/后端执行逻辑不受影响。
- 版本号 `1.6.369-hm5`；截图 21–24（双语检查器/设置/帮助/节点库）+ 00/01/06/14/17/18 更新。

### 真机验证（hm5）
- 主界面：顶栏 `本地模式 / Local`、按钮双语、节点卡标题/端口/摘要双语、提示栏与结果栏双语（`00-final.jpeg`）。
- 选中 `调色 / Adjust`：`亮度 / Brightness`、`对比度 / Contrast`、`饱和度 / Saturation`（`21-bilingual-inspector.jpeg`）。
- 加 `扩散采样 / Sampler`：检查器「需要后端 / Needs backend」+ 中英说明；`步数 / Steps`、`引导系数 / CFG`、`种子 / Seed`、
  `调度器 / Scheduler`、`欧拉 / Euler`、`DPM++`、`DDIM` 双语；检查后删除该节点（`18`、`21`、`24`）。
- 设置/帮助/关于面板双语（`22`、`23`）；7 节点画布与本地模式状态保留。

## 1.6.369-hm4 — 2026-12-18

统一「渲染模式」口径，消除「后端必需 / 设置写可选 / 顶栏一直显示后端未连接」的自相矛盾：

### 界面语义
- 顶栏状态徽标改为**如实反映当前模式**：`本地模式`（灰，默认）/ `后端未配置` / `后端检测中…` /
  `后端在线 · nightmare 1.6.369 · 空闲`（绿）/ `后端未连接`（橙）。本地模式下不再显示"后端未连接"。
- 顶栏徽标点击改为打开设置（原来点了会去探测后端，本地模式下会莫名报连接失败）。
- 设置里「Nightmare 后端（可选）+ 开关」→ **「渲染方式」两张卡片：本地渲染 / 后端渲染**，各自写明能做什么；
  状态行说明当前模式；后端连接区域标注「只有『后端渲染』需要填；本地渲染不用管」。
- 本地模式下选中模型节点（文本编码/扩散采样/超分/图像描述）：检查器顶部显示
  「◆ 这个节点需要 Nightmare 后端，当前是『本地渲染』」+ 原因 + 「去设置切到后端渲染」按钮；
  运行到这类节点的报错也改为同一口径（指明去 设置 → 渲染方式）。
- 启动时若处于后端渲染且已填地址，会自动 `GET /info` 检测并在顶栏显示在线/未连接（不再一直"未检测"）。
- 调色板底部说明、帮助面板、运行按钮、错误信息等文案统一为「本地渲染 / 后端渲染」。

### 文档
- README 新增 §2.1「两种渲染模式（hm4 起统一口径）」状态表；§3.1 hm3/hm4 摘要；验证记录补 17–20。
- `docs/后端接入指南.md` 开头说明「对 App 可选、对模型节点必需」，填写步骤改为「渲染方式」卡片。

### 真机验证（hm4 + 本机 mock）
- 默认：顶栏「本地模式」；设置显示「当前：本地渲染 · 离线可用（扩散/超分/图像描述等模型节点需要『后端渲染』）」（`17-render-modes.jpeg`）。
- 加「扩散采样」节点：检查器出现需要后端提示与「去设置」按钮（`18-tier1-local-mode.jpeg`）。
- 切「后端渲染」未填地址：顶栏「后端未配置」（`20-backend-unconfigured.jpeg`）。
- 填 `192.168.3.162:33018` + token → 测试连接：顶栏绿色「后端在线 · nightmare 1.6.369-mock · 空闲」（`19-backend-online.jpeg`）。
- 清空 → 回「本地模式」，删除测试节点，7 节点画布保留。

## 1.6.369-hm3 — 2026-12-18

后端 API 接入说明 + 配置健壮性（回应「加一点介绍，写出如何获取后端 API」）：

### 文档
- 新增 **[docs/后端接入指南.md](docs/后端接入指南.md)**：后端是什么、在原版 App 的「设置 → API」拿 Token 与端口（以及为什么不是 8189）、
  查局域网 IP、PowerShell/curl 连通性验证、鸿蒙版填写步骤、实际发出的请求、原版节点类型限制、mock 后端用法、
  安全提示、未验证点清单。
- README §6 改为「快速步骤 + 指南链接」；工程结构/参考/验证记录同步更新。

### 应用
- 设置页新增 **「后端接入说明」** 图文步骤面板（① 拿 Token/端口 ② 查 IP ③ 填写测试 ④ 运行 ⑤ 排错 ⑥ 无骁龙设备用 mock）。
- 设置页地址框容忍粘贴 `http://ip:port/`：自动拆成 地址 + 端口；Token 自动去掉 `Bearer ` 前缀。
- 测试连接失败给出中文定位：401→Token/API 开关；404→端口不是 API 端口；超时/拒绝→同 Wi-Fi、IP/端口、原版被后台杀。
- 后端模式运行前检查画布：含本地节点（缩放/裁剪/调色…）或自定义类型（sd.sample / vl.describe）时在日志/toast 提示
  「原版可能不识别，建议从后端载入画布」。
- 设置页新增 **「清空」** 按钮：一键清空后端地址/Token 并关掉后端模式，恢复本地渲染。
- 版本号 `1.6.369-hm3`。

### 工具
- 新增 **`tools/mock_backend.py`**（纯标准库，无 Pillow）：按契约实现 `/info`、`/models`、`/flows`、`/flows/<id>`、
  `/run`（SSE）、`/results/...`，生成占位 PNG；用于无骁龙设备时验证客户端链路。
- 真机端到端（hm3 + mock）：设置里粘贴 `192.168.3.162:33018` 自动拆分 → 测试连接显示 `nightmare 1.6.369-mock · 空闲`
  → 后端渲染模式 → 运行 → 下载 2 张 640×640；证据：`docs/screenshots/15-backend-help.jpeg`、`16-backend-connect.jpeg`、`05-backend-run.jpeg`。

## 1.6.369-hm2 — 2026-12-18

交互与性能重构（回应「很卡、不好用、操作很难用」）：

### 修复
- **节点拖拽** 真正生效：`GraphNode` 改为 `@Observed` + `NodeCard`（`@ObjectLink`），拖拽只重绘被拖的卡；连线实时重画。
- **平移/缩放时连线跟随**：手势回调直接重绘画布；缩放以视口中心为锚点。
- **端口连线** 重做：端口整行可点/可拖（半卡宽 × 28vp）；支持「点输出→点输入」和「从输出拖到输入」；拖线有虚线预览与高亮；点空白/提示条取消；点已连接输入断开。
- **加/删/连线/参数修改后立即刷新**：节点/连线用 `@State` 数组替换；节点摘要随参数实时更新。
- **示例图/输入图丢失** 不再崩：图片输入改存 `files/inputs/`（跨更新保留）；启动自动从 rawfile 补回丢失的示例图；解码失败报明确错误；`ImageSource.release` 加保护。
- 结果落盘改到 `files/nightmare-results/`（不再随 cache 清理而失效）。

### 体验
- 字号/触控区整体放大：顶栏 62vp、按钮 40vp、节点卡 236vp、正文 11–14vp。
- 画布右下 `＋ / － / ⤢` 缩放控件；顶栏「适应」「收起节点」；新节点自动避开重叠；「适应」按包围盒适配。
- 检查器：选中节点才出现、点空白收起；滑杆/选项/输入框加大；节点卡自带 `✕` 删除；底部显示运行态。
- 运行反馈：节点边框按状态变色（黄运行中 / 绿成功 / 红失败）；失败/完成 toast；日志栏 + 状态栏。
- 节点/画布改动 700ms 防抖自动保存 `last-flow.json`；「保存」用于另存命名画布。
- 设置面板可滚动，新增「本移植仓库」按钮与两个仓库地址。

### 其它
- 版本号 `1.6.369-hm2`；新增 `CHANGELOG.md`、`signing/README.md`；`LICENSE` 重命名为 `LICENSE.md`。
- `.gitignore` 排除 `out/`、`signing/*`（保留 README）、构建日志；`release/` 存放已签名 HAP。
- 修复环境问题：本机 `hdc` 默认端口 8710 在 Windows 保留端口段（8692–8791）内，`run.ps1` 改用 `OHOS_HDC_SERVER_PORT=33017` 并自动拉起 server。

## 1.6.369-hm1 — 2026-12-18
- 按上游作者答复补齐许可与署名：`LICENSE.md`（CC BY-NC 4.0 全文）、`NOTICE.md`、README/移植报告声明。
- 应用内：设置 → 关于/许可（署名、许可、非官方声明、反馈去向、两个仓库按钮）；启动器改名「Nightmare 鸿蒙版」；标题栏「非官方鸿蒙移植」。
- 版本号 `1.6.369-hm1`。

## 1.6.369 — 2026-12-13（首个可运行移植）
- 原生 ArkTS 节点画布（18 节点）、纯 ArkTS 像素管线（10 种图像操作）、原版 HTTP/SSE 后端桥、flow 导入导出、本地持久化、结果查看/存相册、离线 TTS。
- 解决签名：DevEco 自动签名证书过期 → 用华为 AGC API 重新签发 debug profile（`tools/renew_profile.py`），两步构建（`build.ps1`）。
- 真机验证：本地管线、结果查看器、相册保存、后端模式（mock）。
