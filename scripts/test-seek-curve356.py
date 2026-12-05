#!/usr/bin/env python3
"""Build 356 (official 1.9.39 parity): non-linear horizontal seek drag.
The old mapping was linear (secondsPerPoint 0.35/0.55 by duration).
Contracts: PlayerView.handleHorizontalDrag routes through the pure
SeekGestureCurve; the curve keeps a fine zone (30 pt at 0.06 s/pt) and an
accelerating segment capped at 85% of duration at 420 pt of travel.
Static source contracts on Linux; behaviour verified on device."""
from pathlib import Path

r = Path(__file__).resolve().parents[1]
player = (r/'AVDB/Views/Player/PlayerView.swift').read_text()

assert 'secondsPerPoint' not in player
assert 'SeekGestureCurve.seconds(forDragPoints: Double(dx), duration: duration)' in player
assert 'enum SeekGestureCurve' in player
assert 'static let fineZonePoints = 30.0' in player
assert 'static let fineRate = 0.06' in player
assert 'static let fullTravelPoints = 420.0' in player
assert 'static let acceleratedShare = 0.85' in player
assert 'pow(t, accelerationExponent) * duration * acceleratedShare' in player
# Sign symmetry and zero guard are part of the curve contract.
assert '(dx < 0 ? -1 : 1) * (fine + accelerated)' in player
assert 'guard duration.isFinite, duration > 0, dx != 0 else { return 0 }' in player

import plistlib
_pl = plistlib.loads((r/'AVDB/Resources/Info.plist').read_bytes())
_pbx = (r/'AVDB.xcodeproj/project.pbxproj').read_text()
assert _pl['CFBundleVersion'] == '356' and _pl['CFBundleShortVersionString'] == '1.0.2'
assert _pbx.count('CURRENT_PROJECT_VERSION = 356;') == 2 and _pbx.count('MARKETING_VERSION = 1.0.2;') == 2

print("PASS seek-curve 356 contract")
