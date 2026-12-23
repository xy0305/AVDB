#!/usr/bin/env python3
"""Build 356: hotly ParameterInvalid fixed + period tabs.
Live evidence 2026-12-05 (anonymous, official signing, three rounds):
GET /api/v1/reviews/hotly without period returns ParameterInvalid
「参数不能为空: period」; period=week returns current-week reviews,
period=weekly last week's (created 2026-11-23..28), period=monthly
last month's (2026-11-02..28), period=all all-time. Contracts: the SDK
always sends period and checks isSuccess (no more silent empty page);
HotReviewsView exposes the four periods as a segmented picker and
surfaces load errors. Static source contracts on Linux; behaviour
verified on device."""
from pathlib import Path

r = Path(__file__).resolve().parents[1]

sdk = (r/'AVDB/Services/JavDBSDK.swift').read_text()
assert 'public enum HotReviewsPeriod: String, CaseIterable, Identifiable' in sdk
assert 'public func hotReviews(period: HotReviewsPeriod = .week, page: Int = 1, limit: Int = 20) async throws -> [Review]' in sdk  # Build 359 paging
assert '"/api/v1/reviews/hotly"' in sdk and '"period": period.rawValue' in sdk and '"page": "\\(page)"' in sdk
assert 'case .weekly: return "上週熱評"' in sdk
assert 'case .monthly: return "上月熱評"' in sdk

home = (r/'AVDB/Views/Home/HomeView.swift').read_text()
assert '@State private var period: HotReviewsPeriod = .week' in home
assert 'hot-reviews-period-picker' in home
assert 'hotReviews(period:' in home
assert 'hotReviews()) ?? []' not in home

import plistlib
_pl = plistlib.loads((r/'AVDB/Resources/Info.plist').read_bytes())
_pbx = (r/'AVDB.xcodeproj/project.pbxproj').read_text()
assert _pl['CFBundleVersion'] == '375' and _pl['CFBundleShortVersionString'] == '1.0.2'
assert _pbx.count('CURRENT_PROJECT_VERSION = 375;') == 2 and _pbx.count('MARKETING_VERSION = 1.0.2;') == 2

print("PASS hot-reviews 356 contract")
