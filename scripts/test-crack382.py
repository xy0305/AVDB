#!/usr/bin/env python3
"""Build 382: 求LTX破解 page per official 1.9.47 screenshot.

Static contracts only; behaviour verified on device.
"""
from pathlib import Path
import plistlib

r = Path(__file__).resolve().parents[1]

def read(p):
    return (r / p).read_text()

# --- version machinery pin (roll 381->382) ---
plist = plistlib.loads((r / 'AVDB/Resources/Info.plist').read_bytes())
pbx = read('AVDB.xcodeproj/project.pbxproj')
assert plist['CFBundleVersion'] == '386'
assert pbx.count('CURRENT_PROJECT_VERSION = 386;') == 2
wf = read('.github/workflows/home-hq298.yml')
assert 'Home HQ posters App 386' in wf
assert 'feat/crack-requests-tabs-382' in wf
assert 'scripts/package-lut386.py' in wf and 'AVDB-386-release' in wf
assert '  mcp-386:' in wf and wf.count('python3 scripts/test-mcp386.py') >= 2
assert 'python3 scripts/test-crack382.py' in wf
pkg = read('scripts/package-lut386.py')
assert "=='386'" in pkg and 'AVDB-unsigned-1.0.2-386-startup.ipa' in pkg
assert 'serverVersion = "386"' in read('AVDB/Services/MCPServer.swift')

# --- VIP banner (official copy, hidden for VIP) ---
view = read('AVDB/Views/User/Official1947Views.swift')
assert '不想天天手動回來翻進度？' in view
assert '開通 VIP 開啟站內紅點提醒，出 LTX 破解磁鏈或支援線上播放第一時間通知你。' in view
assert '開通 VIP 開啟提醒' in view
assert 'appState.currentUser?.isVip != true' in view
assert 'PlansView()' in view

# --- status tabs with local counts ---
for title in ('全部', '破解可播', '已有破解磁鏈', '等待中'):
    assert title in view, title
assert 'crack-requests-status-' in view
assert 'movie.isLTXCrack && movie.isPlayableOnline' in view
assert 'movie.hasLTXMagnetBadge' in view

# --- official empty state ---
assert '暫無求破解影片記錄' in view
assert 'crack-requests-empty' in view

# --- ranking entry retained (nav bar), cancel + detail retained ---
assert 'crack-requests-ranking-toggle' in view
assert '求破解榜' in view
assert 'batchRemoveCrackRequests' in view
assert 'MovieDetailView(movieID: movie.id)' in view

# --- playable definition shared with playBadge ---
movie = read('AVDB/Models/Movie.swift')
assert 'public var isPlayableOnline: Bool' in movie
assert 'let playable = isPlayableOnline' in movie

print('test-crack382 PASS')
