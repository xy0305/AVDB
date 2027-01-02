#!/usr/bin/env python3
"""Build 385: 115 fast start + post-seek buffering recovery.

Static contracts only; start/seek timings verified on device.
"""
from pathlib import Path
import plistlib

r = Path(__file__).resolve().parents[1]

def read(p):
    return (r / p).read_text()

# --- version machinery pin (roll 384->385) ---
plist = plistlib.loads((r / 'AVDB/Resources/Info.plist').read_bytes())
pbx = read('AVDB.xcodeproj/project.pbxproj')
assert plist['CFBundleVersion'] == '385'
assert pbx.count('CURRENT_PROJECT_VERSION = 385;') == 2
wf = read('.github/workflows/home-hq298.yml')
assert 'Home HQ posters App 385' in wf
assert 'feat/115-fast-start-385' in wf
assert 'scripts/package-lut385.py' in wf and 'AVDB-385-release' in wf
assert '  mcp-385:' in wf and wf.count('python3 scripts/test-mcp385.py') >= 2
assert 'python3 scripts/test-115fast385.py' in wf
pkg = read('scripts/package-lut385.py')
assert "=='385'" in pkg and 'AVDB-unsigned-1.0.2-385-startup.ipa' in pkg
assert 'serverVersion = "385"' in read('AVDB/Services/MCPServer.swift')

client = read('AVDB/Services/Pan115Client.swift')
player = read('AVDB/Views/Player/Pan115PlayerView.swift')
detail = read('AVDB/Views/Detail/MovieDetailView.swift')
chrome = read('AVDB/Views/Player/PlayerView.swift')

# --- 1. movie -> file cache (no signed URL persisted) ---
assert 'public struct FileItem: Codable' in client
assert 'avdb.115.file.' in player
assert 'static func saveFile(movieID: String, file: Pan115Client.FileItem)' in player
assert 'static func clearFile(movieID: String)' in player
assert 'Pan115PlaybackCache.file(for: movie.id)' in player
assert '缓存命中' in player
assert 'cacheCurrentFile(file)' in player
# failure path clears the cache
assert 'if let currentMovieID { Pan115PlaybackCache.clearFile(movieID: currentMovieID) }' in player

# --- 2. search race + tighter search budget ---
assert 'withThrowingTaskGroup' in client
assert 'group.cancelAll()' in client
assert 'limit: Int = 30' in client
assert 'req.timeoutInterval = 8' in client
assert 'limit: 100' not in player
assert player.count('limit: 30') >= 4
assert 'refreshEpisodesInBackground' in player

# --- 3. detail-page prefetch + shared original-stream cache ---
assert 'static func prefetch(movie: Movie)' in player
assert 'enum Pan115OriginalStreamCache' in player
assert 'Date().timeIntervalSince(entry.at) < 100' in player
assert 'Pan115PlayerViewModel.prefetch(movie: movie)' in detail
assert '.task(id: vm.movie?.id)' in detail

# --- 4. post-seek buffering recovery ---
assert 'armSeekBufferWatchdog(time: time, token: token)' in chrome
assert 'seekRecoveryStage' in chrome
assert '8_000_000_000' in chrome
assert 'layer.state != .paused' in chrome
assert 'now > time + 1' in chrome
# micro-seek once, then hand to the failure chain
assert 'seekRecoveryStage = 1' in chrome
assert 'seekRecoveryStage = 2' in chrome
assert 'onPlaybackFailure?()' in chrome
# scrub preview cannot compete with the seek
assert chrome.count('seekPreview.cancel()') >= 4
# KSPlayer seek/buffer options pinned, second-open kept
assert 'o.isAccurateSeek = false' in chrome
assert 'o.maxBufferDuration = 30' in chrome
assert 'o.isSecondOpen = true' in chrome
assert 'o.preferredForwardBufferDuration = 1.5' in chrome

print('test-115fast385 PASS')
