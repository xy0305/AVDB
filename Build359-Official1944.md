# Build 359 — 登录验证码 + 官方 1.9.44 同步

## 登录验证码（实证 2026-12-13，假账号连测三次）
- POST /api/v1/auth/captcha（空 form）→ captcha_type=image、captcha_key、image（base64 GIF 200x70）、expires_in=300。GET 为 404。
- POST /api/v1/sessions 必须带 captcha + captcha_key；不带返回 UpgradeRequired「请更新 App 到最新版本后再试」（与 app_version_number 无关，1.9.28/1.9.44/1.9.45 全挡），错码 InvalidCaptcha，正确码进凭据校验（假账号 NonExistentUser）。
- AVDB 登录页：自动拉图、点图/按钮刷新、失败换图、过期拦截；Token 模式不变。真实账号全程待装机验收。

## 1.9.44 十一项
1. 影片分享卡片：详情右上菜单「生成卡片」，10 模板、封面模糊开关、保存相册。
2. 短评卡片：ReviewRow 生成入口，10 模板、显示封面开关；Review 补 movie 摘要解码。
3. 清单详情批量移除：仅我的清单，多选+循环单条 remove 接口。
4. 近期浏览多选移除：POST /api/v1/users/batch_remove_recent_viewed（接口存在已证，movie_ids 字段名未实证，装机验收）。
5. 磁链排序：默认/日期/大小双向/文件数，@AppStorage 记住；nil 沉底、size 归一。
6. 使用 PikPak 打开：MagnetRow contextMenu；pikpak_url 为 http 时直开，否则 mypikpak add 兜底（未实证）。
7. 标题 [翻译]：无中文标题时显示，设置可选 Google/必应/百度（网页链接）；标题 textSelection 长按选字；xAI 简介翻译保留。
8. 公告：startup settings.NOTICE 启动弹窗、「30 天内不再提醒」（内容变仍弹）、首页「公告」按钮、公告页含更新说明。更新提示本身不适用（侧载分发），以公告页更新说明段替代。
9. 关于页：/api/v1/about 分组网址列表（官网/其他可用网址/Telegram）。
10. 看短评分分页：hotly page/limit 实测生效，触底加载去重。
11. 其他优化：无具体条目，不硬凑。

## 验证
- 本地脚本套件与 Build 358 基线对比：失败集合零新增（51 个既有失败两边一致，多为需模拟器/真机类）。
- 新增门禁 test-captcha359.py + test-official359.py，official-359 job。
- 待装机：真实账号登录全程、卡片视觉与相册保存、movie_ids 字段、PikPak add、公告弹窗观感。
