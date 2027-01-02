#!/usr/bin/env python3
"""Build 386: chrome stays visible through seek.

Static contracts only; drag/seek chrome behaviour verified on device.
Acceptance: from drag start until 5 s after the seek lands, the whole
chromeOverlay (top bar, progress bar, buttons) stays visible; then it
auto-hides as before and a tap brings it back.
"""
from pathlib import Path
import plistlib

r = Path(__file__).resolve().parents[1]

def read(p):
    return (r / p).read_text()

# --- version machinery pin (roll 385->386) ---
plist = plistlib.loads((r / 'AVDB/Resources/Info.plist').read_bytes())
pbx = read('AVDB.xcodeproj/project.pbxproj')
assert plist['CFBundleVersion'] == '386'
assert pbx.count('CURRENT_PROJECT_VERSION = 386;') == 2
wf = read('.github/workflows/home-hq298.yml')
assert 'Home HQ posters App 386' in wf
assert 'feat/seek-chrome-386' in wf
assert 'scripts/package-lut386.py' in wf and 'AVDB-386-release' in wf
assert '  mcp-386:' in wf and wf.count('python3 scripts/test-mcp386.py') >= 2
assert 'python3 scripts/test-seekchrome386.py' in wf
pkg = read('scripts/package-lut386.py')
assert "=='386'" in pkg and 'AVDB-unsigned-1.0.2-386-startup.ipa' in pkg
assert 'serverVersion = "386"' in read('AVDB/Services/MCPServer.swift')

chrome = read('AVDB/Views/Player/PlayerView.swift')

# --- whole chromeOverlay is what showChrome gates ---
assert 'if showChrome {' in chrome
assert 'chromeOverlay.zIndex(10)' in chrome

# --- helper forces chrome visible and cancels the hide clock ---
assert 'private func showChromeForSeek()' in chrome
helper = chrome.split('private func showChromeForSeek()')[1].split('private func scheduleHide()')[0]
assert 'hideTask?.cancel()' in helper
assert 'showChrome = true' in helper

# --- every seek entry shows chrome ---
# horizontal drag start, skip, slider set, slider editing begin,
# tap-on-track, seek(to:) itself, buffer-watchdog failure handover
assert chrome.count('showChromeForSeek()') >= 7
drag = chrome.split('private func handleHorizontalDrag')[1].split('private func toggleActualPlayback')[0]
assert 'showChromeForSeek()' in drag
skip = chrome.split('private func skip(by seconds: Double)')[1].split('private func skipOverlay')[0]
assert 'showChromeForSeek()' in skip
tap = chrome.split('private func tapSeekProgress')[1].split('private func applyFillMode')[0]
assert 'showChromeForSeek()' in tap
seek = chrome.split('private func seek(to time: TimeInterval)')[1].split('private func issueSeek')[0]
assert 'showChromeForSeek()' in seek
progress = chrome.split('private var progressBar')[1].split('private func tapSeekProgress')[0]
assert progress.count('showChromeForSeek()') >= 2

# --- auto-hide never fires mid-seek; 5 s clock restarts instead ---
sched = chrome.split('private func scheduleHide()')[1].split('\n}\n')[0]
assert 'if seekPending || isSeeking {' in sched
assert 'scheduleHide()' in sched
assert '5_000_000_000' in sched

# --- seek landing / recovery reschedules the 5 s hide ---
issue = chrome.split('private func issueSeek')[1].split('private func armSeekWatchdog')[0]
assert 'armSeekBufferWatchdog(time: time, token: token)' in issue
assert 'scheduleHide()' in issue
recover = chrome.split('private func recoverFromUnfinishedSeek')[1].split('private func armSeekBufferWatchdog')[0]
assert 'scheduleHide()' in recover
watchdog = chrome.split('private func armSeekBufferWatchdog')[1].split('private func formatTime')[0]
assert 'showChromeForSeek()' in watchdog and 'scheduleHide()' in watchdog

# --- untouched chrome behaviour: tap toggles, 5 s duration ---
toggle = chrome.split('private func toggleChrome()')[1].split('private func showChromeForSeek')[0]
assert 'showChrome.toggle()' in toggle
assert 'if showChrome { scheduleHide() }' in toggle

print('test-seekchrome386: PASS')
