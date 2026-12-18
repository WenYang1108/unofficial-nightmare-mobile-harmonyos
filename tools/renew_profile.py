#!/usr/bin/env python3
"""
Renew the HarmonyOS debug provisioning profile used to sign this HAP.

Background
----------
Huawei only lets a HarmonyOS device install a HAP signed with a *provisioning
profile* (p7b) issued for that exact bundle name, that exact developer cert and
that device's UDID. Profiles expire (debug ones live ~1 year), and once the
profile is past its validity the tablet refuses to launch the app with
「应用已过期」.

The p7b is issued by Huawei's AGC "ide/test/provision" API and authenticated by a
Huawei developer account token.  If you previously used a HAP sideload tool
(小白调试助手 / 鸿蒙安装助手), the account token is cached in its state folder
(`userInfo.json`) and this script can reuse it:

    python renew_profile.py --bundle com.abrah.nightmare \
        --state-dir "C:\\Users\\<you>\\Documents\\hap_installer" \
        --out signing/com_abrah_nightmare.p7b --cert-out signing/xiaobai-cert.cer

If the access token is stale the script refreshes it through
`jwToken/check?refresh=true`; if the refresh token itself expired you must log in
again in the GUI tool once (or in DevEco Studio: Project Structure → Signing
Configs → Automatically generate signature) and re-run this script.

The p12 / cert printed at the end must be the identity matching `cert/id` chosen
here.  In the shipped project that is `signing/xiaobai.p12` (alias `xiaobai`,
password `xiaobai123`) — a public debug identity shipped by 小白调试助手, as
documented by the installer tool's own README.
"""

import argparse
import json
import os
import re
import sys
import urllib.error
import urllib.request

API = "https://connect-api.cloud.huawei.com/api"
AUTH = "https://cn.devecostudio.huawei.com/authrouter/auth/api"


def call(url, token, uid, method="GET", body=None, extra=None, raw=False):
    headers = {
        "oauth2Token": token,
        "teamId": uid,
        "uid": uid,
        "Content-Type": "application/json",
    }
    if extra:
        headers.update(extra)
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, method=method, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=40) as resp:
            payload = resp.read()
            return resp.status, payload if raw else payload.decode("utf-8", "replace")
    except urllib.error.HTTPError as exc:
        return exc.code, exc.read().decode("utf-8", "replace")


def download(url):
    req = urllib.request.Request(url)
    with urllib.request.urlopen(req, timeout=60) as resp:
        return resp.read()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--bundle", required=True, help="bundleName, e.g. com.abrah.nightmare")
    ap.add_argument("--state-dir", required=True, help="folder containing userInfo.json")
    ap.add_argument("--out", required=True, help="output p7b path")
    ap.add_argument("--cert-out", default="", help="optional: also download the account debug cert chain here")
    ap.add_argument("--udid", default="", help="device UDID to bind (default: every registered device)")
    ap.add_argument("--acl", default="", help="comma separated ACL permissions (usually empty)")
    args = ap.parse_args()

    account_path = os.path.join(args.state_dir, "userInfo.json")
    with open(account_path, encoding="utf-8") as fh:
        info = json.load(fh)
    token, uid, jwt = info.get("accessToken", ""), info.get("userId", ""), info.get("jwtToken", "")
    if not token or not uid:
        sys.exit("userInfo.json has no accessToken/userId — log in with the GUI tool first")

    # 1) refresh the access token when possible
    if jwt:
        code, resp = call(f"{AUTH}/jwToken/check", token, uid, extra={"refresh": "true", "jwtToken": jwt})
        if code == 200:
            m = re.search(r'"accessToken"\s*:\s*"([^"]+)"', resp)
            u = re.search(r'"userId"\s*:\s*"([^"]+)"', resp)
            if m:
                token = m.group(1)
                uid = u.group(1) if u else uid
                info["accessToken"], info["userId"], info["teamId"] = token, uid, uid
                with open(account_path, "w", encoding="utf-8") as fh:
                    json.dump(info, fh, ensure_ascii=False)
                print("[auth] access token refreshed")
        else:
            print(f"[auth] refresh failed ({code}) — trying cached token anyway")

    # 2) pick the newest debug certificate of the account
    code, resp = call(f"{API}/cps/harmony-cert-manage/v1/cert/list", token, uid)
    if code != 200:
        sys.exit(f"cert/list failed: {code} {resp[:200]}")
    certs = [
        c for c in re.findall(r"\{[^{}]*\}", resp) if '"certType":1' in c
    ]
    if not certs:
        sys.exit("account has no debug certificate — let DevEco / the GUI tool create one first")
    best = None
    for block in certs:
        cid = re.search(r'"id":"([^"]+)"', block)
        exp = re.search(r'"expireTime":(\d+)', block)
        if not cid:
            continue
        item = (int(exp.group(1)) if exp else 0, cid.group(1), block)
        if best is None or item[0] > best[0]:
            best = item
    cert_id, cert_block = best[1], best[2]
    obj = re.search(r'"certObjectId":"([^"]+)"', cert_block)
    print(f"[cert] using debug cert {cert_id}")

    if args.cert_out and obj:
        code, resp = call(f"{API}/amis/app-manage/v1/objects/url/reapply", token, uid,
                          method="POST", body={"sourceUrls": obj.group(1)})
        m = re.search(r'"newUrl":"([^"]+)"', resp)
        if m:
            blob = download(m.group(1).replace("\\/", "/"))
            os.makedirs(os.path.dirname(os.path.abspath(args.cert_out)), exist_ok=True)
            with open(args.cert_out, "wb") as fh:
                fh.write(blob)
            print(f"[cert] wrote cert chain {args.cert_out} ({len(blob)} B)")

    # 3) registered devices
    code, resp = call(f"{API}/cps/device-manage/v1/device/list?start=1&pageSize=100&encodeFlag=0", token, uid)
    if code != 200:
        sys.exit(f"device/list failed: {code} {resp[:200]}")
    devices = re.findall(r'\{"id":"([^"]+)","deviceName":"[^"]*","udid":"([^"]*)"', resp)
    if not devices:
        sys.exit("account has no registered device — open the tablet once in the GUI tool / DevEco")
    if args.udid:
        chosen = [d for d in devices if d[1].lower() == args.udid.lower()]
        if not chosen:
            sys.exit(f"UDID {args.udid} is not registered on this account")
    else:
        chosen = devices
    ids = [d[0] for d in chosen]
    print(f"[device] binding {len(ids)} device(s): " + ", ".join(d[1][:12] + "…" for d in chosen))

    # 4) issue a fresh provisioning profile
    acl = [a for a in (x.strip() for x in args.acl.split(",")) if a]
    body = {
        "provisionName": "nm_" + args.bundle.replace(".", "_"),
        "aclPermissionList": acl,
        "deviceList": ids,
        "certList": [cert_id],
        "packageName": args.bundle,
    }
    code, resp = call(f"{API}/cps/provision-manage/v1/ide/test/provision/add", token, uid,
                      method="POST", body=body)
    if code != 200:
        sys.exit(f"provision/add failed: {code} {resp[:300]}")
    m = re.search(r'"provisionFileUrl":"([^"]+)"', resp)
    if not m:
        sys.exit(f"provision/add returned no url: {resp[:300]}")
    blob = download(m.group(1).replace("\\/", "/"))
    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    with open(args.out, "wb") as fh:
        fh.write(blob)

    # 5) show what we got
    text = blob.decode("utf-8", "replace")
    start = text.find('{"version-name"')
    validity = re.search(r'"validity":\{[^}]*\}', text)
    bundle = re.search(r'"bundle-name":"([^"]+)"', text)
    print(f"[profile] {args.out} ({len(blob)} B)")
    print(f"[profile] bundle={bundle.group(1) if bundle else '?'} {validity.group(0) if validity else ''}")
    print("now run: powershell -File build.ps1   (signing/ must contain this p7b + the matching p12)")


if __name__ == "__main__":
    main()
