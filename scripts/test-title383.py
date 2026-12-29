#!/usr/bin/env python3
"""Build 383: inline nav titles fix large-title overlap on 求LTX破解.

Static contracts only; behaviour verified on device.
"""
from pathlib import Path
import plistlib

r = Path(__file__).resolve().parents[1]

def read(p):
    return (r / p).read_text()

# --- version machinery pin (roll 382->383) ---
plist = plistlib.loads((r / 'AVDB/Resources/Info.plist').read_bytes())
pbx = read('AVDB.xcodeproj/project.pbxproj')
assert plist['CFBundleVersion'] == '383'
assert pbx.count('CURRENT_PROJECT_VERSION = 383;') == 2
wf = read('.github/workflows/home-hq298.yml')
assert 'Home HQ posters App 383' in wf
assert 'feat/crack-title-inline-383' in wf
assert 'scripts/package-lut383.py' in wf and 'AVDB-383-release' in wf
assert '  mcp-383:' in wf and wf.count('python3 scripts/test-mcp383.py') >= 2
assert 'python3 scripts/test-title383.py' in wf
pkg = read('scripts/package-lut383.py')
assert "=='383'" in pkg and 'AVDB-unsigned-1.0.2-383-startup.ipa' in pkg
assert 'serverVersion = "383"' in read('AVDB/Services/MCPServer.swift')

# --- inline titles on both Official1947 list pages ---
view = read('AVDB/Views/User/Official1947Views.swift')
assert '.navigationTitle("求LTX破解")\n        .navigationBarTitleDisplayMode(.inline)' in view
assert '.navigationTitle("我的磁鏈提交")\n        .navigationBarTitleDisplayMode(.inline)' in view

print('test-title383 PASS')
