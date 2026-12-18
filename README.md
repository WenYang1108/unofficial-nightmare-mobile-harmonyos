# Nightmare for HarmonyOS（Nightmare 鸿蒙版）

把 `H:\nightmare-1.6.369.apk`（Android · `com.abrah.nightmare` · Kotlin/Compose + 骁龙 NPU 本地出图）
搬成**原生鸿蒙 HAP**：一版能装、能跑、能在 MatePad Pro（HarmonyOS 26 / API 26）上真正处理图片的
节点画布应用，并且可以反过来驱动原版 Nightmare 的 NPU 引擎。

- **本移植仓库**：<https://github.com/WenYang1108/unofficial-nightmare-mobile-harmonyos>
- **可安装产物**：本地构建 `out/entry-default-signed.hap`（≈ 855 KB，debug 签名，`hdc install` 即可）。
  **签名 HAP 不入库**：debug profile 会内嵌签名设备的 UDID，见 [release/README.md](release/README.md)
- **当前版本**：**1.6.369-hm7**（2026-12-18）—— **后端渲染保留** + 交互/性能重构 + 渲染模式口径统一 + 中英双语 +
  提示词说明 + **仓库隐私清理**（序列号 / UDID / 签名 HAP 全部移出仓库与历史）
- **已装设备**：HUAWEI MatePad Pro `MRDI-W10`（本机 USB 设备，入口 `com.abrah.nightmare`）；设备序列号**不写进仓库**——
  `run.ps1` 默认取 `hdc list targets` 的第一台，也可用 `$env:NM_HDC_TARGET='<serial>'` 指定
- **工程**：本目录（hvigor 6.26.8 / DevEco Studio 26.0 / SDK API 26）

> **非官方移植 · 非商业 · CC BY-NC 4.0**
> 本工程是 [Nightmare Mobile](https://github.com/AbrahamPaulJ/nightmare-mobile)（作者 **Abraham Paul Jaison**）的
> **非官方、修改过的鸿蒙移植版（unofficial modified port）**，与上游作者无关、未经其审核或背书。
> 移植代码沿用上游的 **CC BY-NC 4.0** 许可（全文见 [LICENSE.md](LICENSE.md)）：可自由使用/修改/再分发，**不得商用**，
> 再分发须保留署名与相同许可。本移植**不包含**原版 APK、原生库、模型、字体或美术资源；通过后端使用的模型与
> 第三方组件遵循各自许可（见 [NOTICE.md](NOTICE.md)）。
> **问题反馈请找本移植仓库，不要报给上游作者。** 感谢 Abraham Paul J 允许并支持这次移植。

> **隐私 / 仓库约定（hm7）**：本仓库**不含**任何设备序列号、UDID、测试机局域网 IP 或签名 HAP。
> debug 签名 profile 会内嵌设备 UDID，因此签名 HAP 只在本机构建（`out/`，已 gitignore）；
> 设备标识曾出现在早期提交里，现已从**全部 git 历史**清除并强制推送（详见 [docs/移植报告.md](docs/移植报告.md) §13）。
> `run.ps1` 不写死设备：默认取 `hdc list targets` 的第一台，或 `$env:NM_HDC_TARGET='<serial>'` 指定。

![画布 + 本地渲染 + 检查器](docs/screenshots/00-final.jpeg)

---

## 1. 先说结论：为什么不是「把 APK 换个皮」

原版不是 Unity/React Native 那类「一个引擎 + 资源包」的壳，而是：

| 层 | 原版实现 | 能直接搬到鸿蒙吗 |
|---|---|---|
| UI | Jetpack Compose（Kotlin，~5.1 万类） | ❌ ArkTS 没有 Compose，UI 必须重写 |
| 业务逻辑 | Kotlin（节点图、flow JSON、HTTP 服务、插件宿主） | ❌ JVM 字节码，鸿蒙上没有 ART 兼容层 |
| 出图/模型 | `libstable_diffusion_core.so`、`libonnxruntime.so`、`libggml-htp-*.so`、`libnmqnn.so` … 全部 **bionic + Qualcomm QNN/Hexagon** | ❌ 绑死骁龙 NPU；MatePad 是麒麟，指令集/驱动/加速器完全不同 |
| 语音合成 | ACE / YuE 的 ggml HTP 库 | ❌ 同上 |
| 翻译 | `libfoxlet.so`（Firefox Translations + ONNX） | ❌ bionic 原生库 |
| JS 插件 | `libnmjs.so`（QuickJS 级 JS 运行时）+ `assets/plugins/*/node.json` | ❌ 原生；且鸿蒙不能用 Android 的 .so |
| 模型文件 | HuggingFace / Civitai 上几十个 QNN、GGUF、safetensors 模型 | ⚠️ 大多只能在骁龙 HTP 上跑 |

所以「重新编译成 HAP」这条路不存在；自己写一个 bionic→musl 兼容层也救不了 Kotlin/Compose
UI（那是 JVM，不是 ELF 游戏引擎——和同机 ig5/Phigros 的 Unity 移植是两码事）。
**完整功能移植 = 重写 UI + 用鸿蒙 NDK 重编 onnxruntime/扩散引擎 + 为麒麟 NPU 重训/重编模型**，
不是一次会话能交付的东西。

## 2. 那这个「鸿蒙版」到底做了什么

选了**客户端 + 后端桥**的路线，把原版拆成两半：

1. **画布/工作流（原版的核心交互）在鸿蒙上原生重写** —— 节点图、连线、参数、运行、结果、
   保存/载入、flow 文件格式，全部 ArkTS 原生实现，`format 2` 的 flow JSON 和原版互通；
2. **真正需要算力的节点走原版后端** —— 原版 App 自带一个 HTTP/SSE API（`/info`、`/models`、
   `/flows`、`/flows/<id>`、`/run`、`/results/<id>/<file>`，`Authorization: Bearer <token>`，
   见 [docs/api-contract.md](docs/api-contract.md)）。鸿蒙版可以把整张画布 POST 过去，让骁龙
   设备上的 Nightmare 出图，然后把结果图拉回来显示、存相册；
3. **不依赖后端的节点在平板上本地算** —— 纯 ArkTS 像素管线（解码 → RGBA → 变换 → 编码），
   没有 NDK、没有原生库，离线可用。

于是它同时是「一个能用的鸿蒙图像工作流 App」和「原版 Nightmare 的鸿蒙遥控器」。

### 功能清单

**本地节点（tier 0，纯 ArkTS，离线）**

| 节点 | 说明 |
|---|---|
| 输入图片 | 相册选图（PhotoViewPicker）/ 内置示例图，导入沙箱 `files/inputs/`（跨更新保留） |
| AI 提示词 | 给后端模型的文字描述（写你想让 AI 画什么）；本地渲染用不到 |
| 图像信息 | 输出尺寸文本 |
| 缩放 | 拉伸 / 等比（center-crop）双线性缩放 |
| 裁剪 / 适配画布 | 像素矩形裁剪；等比 letterbox + 填充色 |
| 旋转 / 翻转 | 90/180/270；水平/垂直/双向 |
| 灰度 / 反相 / 调色 | 亮度、对比度、饱和度 |
| 混合 | 双图 alpha 混合（尺寸不同自动对齐） |
| 语音朗读 | 系统离线 TTS（Core Speech Kit），读提示词/文本 |
| 输出 | 进结果栏，落盘 PNG，可一键存系统相册 |

**后端节点（tier 1，需要 Nightmare 后端）**

| 节点 | 说明 |
|---|---|
| 文本编码 / 扩散采样 / 超分 / 图像描述 | 参数与原版 sampler 对齐（model/seed/steps/cfg/scheduler/width/height/denoise），整体交给后端 `/run` |

**界面里能直接找到的说明**：`设置 → 后端接入说明` 是「怎么拿 Token / 端口、怎么填地址、401/超时怎么排」的图文步骤；
`设置 → 关于` 是署名 / 许可 / 非官方声明 / 反馈去向 + 「打开上游仓库」「本移植仓库」按钮。

### 2.1 两种渲染模式（hm4 起统一口径，不再自相矛盾）

以前「设置里写后端可选 / 顶栏一直显示后端未连接 / 模型节点又要后端」确实互相打架。现在的口径是明确的：
**App 默认本地模式、离线可用；后端是可选的进阶模式，只有模型节点才需要它。** 界面处处按这个口径显示：

| 状态 | 顶栏左上角 | 设置 → 渲染方式 | 说明 |
|---|---|---|---|
| 默认（本地） | **本地模式**（灰） | 「本地渲染」高亮 | 不用任何配置，缩放/裁剪/调色等图像节点全部离线可用 |
| 后端模式，未填地址 | **后端未配置**（橙） | 「后端渲染」高亮 + 提示填地址 | 不会假装"未连接"：只是还没配 |
| 后端模式，检测中 | 后端检测中… | 正在检测后端… | 启动时若配过地址会自动检测；也可点「测试连接」 |
| 后端模式，在线 | **后端在线 · nightmare 1.6.369 · 空闲**（绿） | 后端在线：… | 「▶ 后端运行」可用 |
| 后端模式，连不上 | **后端未连接**（橙） | 后端未连接：<原因/建议> | 401/404/超时会给出中文定位 |

配套：

- **模型节点（文本编码/扩散采样/超分/图像描述）** 在本地模式下被选中时，检查器顶部会显示
  「◆ 这个节点需要 Nightmare 后端，当前是『本地渲染』」+ 一句原因 + 「去设置切到后端渲染」按钮；
  本地模式下运行到这类节点会给出同样的明确报错，而不是含糊失败。
- 设置里原来叫「Nightmare 后端（可选）」+ 开关，改成 **「渲染方式」两张卡片（本地渲染 / 后端渲染）**，
  下面写明各自能做什么；后端连接区域标注「只有『后端渲染』需要填；本地渲染不用管」。
- 顶栏状态徽标点击直接打开设置（以前是点了就探测后端，本地模式下会莫名其妙"连接失败"）。

### 2.2 中英双语界面（hm5，中文 / English）

按「**中文 / English**」的顺序，界面上的标签全部双语显示，英文不再是"孤零零的参数名"：

| 位置 | 例子 |
|---|---|
| 顶栏 | `本地模式 / Local`、`▶ 运行 / Run`、`适应 / Fit`、`保存 / Save`、`收起 / Hide`、`设置 / Settings`；副标题 `非官方鸿蒙移植 / Unofficial port` |
| 节点库 / 分类 | `图像 / Image`、`模型 / Model`、`工具 / Tools`、`输出 / Output`；节点标题 `缩放 / Resize`、`扩散采样 / Sampler`、`输出 / Output` …；含一行英文说明 |
| 节点卡 | 标题双语、端口 `图像 / Image`、`文本 / Text`、`潜变量 / Latent`、`信息 / Info`；参数摘要用中文短名（`宽:512 高:512`、`亮度:0.5 对比度:0`） |
| 参数面板 | `亮度 / Brightness`、`步数 / Steps`、`引导系数 / CFG`、`种子 / Seed`、`调度器 / Scheduler`、`重绘幅度 / Denoise`、`缩放倍率 / Scale` …；选项 `拉伸 / Stretch`、`等比 / Cover`、`水平 / Horizontal`、`欧拉 / Euler`、`DPM++`、`DDIM`、`LCM`、`中文 / Chinese`、`英文 / English`；提示行也是双语 |
| 画布提示 / 结果栏 | `拖空白 平移 / Pan · 双指 缩放 / Zoom · 点或拖端口 连线 / Link · 点空白 取消 / Close`；`结果 / Results`、`节点 / Node n3`、`✓ 上次运行成功 / OK` |
| 设置 / 助手 / 关于 | `渲染方式 / Render Mode`、`本地渲染 / Local`、`后端渲染 / Backend`、`测试连接 / Test`、`后端接入说明 / Backend Guide`、`主题色 / Accent`、`关于 / 许可 · About / License`；「关于」里另加了一段英文许可/非官方声明 |
| 帮助面板 | 标题与各步骤标题双语，开头有英文摘要；正文保留中文（步骤本身已很长） |
| 状态徽标 | `后端在线 / Online · nightmare 1.6.369 · 空闲 / Idle` 等（`Backend.info` 的 busy 文案也双语） |

说明：`flow JSON` 里的节点 `type`、端口 `name`、widget `name`、option 的存储值**没有改**（仍是 `image.resize`、`image`、`brightness`…），
只改显示层（`Catalog.ets` + `Layout.ets` 的 `widgetLabel / widgetShort / optionLabel / portLabel`），所以与原版互通的 flow 格式不受影响。
日志流（底部日志栏）仍以中文为主，关键状态加了英文（如 `完成 / Done…`）。

### 2.3 「AI 提示词 / Prompt」节点是什么（hm6 澄清）

> 「提示词是什么玩意？正向提示词框为什么是一串英文？」

- **它是什么**：给 AI 的一句话文字描述——你想让它画什么（中文英文都行）。它**只给后端模型节点**（扩散采样等）用；
  本地渲染的缩放/裁剪/调色…完全不需要它。
- **为什么之前框里有一串英文**：那是从上游示例抄来的默认值 `a lovely cat holding a sign that says Nightmare`（"一只可爱的猫举着写有 Nightmare 的牌子"），
  在本地模式下它就那么躺在框里，没头没尾，确实莫名其妙。
- **hm6 的修法**：
  1. 默认值清空；旧画布里那句英文示例在加载时**自动清空**（迁移），输入框改为中文示例占位符：
     `例如：一只橘猫举着写有 Nightmare 的牌子 (e.g. a ginger cat holding a sign that says Nightmare)`；
  2. 节点改名 **「AI 提示词 / Prompt」**，描述写清"写你想让 AI 画什么；只有后端模型节点会读它"；
  3. 本地模式下选中它，右侧顶部直接说明：「这是给 AI 的文字描述（提示词），本地渲染用不到」+ 解释怎么用（中英各一段）；
  4. 字段名从术语「正向/负向提示词」改成 **「描述文字 / Prompt」「不想要的内容 / Negative」**；占位符分别提示"照例子写"和"可留空"；输入框加了边框、占位字缩小到 12。

![提示词节点说明](docs/screenshots/25-prompt-explained.jpeg)

## 3. v2 更新（2026-12-18，hm2）：修掉卡顿和「操作难用」

v1 的问题不是算力，而是**交互状态根本没接上**，加上每帧整页重建。根因与修法：

| v1 的问题 | 根因 | v2 修法 |
|---|---|---|
| 拖节点没反应/很卡 | 拖拽只改了 `node.x/y` 再 `rev++`，而 `rev` 从未被 UI 读取 → 不是响应式；只有个别 `@State` 变化时页面才"顺便"刷新 | 节点改成 `@Observed` + 独立 `NodeCard` 组件（`@ObjectLink`）：拖拽只重绘被拖的那张卡；线由 Canvas 立即重画 |
| 平移/缩放时线留在原地、节点乱跑 | `panX/panY/zoom` 变了但 `drawGraph()` 没被调用（`@Watch` 根本没挂） | 平移/缩放/拖节点的手势回调里**直接** `drawGraph()`；缩放以视口中心为锚点 |
| 点端口连不上线 | 端口圆点贴在卡片边缘、命中区只有一个字形大小；点偏一点就点到画布 → 反而取消选中 | 端口行整行可点（整半张卡片宽 × 28vp 高）；支持**点击输出→点击输入**和**从输出直接拖到输入**两种连线；拖线时有虚线预览与高亮；拖到空白自动取消 |
| 连线/加节点后画面不更新 | 改的是普通数组/Map，没有触发重绘 | 节点/连线用 `@State` 数组整体替换；选中高亮、连线高亮走同一套重绘 |
| 动一下卡一下 | 画布每帧画 ~1000 个网格点 + 每张卡带阴影 + 每帧整页 rebuild | 网格改 ~40 条线；去掉卡片阴影；平移/拖拽不再整页 rebuild |
| 画面太小、字太小、按钮难点 | 9–12vp 字号、210vp 卡片、无缩放按钮 | 卡片 236vp、字号 11–14vp、顶部按钮 40 高；画布右下角 `＋ / － / ⤢`；顶栏「适应」；「收起节点」腾出画布 |
| 选中节点才弹检查器，遮挡画布 | 固定 290 宽侧栏，选中才出现 | 保留侧栏，但选中才出现、点空白收起；参数滑杆/选项/输入框都放大；节点卡上带 `✕` 直接删 |
| 运行反馈弱 | 只有底部一行状态 | 节点边框按运行状态变色（黄=运行中、绿=成功、红=失败）；失败弹 toast + 日志；结果出来也弹 toast；日志栏显示最近 3 行 |
| 重装后示例图丢失导致「输入图片」报错 | 图片存在 cache 目录、被清理；`createImageSource` 失败后 `finally` 又访问 `src.release` 直接抛异常 | 图片输入改存 `files/inputs/`（跨更新保留）；启动时自动修复丢失的示例图；解码失败给出明确报错；`release` 加保护 |
| 保存依赖手动 | 只在运行/退出时写盘 | 任何图变更、参数调节、拖拽结束、连线、缩放/平移后 700ms 防抖自动保存 `last-flow.json` |

实测（真机）：拖节点、平移、缩放、点/拖连线、加节点、删节点、调滑杆、运行、收起节点、适应、设置全部跑通；
四次连续拖拽期间应用 CPU 峰值约 37%（单核计），空闲 0%，内存约 130 MB。截图见
[docs/screenshots](docs/screenshots)（`10`–`14` 为 v2）。

### 3.1 hm3–hm7（后端接入说明 + 渲染模式口径 + 双语界面 + 提示词说明 + 隐私清理）

- **hm3**：新增 [docs/后端接入指南.md](docs/后端接入指南.md)、应用内「后端接入说明」、`tools/mock_backend.py`；
  地址框支持粘贴 `http://ip:port` 自动拆分、Token 去 `Bearer `、401/404/超时中文定位、「清空」按钮、混合画布警告。
- **hm4**：统一「渲染方式」口径（见 §2.1）——顶栏不再默认喊「后端未连接」，而是显示真实模式；
  设置改「本地渲染 / 后端渲染」两张卡片；本地模式下选中模型节点有明确提示 + 一键去设置；
  启动时若已配后端地址会自动检测在线状态。
- **hm5**：界面标签全面「中文 / English」双语（见 §2.2）：节点库、节点卡、端口、参数、选项、按钮、
  顶栏状态、设置/帮助/关于、画布提示；flow 存储格式与逻辑不变。
- **hm6**：「AI 提示词 / Prompt」节点澄清（见 §2.3）：默认英文示例清空并迁移旧画布、中文示例占位、
  本地模式说明、字段改名「描述文字 / 不想要的内容」。
- **hm7**：**恢复并保留后端渲染**（此前一次误删后端模式的改动已全部回滚：`渲染方式 / 后端连接 / 后端接入说明 /
  后端节点 / mock 工具 / 指南` 都在）；同时做仓库隐私清理——设备序列号、UDID、测试机 IP 从工作树与**全部 git 历史**移除，
  签名 HAP 不再入库（`release/` 只留说明），`run.ps1` 改为自动识别设备（`NM_HDC_TARGET` / `hdc list targets`）。

## 4. 工程结构

```
nightmare-harmony/
├── AppScope/app.json5              bundleName com.abrah.nightmare
├── build-profile.json5             target/compatibleSdkVersion 26.0.0（不配 signingConfigs）
├── build.ps1                       一键构建 + 签名（hvigor 出 unsigned → 用 signing/ 自己签）
├── run.ps1                         安装 + 启动 + 截图（内置 hdc 端口回退；设备取 hdc list targets 第一台或 $env:NM_HDC_TARGET）
├── release/                        说明（签名 HAP 不入库：debug profile 内嵌设备 UDID）
├── signing/                        本地 debug 签名材料（不进 git，见 signing/README.md）
├── tools/renew_profile.py          profile 过期后重新签发（华为 AGC API）
├── tools/mock_backend.py           零依赖 mock 后端（验证后端模式链路，见后端接入指南 §8）
├── entry/src/main/ets/
│   ├── entryability/EntryAbility.ets   全屏 + 横屏 + 深色
│   ├── pages/Index.ets                 画布页（视口、手势、连线、检查器、结果栏、弹层）
│   ├── view/NodeCard.ets               @Observed/@ObjectLink 节点卡（拖拽/端口/运行态）
│   └── model/
│       ├── Types.ets               节点/端口/flow/结果/设置数据模型
│       ├── Catalog.ets             18 个节点的定义（端口、widget、tier）
│       ├── Layout.ets              卡片/端口几何、连线锚点、配色
│       ├── Engine.ets              拓扑排序执行器 + 本地节点实现
│       ├── ImageOps.ets            纯 ArkTS 像素引擎（缩放/裁剪/旋转/调色/混合/编解码）
│       ├── Backend.ets             原版 HTTP/SSE API 客户端 + flow 导入导出
│       ├── Store.ets               flow / 设置持久化（沙箱 JSON）
│       ├── Json.ets                手写 JSON 解析（ArkTS 禁 any/索引访问）
│       └── Tts.ets                 Core Speech Kit 离线语音
├── docs/
│   ├── 移植报告.md                   APK 解剖 + 路线评估 + v2 重构 + 许可
│   ├── 后端接入指南.md               如何拿 Token/端口、填地址、curl 验证、排错、mock 测试、未验证点
│   ├── api-contract.md             原版 HTTP API / flow 格式 / 节点清单（逆向笔记）
│   ├── ohos-arkts-api.md           本机 SDK 的 ArkTS API 速查
│   └── screenshots/                真机截图
├── CHANGELOG.md
├── LICENSE.md                      CC BY-NC 4.0 全文（继承自上游）
└── NOTICE.md                       署名 / 修改声明 / 非官方声明 / 模型与第三方许可
```

## 5. 构建 / 安装

前置：DevEco Studio 26（SDK API 26）在 `C:\Program Files\Huawei\DevEco Studio`；`signing/` 里有有效的
`com_abrah_nightmare.p7b` + 配套 `xiaobai.p12` / `xiaobai-cert.cer`（见 [signing/README.md](signing/README.md)）。

```powershell
# 构建（hvigor 出 unsigned HAP，再用 signing/ 签成 out\entry-default-signed.hap）
powershell -File H:\DSH\deepseek\nightmare-harmony\build.ps1

# 安装 + 启动 + 抓 hilog + 截图（设备自动取 hdc list targets 第一台；多设备时先 $env:NM_HDC_TARGET='<serial>'）
powershell -File H:\DSH\deepseek\nightmare-harmony\run.ps1 -WaitSec 6
```

> 本机 `hdc` 默认端口 8710 落在 Windows 保留端口段（8692–8791）里，server 会
> `uv_tcp_bind permission denied`；`run.ps1` 已自动改用 `OHOS_HDC_SERVER_PORT=33017` 并在需要时拉起
> server。手工执行时先 `$env:OHOS_HDC_SERVER_PORT='33017'; hdc start` 即可。

构建分两步（见 [docs/签名与构建.md](docs/签名与构建.md)）：

1. `hvigor assembleHap` 编译 ArkTS、打包（`build-profile.json5` 里**不配 signingConfig**，
   否则 hvigor 会拿过期的 DevEco 证书去签、直接报证书过期/包名不匹配）；
2. `build.ps1` 再用 SDK 自带的 `hap-sign-tool.jar` + `signing/` 下的 debug 身份签一次。

签名身份有效期到 **2027-12-12**，绑定 bundle `com.abrah.nightmare` 和本机平板的 UDID（不写进仓库）。
过期后跑 `python tools/renew_profile.py --bundle com.abrah.nightmare --state-dir <hap_installer 状态目录> --out signing/com_abrah_nightmare.p7b` 续签即可。

## 6. 如何获取并接入后端 API（真模型出图）

**完整步骤、curl 验证、排错表和未验证点：[docs/后端接入指南.md](docs/后端接入指南.md)**（应用内：设置 → 后端接入说明）。

一句话版：

1. **后端 = 另一台骁龙设备上运行的原版 Nightmare**（本移植不带模型/引擎）。先在原版 App 里成功出过一张图（保证它的引擎能起）。
2. 原版 App → **设置 → API** → 打开 API 开关 → **复制 Token** → **记下页面显示的端口**（⚠️ 不是 8189，8189 是原版内部 DiT 引擎端口）。
3. 查骁龙设备的**局域网 IP**（设置 → 关于手机 → 状态 → IP），确认它与鸿蒙平板在**同一 Wi-Fi**（无 AP 隔离）。
4. 回鸿蒙版 **设置**：地址只填 IP（不带 `http://`/端口）、端口填数字、Token 只填 token 本身（不带 `Bearer `）→ 点 **测试连接** →
   显示 `nightmare 1.6.369 · 空闲` 即通 → 打开 **后端渲染模式** → 顶栏变「▶ 后端运行」。
5. **推荐用法**：先点「**从后端载入画布**」把手机上的画布拉过来，再点「▶ 后端运行」（原因见指南 §7：原版只认它自己的节点类型；
   鸿蒙本地节点 `image.resize` 等原版不认识，混合画布暂不能一次跑完）。
6. 没有骁龙设备也能验证链路：`python tools/mock_backend.py --port 33018 --token testtoken`，
   鸿蒙版地址填电脑 IP、端口 33018、Token testtoken 即可（mock 只返回两张占位图，不出真图）。

连通性自测（PowerShell）：

```powershell
Invoke-RestMethod -Uri "http://<骁龙设备IP>:<端口>/info" -Headers @{ Authorization = "Bearer <Token>" }
# 期望: {"app":"nightmare","version":"1.6.369","api":1,"busy":false}
```

鸿蒙版实际发的请求：`POST /run`，body `{ "flow": "", "graph": "<format 2 flow JSON>", "prompt": "...", "negative": "...", "stream": false }`；
解析 SSE 的 `start / warnings / results / failed / done`；对 `results` 里的 `{url,w,h,kind,node}` 再 `GET /results/<runId>/<file>`（同样带 Bearer）。
「从后端载入画布」走 `GET /flows` + `GET /flows/<id>`。

## 7. 验证记录（真机）

| 验证项 | 结果 | 证据 |
|---|---|---|
| HAP 构建 / debug 签名 / `hdc install` / `verify-app` | ✅ | `out/entry-default-signed.hap`（本地，不入库） |
| 启动、全屏横屏、深色 | ✅ | 00 |
| 拖节点：节点跟手、连线跟随重画 | ✅（hm2） | 交互实测；`10`–`13` 场景 |
| 平移画布：节点与线一起动 | ✅（hm2） | 实测 + CPU 采样（峰值 ~37%） |
| 缩放：`＋/－/双指`、适应画布、收起节点 | ✅（hm2） | 13 |
| 点击端口连线（输出→输入）与断开 | ✅（hm2） | 10、11 |
| 从输出端口拖到输入端口连线 | ✅（hm2） | 11 |
| 加节点 / 选节点 / 删节点（卡上 `✕` 与检查器「删除」） | ✅（hm2） | 实测 |
| 检查器滑杆实时改参数、节点摘要同步、运行结果变化 | ✅（hm2：brightness 0→0.5，输出变亮） | 12 |
| 本地管线：示例图 → 512² → 调色 → 反相 → 输出 | ✅（hm2） | 00、12 |
| 结果查看器 / 存相册（SaveButton 安全控件 + 系统授权） | ✅ | 02、03 |
| 设置面板 / 主题色 / 后端配置 / 关于与两个仓库按钮 | ✅（hm2） | 06、14 |
| 「后端接入说明」图文步骤（Token/端口/填法/排错） | ✅（hm3） | 15 |
| mock 后端 `tools/mock_backend.py`：/info /flows /run(SSE) /results | ✅ | 05、16（真机端到端）、curl 自测 |
| 设置里粘贴 `ip:port` 自动拆分、Token 去 `Bearer ` 前缀、测试连接、后端运行 | ✅（hm3，对 mock 端到端：2 张 640×640） | 16、05 |
| 「清空」后端配置（恢复本地模式） | ✅（hm3） | 06 |
| 「渲染方式」两卡片 + 状态行（本地/后端未配置/在线） | ✅（hm4，对 mock） | 17、20、19 |
| 本地模式下选中模型节点 → 检查器「需要后端」提示 + 「去设置」按钮 | ✅（hm4） | 18 |
| 顶栏状态口径：本地模式（灰）/ 后端未配置 / 后端在线（绿） | ✅（hm4） | 00、20、19 |
| 中英双语标签：节点/端口/参数/选项/按钮/设置/帮助/关于 | ✅（hm5） | 00、21、22、23、24 |
| AI 提示词：默认空 + 中文示例占位 + 本地模式说明 + 旧英文示例自动清空 | ✅（hm6） | 25 |
| 后端模式：POST `/run` → SSE → 下载 2 张结果 | ✅（hm1 / hm3 两次对 mock 实测） | 05、16 |
| 启动器名「Nightmare 鸿蒙版」、标题栏「非官方鸿蒙移植」 | ✅ | 08、00 |
| 覆盖安装后恢复画布 / 自动保存 / 丢失示例图自愈 | ✅（hm2） | 实测 |
| 相册选图（系统选择器） | ⚠️ 代码按 API 26 契约实现，未自动化点过系统选择器 | — |
| 系统离线 TTS | ⚠️ 代码路径已接 Core Speech Kit，未自动化听音 | — |

## 8. 已知限制 / 后续

- **本地节点只做图像类**：扩散/超分/LLM 仍只能在原版后端（骁龙 NPU）上跑——这是硬件决定的。
  纯鸿蒙本地出图的路线见 [docs/移植报告.md](docs/移植报告.md) §6。
- 像素管线是 ArkTS 循环，大图（>2048 长边）会自动降采样；极端大图/多节点串联仍偏慢，后续可迁到
  NAPI/C++ 或 `PixelMap.applyScale` 等原生路径。
- 节点数为几十个时仍可，但连线命中与画布重绘是 O(节点数+连线数)，超大画布未做空间索引。
- 后端模式尚未对真实 Nightmare 手机做端到端（只对着按契约写的 mock 后端验证过）。
- 相册选图 / TTS 需要真机手动点一下确认（系统选择器与离线音色）。

## 9. 许可与参考

- [LICENSE.md](LICENSE.md) —— CC BY-NC 4.0 全文（继承自上游）
- [NOTICE.md](NOTICE.md) —— 上游署名、本移植的修改说明、非官方/非商业声明、模型与第三方许可
- [CHANGELOG.md](CHANGELOG.md) —— 版本变更
- 上游 Nightmare Mobile：<https://github.com/AbrahamPaulJ/nightmare-mobile> ·
  [用户手册](https://abrahampaulj.github.io/nightmare-mobile/) ·
  [credits](https://abrahampaulj.github.io/nightmare-mobile/credits/) ·
  [NOTICE](https://github.com/AbrahamPaulJ/nightmare-mobile/blob/main/NOTICE)
- 本移植仓库：<https://github.com/WenYang1108/unofficial-nightmare-mobile-harmonyos>
- [docs/移植报告.md](docs/移植报告.md) —— APK 解剖、路线评估、v2 重构、许可
- [docs/后端接入指南.md](docs/后端接入指南.md) —— 如何获取/填写后端 API、排错、mock 测试、未验证点
- [docs/api-contract.md](docs/api-contract.md) —— 原版 HTTP API / flow 格式 / 节点目录（从 dex 逆出来的）
- [docs/签名与构建.md](docs/签名与构建.md) —— 为什么两步签名、证书过期怎么续
- 同机 ig5（Phigros/Unity）移植工程：`H:\DSH\deepseek\ig5phigros`（bionic 兼容层；本项目没走那条路，原因见移植报告）
