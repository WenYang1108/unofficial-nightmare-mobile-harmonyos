# NOTICE — 署名、许可与修改声明

**Nightmare 鸿蒙版（Nightmare for HarmonyOS）是一个非官方、非商业的修改版移植**
（unofficial, modified port），不是 Nightmare Mobile 的官方发布，也未经原作者审核或背书。

- **本移植仓库**：<https://github.com/WenYang1108/unofficial-nightmare-mobile-harmonyos>
- **问题反馈**：请到[本移植仓库的 issue](https://github.com/WenYang1108/unofficial-nightmare-mobile-harmonyos/issues)（不要报给上游作者）

## 上游项目

- **Nightmare Mobile**（Android / 骁龙 NPU）— 作者 **Abraham Paul Jaison**
  - 仓库：<https://github.com/AbrahamPaulJ/nightmare-mobile>
  - 版本：1.6.369（本移植针对该版本逆向/重写）
  - 许可：**CC BY-NC 4.0**（Attribution-NonCommercial 4.0 International）
    <https://creativecommons.org/licenses/by-nc/4.0/>，全文见本仓库 [LICENSE.md](LICENSE.md)
  - 上游的许可继承自 [xororz/local-dream](https://github.com/xororz/local-dream)（同样 CC BY-NC 4.0），
    未附加额外限制
  - 上游的第三方组件与模型清单：[NOTICE](https://github.com/AbrahamPaulJ/nightmare-mobile/blob/main/NOTICE)、
    [credits](https://abrahampaulj.github.io/nightmare-mobile/credits/)
  - 使用手册：<https://abrahampaulj.github.io/nightmare-mobile/>

**本移植中的代码（ArkTS 画布/节点图/像素管线/后端客户端/文档）沿用 CC BY-NC 4.0**，与上游同一许可。
你可以自由使用、修改、再分发，但**不得用于商业用途**，且再分发时须保留署名与相同许可。

## 本移植修改了什么

本移植**没有**复制上游的 Android 源码、APK、原生库（`.so`）、模型、字体或插件；它是面向
HarmonyOS（ArkTS / ArkUI）的独立重写。具体：

| 部分 | 说明 |
|---|---|
| 画布 / 节点图 / 参数面板 / 结果栏 | 按上游交互与 `format 2` flow 文档模型用 ArkTS 重写；v2（hm2）用 `@Observed`/`@ObjectLink` 节点卡 + Canvas 立即重绘重构了交互 |
| 节点目录（18 个节点）与参数语义 | 参考上游 1.6.369 的节点/采样器词表（`prompt`、`seed`、`steps`、`cfg`、`scheduler`、`denoise`…）重新定义 |
| 图像处理节点 | 全新实现：纯 ArkTS 的 RGBA 像素管线（缩放/裁剪/letterbox/旋转/翻转/灰度/反相/调色/混合），上游是 native host ops |
| 模型节点（tier 1） | **不在本机执行**：通过 HTTP/SSE 调用你另一台设备上运行的原版 Nightmare 的公开 API（`/info`、`/flows`、`/run`、`/results/…`），契约来自对 1.6.369 APK 的黑盒分析（见 [docs/api-contract.md](docs/api-contract.md)） |
| 语音朗读 | 改为调用 HarmonyOS 系统离线 TTS（Core Speech Kit），上游是 ACE/YuE 本地模型 |
| 保存到相册 | 改用 HarmonyOS 的 `SaveButton` 安全控件 + MediaLibrary |
| 图标、示例图片 | 本项目自行生成，未使用上游美术资源 |
| 示例提示词 | 早期版本曾把上游示例里的 `a lovely cat holding a sign that says Nightmare` 作为默认预填（CC BY-NC 4.0，署名同上）；hm6 起默认清空（空输入框 + 中文示例占位），仅作为占位/文档引用保留 |

**本移植不包含**：Nightmare Mobile 的 APK、任何 `lib*.so`、QNN/QAIRT 运行时、模型权重、字体、
`assets/plugins` 插件包、上游图标或截图。APK 仅在本机被分析以理解其公开 HTTP 契约与节点词表，
分析笔记在 `docs/api-contract.md`（属于对上游作品的描述性说明）。

## 模型与第三方组件（各自许可）

- 本移植**不打包、不下载任何模型**，也不分发 Qualcomm QAIRT/QNN 或任何上游的第三方库。
- 通过「后端模式」使用时，出图/超分/视觉/语音模型运行在你另外那台骁龙设备上的原版 Nightmare 里，
  那些模型遵循**各自的许可**（很多是 NonCommercial 或带模型卡条款）。上游的
  [NOTICE](https://github.com/AbrahamPaulJ/nightmare-mobile/blob/main/NOTICE) 与
  [credits](https://abrahampaulj.github.io/nightmare-mobile/credits/) 逐项列出了它们——**分发或下载前请逐项核对**。
- 本移植只使用 HarmonyOS 系统能力（ArkUI、Image Kit、Core File Kit、Core Speech Kit、Network Kit 等），
  它们随系统提供，不作为本仓库的一部分分发。
- 开发/构建时用到的工具（DevEco Studio / hvigor / SDK `hap-sign-tool` 等）遵循各自许可。
- `signing/` 下的 debug 签名材料 **不进 git**：其中 p12/cert 来自侧载工具「小白调试助手」公开发布的
  **公共调试签名身份**，profile 绑定的是本机包名与设备 UDID，仅用于本机 debug 安装；上游 Nightmare Mobile
  不使用它。怎么准备见 [signing/README.md](signing/README.md) 与 [docs/签名与构建.md](docs/签名与构建.md)。

## 非官方声明与问题反馈

- **这是非官方移植。** 请不要把本版本的 bug、兼容性问题或安装问题报给上游 Nightmare Mobile 的作者
  （Abraham Paul J）或上游 issue 区；请到[本移植仓库](https://github.com/WenYang1108/unofficial-nightmare-mobile-harmonyos/issues)
  反馈。
- 上游对「鸿蒙本体」的技术说明：上游的 NPU 路径是 **Qualcomm 专属（QNN + Hexagon）**，
  在麒麟（Kirin）芯片上需要走 CPU/GPU 路线或华为自己的 NPU 栈——这正是本移植采用
  「设备端图像管线 + 后端桥」而不是直接搬推理栈的原因，详见 [docs/移植报告.md](docs/移植报告.md)。
- 本项目谢绝任何形式的商业售卖/付费分发/广告变现；也请不要把本移植当作上游官方版本宣传。
- 如果你喜欢原版，请去给上游点 Star、反馈或打赏：<https://github.com/AbrahamPaulJ/nightmare-mobile> ·
  [Buy Me a Coffee](https://buymeacoffee.com/abrahampaulj) · [爱发电](https://afdian.com/a/abrahampj)。

## 许可速查

| 内容 | 许可 |
|---|---|
| 本移植的代码与文档（含对上游的改写部分） | CC BY-NC 4.0（同上游） |
| 上游 Nightmare Mobile 及其衍生（local-dream 等） | CC BY-NC 4.0，© 2026 Abraham Paul Jaison 等 |
| 模型权重、QNN/QAIRT、第三方库 | 各自许可，本仓库不包含 |
| HarmonyOS SDK / 系统服务 | 华为及各自权利人许可 |
