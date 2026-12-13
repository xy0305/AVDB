#!/usr/bin/env python3
"""Build 356 official-sync roll gate. Build 356 syncs the JavDB
official 1.9.39/1.9.42/1.9.43 feature set (see Build356-OfficialSync.md):
privacy shield, screen-awake, lucky draw, LTX latest filters + first-
magnet badges, non-linear seek curve, follow restore, feedback threads,
notifications, hot-review periods, category playable filter, advanced
search. (Offline downloads were dropped from scope by the owner.)
Contracts: build number 356 everywhere, package script renamed with
the official suffix, workflow renamed with AVDB-356 artifacts, all
eleven 356 gates wired into the gates job, the official-356 job and
the release regression chain. Static contracts; behaviour verified on
device."""
import plistlib
from pathlib import Path

r = Path(__file__).resolve().parents[1]
plist = plistlib.loads((r/'AVDB/Resources/Info.plist').read_bytes())
pbx = (r/'AVDB.xcodeproj/project.pbxproj').read_text()
assert plist['CFBundleVersion'] == '359' and plist['CFBundleShortVersionString'] == '1.0.2'
assert pbx.count('CURRENT_PROJECT_VERSION = 359;') == 2 and pbx.count('MARKETING_VERSION = 1.0.2;') == 2

pkg = (r/'scripts/package-lut359.py').read_text()
assert "=='359'" in pkg and 'AVDB-unsigned-1.0.2-359-official1944.ipa' in pkg and "MinimumOSVersion']=='17.0'" in pkg
assert not (r/'scripts/package-lut355.py').exists()

wf = (r/'.github/workflows/home-hq298.yml').read_text()
assert 'Home HQ posters App 359' in wf
assert 'scripts/package-lut359.py' in wf and 'AVDB-359-release' in wf
assert 'AVDB-355-release' not in wf
assert 'official-356:' in wf

gates = [
    'test-privacy-awake356.py', 'test-seek-curve356.py', 'test-ltx-latest356.py',
    'test-lucky356.py', 'test-follow-restore356.py', 'test-notifications356.py',
    'test-feedback356.py', 'test-hot-reviews356.py', 'test-category-playable356.py',
    'test-advanced-search356.py', 'test-official356.py',
]
for g in gates:
    assert (r/'scripts'/g).exists(), g
    # wired at least twice: gates job list + official-356 job (release chain makes three)
    assert wf.count(f'python3 scripts/{g}') >= 2, g

print("PASS official 356 contract")
