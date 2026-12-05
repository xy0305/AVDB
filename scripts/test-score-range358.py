#!/usr/bin/env python3
"""Build 358: advanced-search score range. score_min / score_max were
proven live on 2026-12-05 with an account token against
GET /api/v1/advanced_search (baseline q=人妻 returned 50 rows;
score_min=4.5 left only 3 rows overlapping the baseline, sampled
survivors scored 4.7/5.0/5.0 and every excluded sample was 0.0;
score_max=3.5 samples were all <= 3.5). The same parameters are
silently ignored on /api/v2/search, and the keyword parameter is `q`
(`keywords` is ignored). Contracts: the SDK gains advancedSearch with
search()'s token discipline (fail fast when logged out, results bound
to the issuing account); the form's score section enables each bound
independently (0.0-5.0, step 0.1) and routes ONLY keyword + score
range + paging to AdvancedSearchMovieResultView — the
type/filter/sort pickers and the entity sections keep their 356
paths and are not combined with the score path. Date controls remain
unshipped: an exhaustive live probe found no release-date wire format
the server honours, and the form's note keeps that meaning.
Static source contracts on Linux; behaviour verified on device."""
from pathlib import Path

r = Path(__file__).resolve().parents[1]
search = (r/'AVDB/Views/Search/SearchView.swift').read_text()
sdk = (r/'AVDB/Services/JavDBSDK.swift').read_text()

# SDK: endpoint, parameter names, token discipline.
assert 'public func advancedSearch(' in sdk
assert '"/api/v1/advanced_search"' in sdk
start = sdk.index('public func advancedSearch(')
end = sdk.index('public func exactMovie(', start)
adv = sdk[start:end]
assert 'guard client.token != nil else { throw JavDBError.notLoggedIn }' in adv
assert 'useToken: true' in adv
assert '"q": keyword' in adv
assert '"keywords"' not in adv
assert 'query["score_min"] = String(format: "%.1f", scoreMin)' in adv
assert 'query["score_max"] = String(format: "%.1f", scoreMax)' in adv
assert 'release_date' not in adv

# Form: score section, independent bounds, score-only routing.
assert 'Text("評分區間")' in search
assert 'advanced-search-score-min-toggle' in search
assert 'advanced-search-score-max-toggle' in search
assert 'advanced-search-score-min' in search
assert 'advanced-search-score-max' in search
assert 'in: 0.0...5.0, step: 0.1' in search
assert 'scoreMin: useScoreMin ? scoreMin : nil' in search
assert 'scoreMax: useScoreMax ? scoreMax : nil' in search
assert '(!useScoreMin && !useScoreMax)' in search
assert 'struct AdvancedSearchMovieResultView: View' in search
assert 'JavDBSDK.shared.advancedSearch(' in search

# Footer notes: the old combined "unverified" note is gone; the date
# note keeps its not-shipped meaning; the score footer explains the
# split and the unrated (0.0) semantics.
assert '日期區間與評分區間的服務端參數未能在登入前驗證' not in search
assert '日期區間的服務端參數經實測仍未找到可用格式' in search
assert '設定最低分會把未評分影片一併篩掉' in search
# No date parameter is wired anywhere in the form.
assert 'release_date' not in search

import plistlib
_pl = plistlib.loads((r/'AVDB/Resources/Info.plist').read_bytes())
_pbx = (r/'AVDB.xcodeproj/project.pbxproj').read_text()
assert _pl['CFBundleVersion'] == '358' and _pl['CFBundleShortVersionString'] == '1.0.2'
assert _pbx.count('CURRENT_PROJECT_VERSION = 358;') == 2 and _pbx.count('MARKETING_VERSION = 1.0.2;') == 2

print("PASS score-range 358 contract")
