#!/usr/bin/env python3
"""Build 356 (official 1.9.43 parity): category 「可播放（破解）」.
Probe record 2026-12-05: /api/v1/movies/tags is login-gated and auth
runs before parameter validation (baseline and can_play-segment
filters alike return JWTVerificationError anonymously), so no server
slot can be confirmed without an account. Contracts: the categories
filter panel gains a fixed playable toggle; the view model composes
the filter client-side from the payload's proven can_play field,
walking up to four server pages per UI page; the toggle appears in
the active-filter summary. Static source contracts on Linux;
behaviour verified on device."""
from pathlib import Path

r = Path(__file__).resolve().parents[1]
cat = (r/'AVDB/Views/Categories/CategoriesView.swift').read_text()

assert '@Published var playableOnly = false' in cat
assert 'func setPlayableOnly(_ on: Bool)' in cat
assert 'batch.filter { $0.canPlay == true }' in cat
assert 'walked < 4' in cat
assert 'if playableOnly { parts.insert("可播放", at: 0) }' in cat
assert 'category-filter-playable' in cat
assert 'Text("可播放（破解）")' in cat
assert 'vm.setPlayableOnly(!vm.playableOnly)' in cat

import plistlib
_pl = plistlib.loads((r/'AVDB/Resources/Info.plist').read_bytes())
_pbx = (r/'AVDB.xcodeproj/project.pbxproj').read_text()
assert _pl['CFBundleVersion'] == '356' and _pl['CFBundleShortVersionString'] == '1.0.2'
assert _pbx.count('CURRENT_PROJECT_VERSION = 356;') == 2 and _pbx.count('MARKETING_VERSION = 1.0.2;') == 2

print("PASS category-playable 356 contract")
