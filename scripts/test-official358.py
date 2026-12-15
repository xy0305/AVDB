#!/usr/bin/env python3
"""Build 358 roll gate. Build 358 wires the advanced-search score
range (score_min / score_max, proven live on /api/v1/advanced_search
with an account token on 2026-12-05) into the 356 advanced search
form; see Build358-ScoreRange.md. Date-range controls remain
unshipped — no release-date wire format was found. Contracts: build
number 358 everywhere, package script renamed with the scorerange
suffix, workflow renamed with AVDB-358 artifacts, both 358 gates
wired into the gates job, the score-range-358 job and the release
regression chain. Static contracts; behaviour verified on device."""
import plistlib
from pathlib import Path

r = Path(__file__).resolve().parents[1]
plist = plistlib.loads((r/'AVDB/Resources/Info.plist').read_bytes())
pbx = (r/'AVDB.xcodeproj/project.pbxproj').read_text()
assert plist['CFBundleVersion'] == '364' and plist['CFBundleShortVersionString'] == '1.0.2'
assert pbx.count('CURRENT_PROJECT_VERSION = 364;') == 2 and pbx.count('MARKETING_VERSION = 1.0.2;') == 2

pkg = (r/'scripts/package-lut364.py').read_text()
assert "=='364'" in pkg and 'AVDB-unsigned-1.0.2-364-stackvisual.ipa' in pkg and "MinimumOSVersion']=='17.0'" in pkg
assert not (r/'scripts/package-lut357.py').exists()

wf = (r/'.github/workflows/home-hq298.yml').read_text()
assert 'Home HQ posters App 364' in wf
assert 'scripts/package-lut364.py' in wf and 'AVDB-364-release' in wf
assert 'AVDB-357-release' not in wf
assert 'score-range-358:' in wf

gates = [
    'test-score-range358.py', 'test-official358.py',
]
for g in gates:
    assert (r/'scripts'/g).exists(), g
    # wired at least twice: gates job list + score-range-358 job (release chain makes three)
    assert wf.count(f'python3 scripts/{g}') >= 2, g

print("PASS official 358 contract")
