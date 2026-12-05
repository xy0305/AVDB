# Build 358 — Advanced-search score range (proven on /api/v1/advanced_search)

Delivered by Muse (Kai) for the AVDB project. This package is **unsigned**
(`AVDB-unsigned-1.0.2-358-scorerange.ipa`). Based on the Build 352 line
(`revert/to-build-352`) on top of Build 357. Scope set by the owner on
2026-12-05: wire the score-range parameters — proven live that evening
with the owner's account token — into the Build 356 advanced search
form. Date-range controls remain unshipped (see below).

## Probe record (2026-12-05 evening, account token, main session)

- The score parameters live on **GET /api/v1/advanced_search**, not on
  /api/v2/search (which silently ignores them). The keyword parameter
  is `q` (`keywords` is ignored); `page` / `limit` mean the same as in
  ordinary search; with no conditions at all the endpoint returns an
  empty set. The payload is the same `data.movies` shape as search
  (no per-movie score field is returned).
- **score_min / score_max provably constrain the result set**:
  baseline q=人妻 returned 50 rows; with score_min=4.5 only 3 rows
  overlapped the baseline, sampled survivors scored 4.7 / 5.0 / 5.0 and
  every excluded sample was 0.0; score_max=3.5 samples were
  0.0 / 0.0 / 0.0 / 3.2, all ≤ 3.5. A score of 0.0 means "unrated"
  server-side, so score_min also drops unrated movies — the form's
  footer says so.
- **Date range**: an exhaustive live probe (a dozen formats × a dozen
  candidate names, both endpoints) found no release-date parameter the
  server honours. No date control is shipped and the form's note keeps
  that meaning.

## Changes

- **SDK** — `JavDBSDK.advancedSearch(keyword:page:scoreMin:scoreMax:
  limit:)` calls /api/v1/advanced_search with `q` plus `score_min` /
  `score_max` (one decimal) for whichever bounds are enabled. Token
  discipline matches `search()`: fail fast with `notLoggedIn` when
  logged out, results bound to the issuing account, movies remembered
  in the exact-match cache.
- **Form** — a new 「評分區間」 section in `AdvancedSearchView`: each
  bound has its own toggle and a 0.0–5.0 stepper (step 0.1); either
  bound can be enabled alone or both together. The section's search
  link is enabled only when a keyword is present and at least one
  bound is on.
- **The split (deliberate)** — the score path carries ONLY keyword +
  score range + paging into the new `AdvancedSearchMovieResultView`.
  Whether advanced_search composes with movie_type / movie_filter_by /
  movie_sort_by or the actor/maker/director/series/tag pickers is
  unverified, so those keep their Build 356 paths unchanged and are
  not combined with the score path; the section footer states this.
- The 「影片條件」 footer note is updated: it now says only the date
  range is unshipped, and points at the score section below.

## Gates

New gates `scripts/test-score-range358.py` and
`scripts/test-official358.py`, wired into the gates job, the new
`score-range-358` job and the release regression chain;
`test-advanced-search356.py`'s scope note updated for the 358
supersession. Full local suite vs the Build 357 baseline worktree
(@b0af616): identical failure sets (pre-existing environment failures
only), zero new failures.
