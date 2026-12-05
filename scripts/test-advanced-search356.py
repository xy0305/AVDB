#!/usr/bin/env python3
"""Build 356 (official 1.9.39 parity): advanced search form.
Scope discipline: only server contracts that are proven are wired —
the search endpoint's own type/filter/sort parameters plus the
existing actor/maker/director/series search types and tag groups.
Date/score range parameters could not be verified anonymously
(/api/v2/search returns JWTVerificationError for every parameter set,
auth before validation — probed 2026-12-05), so the 356 form shipped
without those controls. Build 358 supersedes the score half of that
decision: score_min/score_max were proven live on
/api/v1/advanced_search with an account token and are wired now —
their contract lives in test-score-range358.py. Date range remains
unshipped (exhaustive live probe found no honoured wire format).
Contracts: entry from the search idle page; the form composes
keyword + SearchMovieType + MovieFilterBy + MovieSortBy into
SearchMovieResultView and resolves entities through
JavDBSDK.searchActors/searchNamed/tagGroups.
Static source contracts on Linux; behaviour verified on device."""
from pathlib import Path

r = Path(__file__).resolve().parents[1]
search = (r/'AVDB/Views/Search/SearchView.swift').read_text()

assert 'struct AdvancedSearchView: View' in search
assert 'final class AdvancedSearchViewModel: ObservableObject' in search
assert 'advanced-search-entry' in search
assert 'NavigationLink {\n                                AdvancedSearchView()' in search
assert 'Picker("類別", selection: $movieType)' in search
assert 'Picker("篩選", selection: $filterBy)' in search
assert 'Picker("排序", selection: $sortBy)' in search
assert 'JavDBSDK.shared.searchActors(keyword: q)' in search
assert 'JavDBSDK.shared.searchNamed(keyword: q, type: type)' in search
assert 'JavDBSDK.shared.tagGroups(type: catalogType)' in search
assert 'MakerMoviesView(makerID: item.id' in search
assert 'DirectorMoviesView(directorID: item.id' in search
assert 'SeriesMoviesView(seriesID: item.id' in search
assert 'TagMoviesView(tag: tag, catalogType: tagCatalogType)' in search
assert 'ActorDetailView(actorID: actor.id)' in search
# No unproven range parameters are sent anywhere by the form.
assert 'release_date_from' not in search
assert 'score_from' not in search

import plistlib
_pl = plistlib.loads((r/'AVDB/Resources/Info.plist').read_bytes())
_pbx = (r/'AVDB.xcodeproj/project.pbxproj').read_text()
assert _pl['CFBundleVersion'] == '357' and _pl['CFBundleShortVersionString'] == '1.0.2'
assert _pbx.count('CURRENT_PROJECT_VERSION = 357;') == 2 and _pbx.count('MARKETING_VERSION = 1.0.2;') == 2

print("PASS advanced-search 356 contract")
