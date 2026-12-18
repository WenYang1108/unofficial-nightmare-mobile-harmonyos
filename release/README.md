# release/ — 为什么这里没有 HAP

签名后的 HAP **不再提交进仓库**。

原因：debug 签名用的 provisioning profile 绑定了签名者本机平板的 UDID，这个 UDID 会嵌进 HAP 的签名块里；
把签名 HAP 入库等于把设备 UDID 公开。之前的 hm1–hm6 签名 HAP 已从 git 历史中移除。

自己构建 + 用**你自己的** debug profile 签名：

```powershell
powershell -File build.ps1     # 产物: out/entry-default-signed.hap
powershell -File run.ps1       # 安装 + 启动（设备自动取 hdc list targets 第一台，或 $env:NM_HDC_TARGET）
```

签名材料放 `signing/`（已 gitignore），步骤见 [signing/README.md](../signing/README.md) 与 [docs/签名与构建.md](../docs/签名与构建.md)。
