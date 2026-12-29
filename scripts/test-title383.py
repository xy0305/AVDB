#!/usr/bin/env python3
"""Build 384: inline nav titles fix large-title overlap on 求LTX破解.

Static contracts only; behaviour verified on device.
"""
from pathlib import Path
import plistlib

r = Path(__file__).resolve().parents[1]

def read(p):
    return (r / p).read_text()

# --- version machinery pin (roll 382->384) ---
plist = plistlib.loads((r / 'AVDB/Resources/Info.plist').read_bytes())
pbx = read('AVDB.xcodeproj/project.pbxproj')
assert plist['CFBundleVersion'] == '384'
assert pbx.count('CURRENT_PROJECT_VERSION = 384;') == 2
wf = read('.github/workflows/home-hq298.yml')
assert 'Home HQ posters App 384' in wf
assert 'feat/crack-tabs-fixed-384' in wf
assert 'scripts/package-lut384.py' in wf and 'AVDB-384-release' in wf
assert '  mcp-384:' in wf and wf.count('python3 scripts/test-mcp384.py') >= 2
assert 'python3 scripts/test-title383.py' in wf
pkg = read('scripts/package-lut384.py')
assert "=='384'" in pkg and 'AVDB-unsigned-1.0.2-384-startup.ipa' in pkg
assert 'serverVersion = "384"' in read('AVDB/Services/MCPServer.swift')

# --- inline titles on both Official1947 list pages ---
view = read('AVDB/Views/User/Official1947Views.swift')
assert '.navigationTitle("求LTX破解")\n        .navigationBarTitleDisplayMode(.inline)' in view
assert '.navigationTitle("我的磁鏈提交")\n        .navigationBarTitleDisplayMode(.inline)' in view

print('test-title383 PASS')
