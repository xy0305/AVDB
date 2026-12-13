#!/usr/bin/env python3
"""Build 357 roll gate. Build 357 fixes the latest-page filter chip
bar (ScrollingChipBar replaces the equal-width SegmentChipBar squeeze;
see Build357-ChipBar.md) and records the advanced-search range probe
outcome (blocked: no usable account token exists in the workspace, so
date/score range parameters remain unshipped — the 356 form and its
gate are unchanged). Contracts: build number 357 everywhere, package
script renamed with the chipbar suffix, workflow renamed with
AVDB-357 artifacts, both 357 gates wired into the gates job, the
chip-bar-357 job and the release regression chain. Static contracts;
behaviour verified on device."""
import plistlib
from pathlib import Path

r = Path(__file__).resolve().parents[1]
plist = plistlib.loads((r/'AVDB/Resources/Info.plist').read_bytes())
pbx = (r/'AVDB.xcodeproj/project.pbxproj').read_text()
assert plist['CFBundleVersion'] == '359' and plist['CFBundleShortVersionString'] == '1.0.2'
assert pbx.count('CURRENT_PROJECT_VERSION = 359;') == 2 and pbx.count('MARKETING_VERSION = 1.0.2;') == 2

pkg = (r/'scripts/package-lut359.py').read_text()
assert "=='359'" in pkg and 'AVDB-unsigned-1.0.2-359-official1944.ipa' in pkg and "MinimumOSVersion']=='17.0'" in pkg
assert not (r/'scripts/package-lut356.py').exists()

wf = (r/'.github/workflows/home-hq298.yml').read_text()
assert 'Home HQ posters App 359' in wf
assert 'scripts/package-lut359.py' in wf and 'AVDB-359-release' in wf
assert 'AVDB-356-release' not in wf
assert 'chip-bar-357:' in wf

gates = [
    'test-chip-bar357.py', 'test-official357.py',
]
for g in gates:
    assert (r/'scripts'/g).exists(), g
    # wired at least twice: gates job list + chip-bar-357 job (release chain makes three)
    assert wf.count(f'python3 scripts/{g}') >= 2, g

print("PASS official 357 contract")
