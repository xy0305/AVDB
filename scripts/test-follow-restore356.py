#!/usr/bin/env python3
"""Build 356 (official 1.9.39 parity): one-tap restore of common
following tags. Contracts: FollowingTagsView offers the restore in the
empty state and as a list section when presets are missing; presets use
the app's proven filter_by protocol values and are re-followed through
the existing single-create endpoint (JavDBSDK.followTag). Static source
contracts on Linux; behaviour verified on device."""
from pathlib import Path

r = Path(__file__).resolve().parents[1]
view = (r/'AVDB/Views/User/FollowingTagsView.swift').read_text()

assert 'enum CommonFollowingTag' in view
assert '("有碼", "0:t:m::::")' in view
assert '("無碼", "1:t:m::::")' in view
assert '("歐美", "2:t:m::::")' in view
assert '("巨乳", "0:t::17::")' in view
assert 'static func missingPresets(in tags: [FollowingTag])' in view
assert 'JavDBSDK.shared.followTag(name: preset.name, value: preset.value)' in view
assert 'Label("一鍵加回常用標籤", systemImage: "arrow.counterclockwise")' in view
assert 'following-tags-restore-common' in view

import plistlib
_pl = plistlib.loads((r/'AVDB/Resources/Info.plist').read_bytes())
_pbx = (r/'AVDB.xcodeproj/project.pbxproj').read_text()
assert _pl['CFBundleVersion'] == '356' and _pl['CFBundleShortVersionString'] == '1.0.2'
assert _pbx.count('CURRENT_PROJECT_VERSION = 356;') == 2 and _pbx.count('MARKETING_VERSION = 1.0.2;') == 2

print("PASS follow-restore 356 contract")
