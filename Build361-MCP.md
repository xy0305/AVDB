# Build 361 — MCP 服务器 + 卡片堆叠查看方式

Muse / Kai，2026-12-15。unsigned 侧载包，产物 AVDB-361-release。

## MCP 服务器

AVDB 当 MCP（Model Context Protocol）服务器，把只读影片资料暴露给外部 AI 客户端。

- 协议：Streamable HTTP，`POST /mcp`，JSON-RPC 2.0，支持 `initialize`（protocolVersion 协商，缺省 2025-03-26）、`notifications/initialized`、`ping`、`tools/list`、`tools/call`，含批量请求；`GET /mcp` 回 405（不提供 SSE 流），`GET /health` 回 `ok`。
- 传输：Network 框架 NWListener 自写最小 HTTP/1.1，无第三方依赖。默认端口 8765，设置里可改。
- 安全模型：默认关闭，用户在「我的 → MCP 服务器」手动开启；仅 App 前台运行，进后台自动停、回前台按开关恢复。随机访问令牌存 Keychain，请求须带 `Authorization: Bearer <令牌>`，无/错令牌 401；设置页可复制地址与令牌、可重置令牌（旧令牌立即失效）。日志不记录令牌与账号信息。
- 工具（全部只读，复用现有 JavDBSDK/APIClient 设备签名与登录 token 路径）：
  - `search_movies`：关键词/番号搜索（需 AVDB 内已登录）。
  - `get_movie_detail`：按 id 或番号查详情；磁链只返回数量，不返回磁链原文。
  - `list_favorites`：想看/看过/收藏清单/收藏演员（需登录，未登录明确报错）。
  - `latest_movies`：最新上架。
  - `rankings`：排行榜（需登录）。
- 不暴露任何写操作：不收藏/取消、不改清单、不登录、不推送 115。
- 已知限制：前台 only（iOS 后台不能常驻监听）；无 SSE 流，响应为单发 JSON；局域网 HTTP 明文，令牌勿外泄，重置即失效。

装机验收：我的 → MCP 服务器 → 开启（允许本地网络权限）→ 同局域网电脑用 MCP 客户端连设置页显示的 `http://<手机IP>:8765/mcp` 并带 Bearer 令牌 → `tools/list` 应见 5 个工具 → `search_movies` 试查一个番号。

## 卡片堆叠查看方式

所有影片列表新增「堆叠」查看方式，与现有网格并列切换，模式全局记忆（`avdb.movieList.displayMode`）。

- 覆盖：凡用共享 `MoviePosterGrid` 的列表——首页完整列表、排行、搜索、分类、演员作品、清单详情；收藏/关注/近期浏览走 `MovieGridView`，已切到同一组件，一并覆盖。首页横向栏位（HomePosterGrid）不切换。
- 形态：当前影片大封面卡居中（竖构图高清封面，复用现有封面链路），右侧碟片探出（纯 SwiftUI 绘制），下方 2 张后续卡错位+缩放+半透明堆叠；番号/标题/评分/日期/时长叠在卡面底部；计数「当前 / 总数 · 上下滑动翻找影片」。
- 操作：上下拖拽逐张翻（吸附动画、边界橡皮筋）；点卡或「查看详情」进详情；「打开列表」切回网格；滑近末尾自动加载下一页（复用现有分页入口），预取下一张高清封面。只渲染当前±邻近卡。
- 已知限制：堆叠模式无长按快捷操作（现有网格亦无长按收藏菜单，未新增假功能）；空/加载/失败态沿用各列表现有呈现。

装机验收：任一列表页顶部切「堆叠」→ 上下滑翻卡、计数变化 → 点卡进详情 → 滑到底自动加载下一页 → 「打开列表」回网格；换一个列表页模式保持。

## Build 362 修复：堆叠上下滑不动

根因：堆叠卡嵌在各列表外层纵向 ScrollView 内，361 用普通
`.gesture(DragGesture(minimumDistance: 12))`，纵向拖拽被滚动手势
截获，卡片不跟手、不翻页（用户装机实测）。

修复（MovieStackView.swift）：改 `.highPriorityGesture` 优先于父级
滚动；`.contentShape(Rectangle())` 整卡命中；DragGesture
minimumDistance 0 按下即跟手，点击并入同一手势判定（小位移+短时
进详情），去掉叠加的 onTapGesture；横向为主拖动不翻卡。卡外区域
仍可滚动页面，未锁外层 ScrollView。分页 onAppearLast 不变。

## Build 363 堆叠视觉重做

用户真机反馈：底部「打开列表 / 查看详情」双按钮不美观、右侧黑色
唱片不好看、参照图是上下堆叠能看到后面几张的部分框。

改动（MovieStackView.swift，362 手势修复保留）：删除底部双按钮与
碟片绘制，点卡进详情（小位移短按判定不变），回网格走顶部切换条；
后续卡在下方逐级露出明显部分框（错位 30/58pt、缩放 0.94/0.88、
逐级变暗），上一张上方露小边；拖拽时各层错位/缩放随进度插值，
松手吸附翻张。卡片放大至 288×412 利用省出空间；计数在堆叠下方
预留区，不再被卡压住。

## Build 364 编译修复（2026-12-15）

Build 363 CI 编译失败、无包：堆叠视觉重做时误把 `MovieStackView` 结构体头与属性声明并入 `MovieDisplayModeBar`，`movies/index/dragOffset/openMovie/onAppearLast/showRank` 全部 cannot find in scope，且点击判定用了不存在的 `DragGesture.Value.startTime`。364 恢复两个结构体完整声明，点击时长改自存 `@State dragStartTime`；363 视觉（无双按钮、无唱片、点卡进详情、下方后两张部分框、上方上一张小边）与 MCP/签名/网格不变。门禁 test-mcp364 增加结构体/属性声明与无 `value.startTime` 防回归契约。

## Build 365 起播优化（2026-12-16）

审计：115 起播串行等待在四处——`play()` 先等原文件直链再等 HLS 列表才起播；`findMatchedVideos` 多关键词变体逐个串行搜索；`chooseOfflineLink` JavDB 磁力与外部库串行；离线等待三探针串行+2 秒轮询。播放器侧 KSPlayer 默认 `isSecondOpen=false`、前向缓冲 3 秒（AVPlayer 路径已关 automaticallyWaitsToMinimizeStalling）。
优化：原文件/HLS 并行取流、原文件就绪立即起播（HLS 后台合并）；直链内存缓存 100 秒（不落盘）；搜索变体并行；磁力选择并行；离线探针并行+1 秒轮询；`isSecondOpen=true`+前向缓冲 1.5 秒。加起播三段打点（点播→直链→首帧，os_log subsystem com.xy0305.avdb category startup，只记时长）。杜比/字幕/续播/PiP 行为未动；真机耗时待打点日志验收。

## Build 366 编译修复（2026-12-16）

Build 365 CI 编译失败：`Pan115PlayerView.swift:638 capturing 'async let' variables is not supported`——HLS 并行取流用 `async let hlsTask`，后台合并的 `Task {}` 闭包里捕获了它。366 改为非结构化 `Task` 句柄（`let hlsTask = Task { ... }`，闭包内 `await hlsTask.value`），并行取流/原文件就绪立即起播/HLS 后台合并/直链缓存语义不变。全仓其余 async let 均同作用域 await、无捕获。门禁 test-mcp366 增加 async let 捕获禁用断言。

## Build 368 移除底栏 ONE（2026-12-17）

用户要求移除底栏「ONE」标签：`AppTab` 删除 `.one`（底栏剩首頁/排行/類別/演員/糖心/我的六栏，顺序不变），`ContentView` 删除 ONE 页挂载，默认选中仍为首頁。ONE 页面与协议代码（OneView/OneCore）保留——观看历史里的 ONE 条目仍经 `OneHistoryDestinations` 打开 ONE 详情。版本号跳过 367（已在 feat/stack-vinyl-366 分支出包）用 368，避免产物名冲突。门禁 test-mcp368 增加底栏无 ONE、其余 Tab 顺序不变断言；test-one308 同步更新为 368 口径。

## Build 369 VPS 封面缓存代理（2026-12-22）

高清封面源（DMM/MGS/DUGA/tenhow/Amazon 白名单域名）经 VPS 封面缓存代理 `163.47.40.207:8902/cover` 下载，VPS 磁盘缓存；`ImageLoader.download` 与 `DetailPosterResolver.downloadOne` 先试代理、失败回退直链，来源/质量/占位检查仍按原 URL。门禁 test-mcp369 增加白名单、8902/cover 与回退直链契约。

## Build 371 官方 1.9.46 同步（2026-12-22）

用户说已有 370 版本，本版跳过 370 用 371，避免产物名冲突。四项：①图片线路切换（国际 CDN 经 VPS cover-cache / 默认线路直连，网络设置 Picker，切换清缓存）+ 图片加载失败占位提示点按重试；②影评/影片分享卡片「使用原标题」开关（originTitle）；③多选批量删除全面覆盖最近浏览（补全选）、想看/看过、收藏演员/片商/系列/导演/番号、关注标签、下载队列，优先官方批量接口（batch_uncollection / batch_remove_reviews / batch_uncollect / batch_destroy / batch_remove_recent_viewed）失败逐个回退；④详情磁力全部/磁力/ED2K 类型筛选（持久化）+ 原排序菜单。门禁 test-mcp371 增加上述契约。批量接口字段名按官方命名习惯、未经登录态实证，装机验收。
