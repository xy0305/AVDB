#!/usr/bin/env python3
"""Build 357: latest-page filter chip bar layout. The Build 356 LTX
filters brought the latest list to six chips; CapsuleChipBar's >4
branch (SegmentChipBar) divided the row into equal flexible cells
inside one glass capsule, and next to the sort menu each cell was
~38pt wide, so long titles (LTX可播放) wrapped character-by-character
into vertical stacks (owner screenshot 2026-12-05). Build 357 routes
>4 tabs to ScrollingChipBar: a single-line horizontally scrolling
chip row, content-sized chips that never wrap, uniform height and
padding, no wrapper capsule, selected chip a solid accent capsule
matching the UnderlineTabBar blue above it. Behaviour is unchanged:
the six LatestListFilter cases, titles and server mappings are
pinned below. Callers with <=4 tabs keep the segmented control.
Static source contracts on Linux; behaviour verified on device."""
from pathlib import Path

r = Path(__file__).resolve().parents[1]

ui = (r/'AVDB/Views/Components/JAVDBUI.swift').read_text()
assert 'struct ScrollingChipBar<Tab: Hashable>: View' in ui
assert 'ScrollingChipBar(tabs: tabs, selection: $selection)' in ui
# The equal-width squeeze is gone entirely.
assert 'struct SegmentChipBar' not in ui
# <=4 tabs keep the segmented control.
assert 'SegmentedControlBar(tabs: tabs, selection: $selection)' in ui

bar = ui.split('struct ScrollingChipBar')[1].split('private struct SegmentedControlBar')[0]
assert 'ScrollView(.horizontal, showsIndicators: false)' in bar
assert '.lineLimit(1)' in bar
assert '.fixedSize(horizontal: true, vertical: false)' in bar
assert '.padding(.horizontal, 14)' in bar
assert '.padding(.vertical, 7)' in bar
assert 'selection == tab ? Color.accentColor : Color(.secondarySystemFill)' in bar
assert 'selection == tab ? Color.white : Color.primary' in bar
# No wrapper capsule / glass container around the row.
assert 'liquidGlass()' not in bar
assert 'frame(maxWidth: .infinity)' not in bar

cat = (r/'AVDB/Views/Categories/CategoriesView.swift').read_text()
assert 'CapsuleChipBar(\n                tabs: LatestListFilter.allCases.map { ($0, $0.title) },' in cat
# Six options, titles and server values unchanged.
for raw, title in [('', '全部'), ('magnets', '含磁鏈'), ('can_play', '可播放'),
                   ('subtitle', '字幕'), ('ltx_magnets', 'LTX磁鏈'), ('ltx_playable', 'LTX可播放')]:
    assert f'return "{title}"' in cat
assert 'case magnets = "magnets"' in cat
assert 'case playable = "can_play"' in cat
assert 'case subtitle = "subtitle"' in cat
assert 'case ltxMagnets = "ltx_magnets"' in cat
assert 'case ltxPlayable = "ltx_playable"' in cat
assert 'case .ltxPlayable: return "can_play"' in cat  # serverFilterBy unchanged

import plistlib
_pl = plistlib.loads((r/'AVDB/Resources/Info.plist').read_bytes())
_pbx = (r/'AVDB.xcodeproj/project.pbxproj').read_text()
assert _pl['CFBundleVersion'] == '358' and _pl['CFBundleShortVersionString'] == '1.0.2'
assert _pbx.count('CURRENT_PROJECT_VERSION = 358;') == 2 and _pbx.count('MARKETING_VERSION = 1.0.2;') == 2

print("PASS chip-bar 357 contract")
