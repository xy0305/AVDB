#!/usr/bin/env python3
"""Build 356 (official 1.9.39/1.9.43 parity): first-seed badges + LTX
latest filters. Live evidence 2026-12-05 (anonymous, official signing,
no token; raw captures in the Build356 doc):
- /api/v1/movies/latest payloads carry first_magnets as the literal
  strings "today"/"yesterday"/null across three rounds -> badge text.
- Payloads carry crack_model {"key": "ltx", "name": "LTX"} on LTX
  releases -> Movie.crackModelKey / isLTXCrack.
- filter_by=ltx_magnets returned JWTVerificationError in three rounds
  (recognised, login-gated) -> the LTX magnets case sends the token.
- No server value for LTX-playable exists (ten candidates ignored;
  crack_model query param ignored) -> ltxPlayable is composed
  client-side from the can_play filter + isLTXCrack, and its raw value
  is never sent as filter_by.
Static source contracts on Linux; behaviour verified on device."""
from pathlib import Path

r = Path(__file__).resolve().parents[1]

movie = (r/'AVDB/Models/Movie.swift').read_text()
assert 'case firstMagnets = "first_magnets"' in movie
assert 'case crackModel = "crack_model"' in movie
assert 'public var firstMagnetBadge: String?' in movie
assert 'case "today": return "今日首種"' in movie
assert 'case "yesterday": return "昨日首種"' in movie
assert 'public var isLTXCrack: Bool { crackModelKey == "ltx" }' in movie

ui = (r/'AVDB/Views/Components/JAVDBUI.swift').read_text()
assert 'if let badge = movie.firstMagnetBadge' in ui
assert '.overlay(alignment: .bottomLeading)' in ui

sdk = (r/'AVDB/Services/JavDBSDK.swift').read_text()
assert 'useToken: Bool = false' in sdk
assert 'client.get("/api/v1/movies/latest", query: query, useToken: useToken)' in sdk

cat = (r/'AVDB/Views/Categories/CategoriesView.swift').read_text()
assert 'case ltxMagnets = "ltx_magnets"' in cat
assert 'case ltxPlayable = "ltx_playable"' in cat
assert 'case .ltxMagnets: return "LTX磁鏈"' in cat
assert 'case .ltxPlayable: return "LTX可播放"' in cat
assert 'case .ltxPlayable: return "can_play"' in cat  # serverFilterBy
assert 'var requiresToken: Bool { self == .ltxMagnets }' in cat
assert 'batch.filter { $0.isLTXCrack }' in cat
assert 'useToken: picked.requiresToken' in cat

import plistlib
_pl = plistlib.loads((r/'AVDB/Resources/Info.plist').read_bytes())
_pbx = (r/'AVDB.xcodeproj/project.pbxproj').read_text()
assert _pl['CFBundleVersion'] == '357' and _pl['CFBundleShortVersionString'] == '1.0.2'
assert _pbx.count('CURRENT_PROJECT_VERSION = 357;') == 2 and _pbx.count('MARKETING_VERSION = 1.0.2;') == 2

print("PASS ltx-latest 356 contract")
