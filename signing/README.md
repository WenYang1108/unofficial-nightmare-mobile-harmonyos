# signing/ — 本地 debug 签名材料（不进 git）

这个目录里的文件被 `.gitignore` 排除，克隆仓库后是空的。构建/安装需要：

| 文件 | 说明 |
|---|---|
| `com_abrah_nightmare.p7b` | 华为 AGC 签发的 debug provisioning profile：包名 `com.abrah.nightmare`、绑定设备 UDID、有效期约 1 年 |
| `xiaobai-cert.cer` | 账号里的 debug 证书链（root → Huawei CBG Developer Relations CA G2 → leaf） |
| `xiaobai.p12` | 与上述证书匹配的私钥（别名 `xiaobai`，密码 `xiaobai123`） |

## 怎么拿到这些材料

**方式 A：复用侧载工具的状态（本项目本机就是这么做的）**

如果本机用过「鸿蒙安装助手 / 小白调试助手」并登录过华为开发者账号，它的状态目录里会有
`userInfo.json`、`store\`（包含公共 debug 身份的 `*.p12`、证书链、以及已签发的 p7b）。
本移植用 `tools/renew_profile.py` 复用这个账号状态，给 `com.abrah.nightmare` 单独签一张 profile：

```powershell
python tools\renew_profile.py `
  --bundle com.abrah.nightmare `
  --state-dir "C:\Users\<你>\Documents\hap_installer" `
  --out signing\com_abrah_nightmare.p7b `
  --cert-out signing\xiaobai-cert.cer
```

然后把 `store\xiaobai.p12` 复制为 `signing\xiaobai.p12`。

**方式 B：用 DevEco Studio 的自动签名**

DevEco Studio → Project Structure → Signing Configs → 勾选 *Automatically generate signature* → Apply。
它会生成 `~/.ohos/config/default_*.p7b / .cer / .p12`。把这三个文件拷到 `signing/`，并在
`build.ps1` 里改 `-appCertFile / -profileFile / -keystoreFile / -keyPwd / -keystorePwd / -keyAlias`
（注意：新 profile 的 `bundle-name` 必须是 `com.abrah.nightmare`，否则安装/启动会被系统拒绝）。

**方式 C：直接用 `release/` 里的 HAP**

`release/Nightmare-1.6.369-hm6-harmony-arm64-signed.hap` 已经签好；但 profile 绑定了本机的
平板 UDID（`<udid-redacted>`），换设备需要按上面任意一种方式重新签发 profile 再签一次。

## 注意

- profile 过期后设备启动会弹「应用已过期」（`aa start` 返回 `10106105`），`hdc install` 仍会成功。
  重新跑 `renew_profile.py` 即可，详见 [docs/签名与构建.md](../docs/签名与构建.md)。
- 这套 debug 身份是公开的公共调试材料（不是私密密钥），但 profile 是你的账号签发的；
  不要把别的私有证书/账号信息提交进仓库。




