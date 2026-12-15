# Build 360 — ApiSignerV2 设备签名（服务端强制）

## 故障与根因（2026-12-15 实证）
- 现象：首页骨架「暂无内容/点按重试」、封面全空白、登录验证码空白报「请更新 App 到最新版本后再试」。三者同源：列表与 captcha 接口整体被闸，不是图床（tp.mllsh.com/tp.spfcas.com 双域名 200、XOR 解密正常）。
- 旧请求形态（jdsignature + app_version_number 任意值/UA/channel/host 变化）全部 success:0 action=UpgradeRequired，data.settings.VERSION="1.9.44|2"。签名本身有效（乱填 md5 回 400）。
- 官方 1.9.43.7 与 1.9.44.21 均含 ApiSignerV2（Dart ApiSignatureInterceptor + 原生 apiKeyIdV2/apiSignV2/saveDeviceSecret），两版 keyId 与 app key 相同；服务端在 12-13（captcha 可匿名取图）到 12-15 之间把 V2 改为强制。

## 协议（静态逆向 + 匿名探针实证）
- canonical = `JD2\n{METHOD}\n{apiPath}\n{query}\n{sha256(body)hex}\n{ts秒}\n{nonce24位字母数字}\n{identity}`，无尾随换行。
- 注册：POST /api/v2/devices，JSON body {"platform":"ios","app_version":"official","app_version_number":"1.9.44"}，头 X-JD-Key/X-JD-Ts/X-JD-Nonce/X-JD-Sign（app key HMAC-SHA256，identity=keyId）→ device_id/device_secret/server_time。
- 普通请求：头 X-JD-Device/X-JD-Ts/X-JD-Nonce/X-JD-Sign（key=utf8(device_secret)，identity=device_id），不带 X-JD-Key/jdsignature。
- 实证：注册 success=1；签名后 captcha success=1（captcha_key/image/expires_in）；movies/latest success=1，cover_url/thumb_url host 均为 tp.mllsh.com。

## AVDB 实现
- APIClient：请求前 ensureDevice（并发合并、失败退避 60s/InvalidAppKey 1800s），注册失败回退旧 jdsignature；DeviceExpired/InvalidSignature 清设备重注册重发一次，ClockSkew 同步 server_time 后重发一次。
- device_id/时钟偏移存 UserDefaults，device_secret 存 Keychain。app_version_number 升 1.9.44。
- 门禁 scripts/test-apiv2-360.py + apiv2-360 job；版本号滚动 359→360（Info.plist/pbxproj/package-lut360/AVDB-360 产物名/全部版本钉）。
- 本地脚本套件与 Build 359 基线对比：失败集合零新增（51 个既有失败两边一致）。
- 待装机验收：冷启动首页列表与封面、登录验证码取图与真实账号登录、设备过期自动重注册。
