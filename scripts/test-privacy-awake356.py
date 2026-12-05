#!/usr/bin/env python3
"""Build 356 (official 1.9.39 parity): privacy shield + screen-awake.
Contracts: AVDBApp covers the whole scene with PrivacyShieldView whenever
scenePhase != .active (the app-switcher snapshot is taken while inactive),
and ScreenAwakeSettings persists the 「螢幕常亮」 preference and drives
UIApplication.isIdleTimerDisabled, applied at launch and on toggle.
Static source contracts on Linux; behaviour verified on device."""
from pathlib import Path

r = Path(__file__).resolve().parents[1]

app = (r/'AVDB/AVDBApp.swift').read_text()
assert 'if scenePhase != .active' in app
assert 'PrivacyShieldView()' in app
assert 'struct PrivacyShieldView: View' in app
assert '.ultraThinMaterial' in app
assert 'ScreenAwakeSettings.shared.apply()' in app

stores = (r/'AVDB/Services/FeatureStores.swift').read_text()
assert 'final class ScreenAwakeSettings: ObservableObject' in stores
assert 'UIApplication.shared.isIdleTimerDisabled = enabled' in stores
assert '"avdb.settings.screenAwake"' in stores

user = (r/'AVDB/Views/User/UserView.swift').read_text()
assert 'PlaybackDisplaySettingsSection()' in user
assert 'struct PlaybackDisplaySettingsSection: View' in user
assert 'Toggle("螢幕常亮", isOn: $screenAwake.enabled)' in user
assert 'screen-awake-setting' in user

import plistlib
_pl = plistlib.loads((r/'AVDB/Resources/Info.plist').read_bytes())
_pbx = (r/'AVDB.xcodeproj/project.pbxproj').read_text()
assert _pl['CFBundleVersion'] == '357' and _pl['CFBundleShortVersionString'] == '1.0.2'
assert _pbx.count('CURRENT_PROJECT_VERSION = 357;') == 2 and _pbx.count('MARKETING_VERSION = 1.0.2;') == 2

print("PASS privacy-awake 356 contract")
