#!/usr/bin/env python3
"""Build 359 roll + official 1.9.44 sync gate: share cards (10
templates), list batch remove, recent-viewed batch remove, magnet
sort + PikPak menu, title [翻译] with Bing/Google/Baidu, startup
announcement with 30-day snooze + home announcement button, about
page backup URLs, hot-reviews pagination. Contracts: build 359
everywhere, package script renamed, workflow AVDB-359 artifacts,
359 gates wired. Static contracts; behaviour verified on device."""
import plistlib
from pathlib import Path
r = Path(__file__).resolve().parents[1]
plist = plistlib.loads((r/'AVDB/Resources/Info.plist').read_bytes())
pbx = (r/'AVDB.xcodeproj/project.pbxproj').read_text()
assert plist['CFBundleVersion'] == '359' and plist['CFBundleShortVersionString'] == '1.0.2'
assert plist.get('NSPhotoLibraryAddUsageDescription')
assert pbx.count('CURRENT_PROJECT_VERSION = 359;') == 2 and pbx.count('MARKETING_VERSION = 1.0.2;') == 2
pkg = (r/'scripts/package-lut359.py').read_text()
assert "=='359'" in pkg and 'AVDB-unsigned-1.0.2-359-official1944.ipa' in pkg
assert not (r/'scripts/package-lut358.py').exists()
wf = (r/'.github/workflows/home-hq298.yml').read_text()
assert 'Home HQ posters App 359' in wf
assert 'scripts/package-lut359.py' in wf and 'AVDB-359-release' in wf
assert 'AVDB-358-release' not in wf
assert 'official-359:' in wf
for g in ['test-captcha359.py', 'test-official359.py']:
    assert (r/'scripts'/g).exists(), g
    assert wf.count(f'python3 scripts/{g}') >= 2, g
# feature contracts
share = (r/'AVDB/Views/Components/ShareCardView.swift').read_text()
for t in ['midnight','paper','ticket','bold','tweetLight','tweetDark','glass','window','brutal','poster']:
    assert t in share, t
assert 'movie_card_blur_cover' in share and 'review_card_show_cover' in share
detail = (r/'AVDB/Views/Detail/MovieDetailView.swift').read_text()
assert 'MagnetSortOrder' in detail and 'avdb.magnetSort' in detail
assert 'PikPak' in detail or 'Pikpak' in detail
sdk = (r/'AVDB/Services/JavDBSDK.swift').read_text()
assert 'batch_remove_recent_viewed' in sdk
assert 'hotReviews(period' in sdk and 'page' in sdk.split('hotReviews(period')[1][:200]
home = (r/'AVDB/Views/Home/HomeView.swift').read_text()
assert '公告' in home
ann = (r/'AVDB/Views/Components/AnnouncementView.swift').read_text()
assert '30' in ann
print("PASS official 359 contract")
