#!/usr/bin/env python3
"""Build 371 gate (368 contracts + VPS cover-cache proxy): MCP server + card-stack list mode.

MCP: AVDB is a read-only MCP server over Streamable HTTP (POST /mcp,
JSON-RPC 2.0: initialize/ping/tools/list/tools/call), NWListener
transport, OFF by default, foreground-only, Bearer token in Keychain,
tools search_movies/get_movie_detail/list_favorites/latest_movies/
rankings, magnet links never returned (count only).
Stack: 网格/堆叠 toggle on the shared MoviePosterGrid (all lists),
global mode memory, drag-to-flip stack (364: no bottom buttons, no disc, layered partial frames), paging
via the existing onAppearLast hook. Static contracts only; behaviour
verified on device."""
from pathlib import Path
import plistlib

r = Path(__file__).resolve().parents[1]
plist = plistlib.loads((r / 'AVDB/Resources/Info.plist').read_bytes())
pbx = (r / 'AVDB.xcodeproj/project.pbxproj').read_text()
assert plist['CFBundleVersion'] == '371' and plist['CFBundleShortVersionString'] == '1.0.2'
assert 'NSLocalNetworkUsageDescription' in plist
assert pbx.count('CURRENT_PROJECT_VERSION = 371;') == 2
for name in ('MCPServer.swift', 'MCPSettingsView.swift', 'MovieStackView.swift'):
    assert pbx.count(name) == 6, name  # build file(2) + ref(2) + group + sources

wf = (r / '.github/workflows/home-hq298.yml').read_text()
assert 'Home HQ posters App 371' in wf
assert 'scripts/package-lut371.py' in wf and 'AVDB-371-release' in wf
assert '  mcp-371:' in wf and wf.count('python3 scripts/test-mcp371.py') >= 2
pkg = (r / 'scripts/package-lut371.py').read_text()
assert "=='371'" in pkg and 'AVDB-unsigned-1.0.2-371-startup.ipa' in pkg

# --- MCP server contracts ---
server = (r / 'AVDB/Services/MCPServer.swift').read_text()
for needle in ('NWListener', '"/mcp"', '"/health"', 'initialize', 'tools/list',
               'tools/call', 'ping', 'protocolVersion', '2025-03-26',
               'Authorization', 'Bearer', '401', 'kSecClassGenericPassword',
               'SecRandomCopyBytes', 'defaultPort = 8765'):
    assert needle in server, needle
for tool in ('search_movies', 'get_movie_detail', 'list_favorites',
             'latest_movies', 'rankings'):
    assert f'"{tool}"' in server, tool
assert 'inputSchema' in server and 'readOnlyHint' in server
# Read-only: no write paths, no magnet link exposure.
for banned in ('movieMagnets(', 'listMovieAction', 'setMovieReview',
               'Pan115', 'magnetURL', '"magnet":'):
    assert banned not in server, banned
assert 'magnets_count' in server
# Default off + foreground lifecycle.
assert 'avdb.mcp.enabled' in server
app = (r / 'AVDB/AVDBApp.swift').read_text()
assert 'MCPServerStore.shared.resumeIfEnabled()' in app
assert 'MCPServerStore.shared.suspendForBackground()' in app
user = (r / 'AVDB/Views/User/UserView.swift').read_text()
assert 'MCPSettingsView()' in user and 'mcp-settings-entry' in user
settings = (r / 'AVDB/Views/User/MCPSettingsView.swift').read_text()
for needle in ('启用 MCP 服务器', '重置令牌', 'endpointDescription', 'mcpServers'):
    assert needle in settings, needle

# --- Card-stack contracts ---
stack = (r / 'AVDB/Views/Components/MovieStackView.swift').read_text()
for needle in ('MovieListDisplayMode', 'avdb.movieList.displayMode',
               'MovieDisplayModeBar', '上下滑动翻找影片',
               'DragGesture', 'onAppearLast',
               'MoviePosterImage', 'navigationDestination(item: $openMovie)',
               # Build 362: drag must beat the ancestor ScrollView.
               '.highPriorityGesture(dragGesture)', '.contentShape(Rectangle())',
               'DragGesture(minimumDistance: 0)',
               # Build 364: layered partial frames + drag interpolation.
               'layerOffsets: [CGFloat] = [0, 30, 58]',
               'layerScales: [CGFloat] = [1, 0.94, 0.88]',
               'upProgress', 'downProgress', '点击进入详情'):
    assert needle in stack, needle
# Build 364: bottom buttons and disc decoration removed (user feedback).
for banned in ('打开列表', '查看详情', 'discView', 'onOpenList',
               'movie-stack-open-list', 'movie-stack-open-detail'):
    assert banned not in stack, banned
assert '.gesture(dragGesture)' not in stack  # 361 bug: ScrollView wins
assert '.onTapGesture { openMovie = current }' not in stack
ui = (r / 'AVDB/Views/Components/JAVDBUI.swift').read_text()
grid = ui.split('struct MoviePosterGrid: View', 1)[1].split('private struct PosterGridWidthKey', 1)[0]
assert 'MovieDisplayModeBar(mode: displayMode)' in grid
assert 'MovieStackView(movies: movies' in grid
assert 'LazyVGrid(columns: columns, spacing: 16)' in grid  # grid mode intact
movie_grid = (r / 'AVDB/Views/Components/MovieGridView.swift').read_text()
assert 'MoviePosterGrid(movies: viewModel.movies' in movie_grid

doc = (r / 'Build361-MCP.md').read_text()
for needle in ('MCP', '堆叠', '只读', 'Bearer', '371'):
    assert needle in doc, needle

# Build 364 compile-fix contracts: 363 merged MovieStackView's header into
# MovieDisplayModeBar, losing all property declarations (CI release failed).
for needle in ('struct MovieDisplayModeBar: View', '@Binding var mode: MovieListDisplayMode',
               'struct MovieStackView: View', 'let movies: [Movie]',
               'var showRank: Bool = false', 'var onAppearLast: ((Movie) -> Void)? = nil',
               '@State private var index = 0', '@State private var dragOffset: CGFloat = 0',
               '@State private var openMovie: Movie?', '@State private var dragStartTime: Date?',
               'private var current: Movie?'):
    assert needle in stack, needle
assert 'value.startTime' not in stack  # DragGesture.Value has no startTime
assert stack.count('{') == stack.count('}')

# Build 365 startup contracts: parallel stream lookup, second-open, timing log.
# Build 366: HLS lookup is an unstructured Task handle, never an async let
# captured by the background-merge closure (365 CI: capturing 'async let'
# variables is not supported).
pan115 = (r / 'AVDB/Views/Player/Pan115PlayerView.swift').read_text()
for needle in ('PlaybackStartupLog', 'let hlsTask = Task {', 'await hlsTask.value', 'originalCache',
               'async let magnetsTask', 'async let videosTask'):
    assert needle in pan115, needle
assert 'async let hlsTask' not in pan115
assert 'await hlsTask ??' not in pan115
# No async let variable may be referenced inside a Task { } closure.
import re as _re
_async_names = _re.findall(r'async let (\w+)', pan115)
for _name in _async_names:
    for _m in _re.finditer(r'Task \{[^}]*\b' + _name + r'\b', pan115, _re.S):
        raise AssertionError(f'async let {_name} captured in Task closure')
client = (r / 'AVDB/Services/Pan115Client.swift').read_text()
assert 'withTaskGroup' in client
player = (r / 'AVDB/Views/Player/PlayerView.swift').read_text()
assert 'o.isSecondOpen = true' in player
assert 'o.preferredForwardBufferDuration = 1.5' in player
assert 'PlaybackStartupLog.firstFrame()' in player

# Build 368: ONE bottom tab removed; other tabs keep order; ONE page code
# retained for playback-history destinations.
chrome = (r / 'AVDB/Views/TabBarChrome.swift').read_text()
assert 'case home, rankings, categories, actors, tangxin, me' in chrome
assert '"ONE"' not in chrome and 'case .one' not in chrome
for title in ('首頁','排行','類別','演員','糖心','我的'):
    assert f'return "{title}"' in chrome, title
content = (r / 'AVDB/Views/ContentView.swift').read_text()
assert 'OneRootView()' not in content
assert 'selectedTab: AppTab = .home' in content

# Build 371: VPS cover-cache proxy for whitelisted HD cover hosts.
loader = (r / 'AVDB/Services/ImageLoader.swift').read_text()
assert 'public enum CoverCacheProxy' in loader
for host in ('awsimgsrc.dmm.co.jp', 'pics.dmm.co.jp', 'image.mgstage.com',
             'pic.duga.jp', 'www.tenhow.net', 'm.media-amazon.com',
             'images-na.ssl-images-amazon.com'):
    assert host in loader, host
assert 'components.port = 8902' in loader and 'components.path = "/cover"' in loader
assert '163.47.40.207' in loader
# Automatic line switch: selected line first, other line on failure,
# each attempt validated (network / non-image / placeholder all fall over).
assert 'forceOfficialLine: true' in loader
assert 'transportURLs(for: url)' in loader
assert '[proxied, url] : [url, proxied]' in loader
# Default official HD poster first, JavDB cover line as automatic fallback.
assert 'isOfficialCover' in loader and 'isJavDBCover' in loader
assert 'return official + others + javdb' in loader
detail = (r / 'AVDB/Services/DetailPosterResolver.swift').read_text()
assert 'CoverCacheProxy.proxiedURL(for: url, forceOfficialLine: true)' in detail

# Build 371: official 1.9.46 parity (370 skipped, already exists per user).
assert 'public enum ImageLine' in loader and 'avdb.imageLine' in loader
assert 'ImageLine.current == .internationalCDN' in loader
assert '圖片加載失敗' in loader and '點按重試' in loader
assert '图片线路' in user and 'image-line-setting' in user
share = (r / 'AVDB/Views/Components/ShareCardView.swift').read_text()
assert 'useOriginalTitle' in share and 'originTitle' in share
assert 'share_card_use_original_title' in share and '使用原标题' in share
detail_view = (r / 'AVDB/Views/Detail/MovieDetailView.swift').read_text()
assert 'MagnetTypeFilter' in detail_view and 'avdb.magnetTypeFilter' in detail_view
assert 'magnet-type-filter' in detail_view and 'isED2K' in detail_view
sdk = (r / 'AVDB/Services/JavDBSDK.swift').read_text()
for ep in ('/api/v1/actors/batch_uncollection', '/api/v1/users/batch_remove_reviews',
           '/api/v1/users/batch_uncollect', '/api/v1/following_tags/batch_destroy',
           '/api/v1/users/batch_remove_recent_viewed'):
    assert ep in sdk, ep
tags_view = (r / 'AVDB/Views/User/FollowingTagsView.swift').read_text()
assert 'batchRemoveReviews' in tags_view and 'batchDeleteTags' in tags_view
assert 'batchUncollectActors' in user and 'batchUncollect(type:' in user
library = (r / 'AVDB/Views/User/LibraryFeaturesView.swift').read_text()
assert 'selectableQueueRow' in library

print('PASS mcp+stack+startup+one-tab-removal+cover-cache+official1946 371 contract')
