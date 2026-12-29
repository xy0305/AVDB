#!/usr/bin/env python3
"""Build 381: official JavDB 1.9.47 sync.

Static contracts only; behaviour verified on device. Endpoints/fields
are strings-evidenced from the official 1.9.47 IPA, not login-verified.
"""
from pathlib import Path
import plistlib
import re

r = Path(__file__).resolve().parents[1]

def read(p):
    return (r / p).read_text()

# --- version machinery pin (roll 380->381) ---
plist = plistlib.loads((r / 'AVDB/Resources/Info.plist').read_bytes())
pbx = read('AVDB.xcodeproj/project.pbxproj')
assert plist['CFBundleVersion'] == '383'
assert pbx.count('CURRENT_PROJECT_VERSION = 383;') == 2
assert pbx.count('Official1947Views.swift') == 6
wf = read('.github/workflows/home-hq298.yml')
assert 'Home HQ posters App 383' in wf
assert 'feat/official-1.9.47-381' in wf
assert 'scripts/package-lut383.py' in wf and 'AVDB-383-release' in wf
assert '  mcp-383:' in wf and wf.count('python3 scripts/test-mcp383.py') >= 2
assert 'python3 scripts/test-official381.py' in wf
pkg = read('scripts/package-lut383.py')
assert "=='383'" in pkg and 'AVDB-unsigned-1.0.2-383-startup.ipa' in pkg
assert 'serverVersion = "383"' in read('AVDB/Services/MCPServer.swift')

# --- TOP250 VR / LTX破解 ---
rankings = read('AVDB/Views/Rankings/RankingsView.swift')
assert '("vr", "VR")' in rankings and '("ltx", "LTX破解")' in rankings
assert 'filterBy: "ltx_magnets"' in rankings
sdk = read('AVDB/Services/JavDBSDK.swift')
assert 'query["filter_by"] = filterBy' in sdk
assert 'query["top_type"] = "vr"' in sdk

# --- 含LTX磁鏈 badge ---
movie = read('AVDB/Models/Movie.swift')
assert 'case ltxMagnets = "ltx_magnets"' in movie
assert 'return "含LTX磁鏈"' in movie
assert 'hasLTXMagnetBadge' in movie
assert 'status.contains("LTX") ? JAVDBPalette.ltxGold' in read('AVDB/Views/Components/JAVDBUI.swift')
assert 'status.contains("LTX") ? JAVDBPalette.ltxGold' in rankings

# --- magnet submissions ---
for needle in ('/api/v1/magnet_submissions', 'submitMagnet(', 'myMagnetSubmissions(',
               'withdrawMagnetSubmission(', '/withdraw'):
    assert needle in sdk, needle
views = read('AVDB/Views/User/Official1947Views.swift')
for needle in ('struct MagnetSubmitSheet', 'struct MyMagnetSubmissionsView',
               '我的磁鏈提交', '撤回不退當日額度', 'magnet-submit-confirm'):
    assert needle in views, needle
detail = read('AVDB/Views/Detail/MovieDetailView.swift')
assert 'MagnetSubmitSheet(movie: movie)' in detail
assert 'magnet-submit-entry' in detail
user = read('AVDB/Models/User.swift')
assert 'struct MagnetSubmission' in user and '待審核' in user

# --- crack requests ---
for needle in ('/api/v1/users/crack_requests', '/api/v1/users/batch_remove_crack_requests',
               '/api/v1/rankings/crack_requests', 'requestCrack(',
               'batchRemoveCrackRequests(', 'crackRequestRanking('):
    assert needle in sdk, needle
for needle in ('struct MyCrackRequestsView', 'struct CrackRequestButton',
               '想看破解版', '求LTX破解', '求破解榜', 'Top 60'):
    assert needle in views, needle
assert 'CrackRequestButton(movie: movie)' in detail
userview = read('AVDB/Views/User/UserView.swift')
assert 'MyMagnetSubmissionsView()' in userview
assert 'MyCrackRequestsView()' in userview
assert 'struct CrackRequestEntry' in user
assert 'crack_requests_count' in movie and 'movie_crack_request' in movie

# --- notifications red dot ---
assert '/api/v2/users/read_notifications' in sdk
library = read('AVDB/Views/User/LibraryFeaturesView.swift')
assert 'markAllRead()' in library and 'notifications-unread-badge' in userview

# --- review inline taps ---
detector = read('AVDB/Services/DownloadLinkDetector.swift')
assert 'static func spans(in text: String)' in detector
assert 'avdb-number://open?q=' in detail and 'avdb-link://open?q=' in detail
assert 'SearchView(initialKeyword: searchNumber ?? "")' in detail
assert '複製連結' in detail and '打開連結' in detail
search = read('AVDB/Views/Search/SearchView.swift')
assert 'init(initialKeyword: String = "")' in search

# --- quick search entries ---
grid = read('AVDB/Views/Components/MovieGridView.swift')
assert 'struct QuickSearchToolbar' in grid and '.quickSearchToolbar()' in grid
for p in ('AVDB/Views/ListsView.swift', 'AVDB/Views/User/UserCollectionsViews.swift',
          'AVDB/Views/User/UserView.swift'):
    assert read(p).count('.quickSearchToolbar()') >= 2, p
# detail already had its own search chrome before 381
assert 'chromeButton("magnifyingglass")' in detail

# --- no async let captured in a Task closure in changed files ---
for p in ('AVDB/Views/User/Official1947Views.swift', 'AVDB/Views/Detail/MovieDetailView.swift',
          'AVDB/Services/JavDBSDK.swift', 'AVDB/Views/Rankings/RankingsView.swift'):
    src = read(p)
    for name in re.findall(r'async let (\w+)', src):
        assert not re.search(r'Task \{[^}]*\b' + name + r'\b', src, re.S), (p, name)
    assert src.count('{') == src.count('}'), p

print('PASS official-1.9.47 build 381 contract')
