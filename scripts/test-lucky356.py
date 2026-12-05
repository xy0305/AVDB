#!/usr/bin/env python3
"""Build 356 (official 1.9.39 parity): 「手氣不錯」 home quick action.
Contracts: the home quick-action row gains a 手氣不錯 entry wired to a
navigation destination; LuckyMoviesView draws a random group of nine
from the existing recommend + latest pools and reshuffles on demand —
no new endpoint. Static source contracts on Linux; behaviour verified
on device."""
from pathlib import Path

r = Path(__file__).resolve().parents[1]

home = (r/'AVDB/Views/Home/HomeView.swift').read_text()
assert '@State private var goLucky = false' in home
assert 'quickAction("手氣不錯", "dice.fill", m) { goLucky = true }' in home
assert '.navigationDestination(isPresented: $goLucky)' in home
assert 'LuckyMoviesView()' in home
assert 'goLucky' in home.split('private var atRoot')[1].split('}')[0]

draw = (r/'AVDB/Views/Home/DailyDrawView.swift').read_text()
assert 'struct LuckyMoviesView: View' in draw
assert 'final class LuckyMoviesViewModel: ObservableObject' in draw
assert 'JavDBSDK.shared.recommendMovies(page: round)' in draw
assert 'JavDBSDK.shared.latestMovies(page: round, limit: 24)' in draw
assert 'pool.shuffled().prefix(9)' in draw
assert 'Label("換一組", systemImage: "dice.fill")' in draw

import plistlib
_pl = plistlib.loads((r/'AVDB/Resources/Info.plist').read_bytes())
_pbx = (r/'AVDB.xcodeproj/project.pbxproj').read_text()
assert _pl['CFBundleVersion'] == '356' and _pl['CFBundleShortVersionString'] == '1.0.2'
assert _pbx.count('CURRENT_PROJECT_VERSION = 356;') == 2 and _pbx.count('MARKETING_VERSION = 1.0.2;') == 2

print("PASS lucky 356 contract")
