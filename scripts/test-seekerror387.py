#!/usr/bin/env python3
"""Build 387: seek-window .error tolerance, position-preserving failure
handover, diagnostic banner only on final failure.

Static contracts only; drag-into-error behaviour verified on device.
Acceptance: dragging the progress bar no longer flashes the
"….net 播放失败" banner; a seek-window error retries the same position
once, and a final refresh/HLS swap resumes at the dragged position.
"""
from pathlib import Path
import plistlib

r = Path(__file__).resolve().parents[1]

def read(p):
    return (r / p).read_text()

# --- version machinery pin (roll 386->387) ---
plist = plistlib.loads((r / 'AVDB/Resources/Info.plist').read_bytes())
pbx = read('AVDB.xcodeproj/project.pbxproj')
assert plist['CFBundleVersion'] == '387'
assert pbx.count('CURRENT_PROJECT_VERSION = 387;') == 2
wf = read('.github/workflows/home-hq298.yml')
assert 'Home HQ posters App 387' in wf
assert 'feat/seek-error-387' in wf
assert 'scripts/package-lut387.py' in wf and 'AVDB-387-release' in wf
assert '  mcp-387:' in wf and wf.count('python3 scripts/test-mcp387.py') >= 2
assert 'python3 scripts/test-seekerror387.py' in wf
pkg = read('scripts/package-lut387.py')
assert "=='387'" in pkg and 'AVDB-unsigned-1.0.2-387-startup.ipa' in pkg
assert 'serverVersion = "387"' in read('AVDB/Services/MCPServer.swift')

pv = read('AVDB/Views/Player/PlayerView.swift')

# --- 1. seek-window error: one same-position retry, not instant death ---
assert 'private var inSeekErrorWindow: Bool' in pv
window = pv.split('private var inSeekErrorWindow: Bool')[1].split('private func retrySeekAfterError')[0]
assert 'seekPending || isSeeking' in window
assert '< 10' in window
state = pv.split('coordinator.onStateChanged')[1].split('private func applyResume')[0]
assert 'if inSeekErrorWindow, !seekErrorRetried' in state
assert 'seekErrorRetried = true' in state
assert 'retrySeekAfterError()' in state
assert 'reportPlaybackFailure()' in state
# seek() opens the window and re-arms the one retry per user seek
seek = pv.split('private func seek(to time: TimeInterval)')[1].split('private func issueSeek')[0]
assert 'lastSeekAt = Date()' in seek and 'lastSeekTarget = time' in seek
assert 'seekErrorRetried = false' in seek
retry = pv.split('private func retrySeekAfterError()')[1].split('private func reportPlaybackFailure')[0]
assert 'issueSeek(time: target, autoPlay: true, token: token)' in retry
assert 'armSeekWatchdog(time: target, autoPlay: true, token: token)' in retry
# retry exhausted while still errored hands over instead of dead frame
recover = pv.split('private func recoverFromUnfinishedSeek')[1].split('private func armSeekBufferWatchdog')[0]
assert 'layer.state == .error' in recover and 'reportPlaybackFailure()' in recover

# --- 2. failure handover preserves the dragged position ---
assert 'final class FailureResumeBox' in pv
report = pv.split('private func reportPlaybackFailure()')[1].split('private func formatTime')[0]
assert 'FailureResumeBox.shared.save(key, position: target)' in report
assert 'PlaybackResumeStore.shared.save(resumeKey, position: target' in report
assert 'failureReported = true' in report and 'onPlaybackFailure?()' in report
# all final-failure paths go through the helper (error, startup timeout,
# buffer watchdog stage 2, unfinished-seek recovery)
assert pv.count('reportPlaybackFailure()') >= 5
# next instance consumes it in applyResume before stored resume policy
apply_resume = pv.split('private func applyResume()')[1].split('private func showResumeToast')[0]
assert 'FailureResumeBox.shared.take(key)' in apply_resume
assert apply_resume.index('FailureResumeBox.shared.take') < apply_resume.index('PlaybackResumeStore.shared.entry')

# --- 3. diagnostic banner only on final failure, cleared on recovery ---
assert 'if failureReported, let playbackDiagnostic' in pv
assert 'if state.isPlaying || state == .readyToPlay' in state
assert 'playbackDiagnostic = nil' in state

# --- 385/386 behaviour untouched ---
assert 'armSeekBufferWatchdog(time: time, token: token)' in pv
assert 'private func showChromeForSeek()' in pv
assert 'if seekPending || isSeeking {' in pv.split('private func scheduleHide()')[1]

print('test-seekerror387: PASS')
