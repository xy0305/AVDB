# Build 357 — Latest filter chip bar layout + advanced-search range probe outcome

Delivered by Muse (Kai) for the AVDB project. This package is **unsigned**
(`AVDB-unsigned-1.0.2-357-chipbar.ipa`). Based on the Build 352 line
(`revert/to-build-352`) on top of Build 356. Scope set by the owner on
2026-12-05: (A) fix the latest-page filter chip layout from the install
screenshot; (B) live-test the advanced search date/score range
parameters with a real login token and wire them if proven.

## A. Filter chip bar (fixed)

The Build 356 LTX filters brought the 最新上架 filter row to six chips
（全部 / 含磁鏈 / 可播放 / 字幕 / LTX磁鏈 / LTX可播放）. `CapsuleChipBar`'s
>4 branch (`SegmentChipBar`) divided the row — already narrowed by the
sort menu beside it — into six equal flexible cells inside one glass
capsule, and `Text` had no line limit, so long titles wrapped
character-by-character into vertical stacks （含磁/鏈， LTX/可/播放）.

- New shared `ScrollingChipBar` (JAVDBUI.swift): a single-line,
  horizontally scrolling chip row. Chips are content-sized, never
  wrap (`lineLimit(1)` + fixed horizontal size), share one height and
  padding (14×7), and sit in no wrapper capsule. The selected chip is
  a solid `accentColor` capsule with white text, matching the blue of
  the `UnderlineTabBar` category tabs above it; unselected chips use
  `secondarySystemFill`. The row scrolls the selection into view.
- `CapsuleChipBar` now routes >4 tabs to `ScrollingChipBar`;
  `SegmentChipBar` is deleted. Callers with ≤4 tabs （系列/片商/導演/
  排行/JAVLibrary/MissAV) keep the segmented control untouched — they
  never had the squeeze. The search page's filter rows were already
  scrolling chip rows (`officialChipRow`) and are unchanged.
- Behaviour is unchanged: the six `LatestListFilter` cases, titles,
  `filter_by` values and the LTX composition are pinned by
  `scripts/test-chip-bar357.py`.

## B. Advanced search date/score ranges (blocked — no token)

The owner approved live probing with a real login token. No usable
JavDB token exists in the workspace:

- Full-text search of the whole workspace (plus /tmp and ~/memory)
  for both JWT header encodings (`eyJhbGciOi…`, `eyJ0eXAiOiJKV1Qi…`)
  and for generic three-segment base64url token shapes in text files:
  zero hits. No `.token` files exist anywhere.
- The Build 350 / 352 live audits were run with the official
  signature and **no token** (their docs say so), and the Build 356
  probes were likewise anonymous (`/tmp/probe356.py` sends no token).
- UI/unit fixtures use neutral non-credentials
  (`neutral-fixture-327`, `neutral-fixture-noncredential`).
- The only HAR in the user's files belongs to unrelated services;
  the server pipeline's JavDB credentials were deleted on the VPS on
  2026-11-15 by the owner's decision and never existed locally.

Static fallback (official 1.9.43 binary, `strings` over
`App.framework/App`): the prime candidates are the standalone strings
`score_min`, `score_max` and `release_date`, with `yyyy-MM-dd` as the
date format. They cannot be validated to the shipping standard — the
result set must be provably constrained by the parameter — because
`/api/v2/search` rejects anonymous requests before parameter
validation (Build 356 probe record). Per the owner's rule against
shipping guessed parameters, the advanced search form is **unchanged**
in 357: no date/score controls, footer note intact, and
`test-advanced-search356.py`'s no-unproven-parameters assertions still
hold. The moment a token is available, probe `score_min` / `score_max`
/ `release_date` first.

## Gates

New gates `scripts/test-chip-bar357.py` and `scripts/test-official357.py`,
wired into the gates job, the new `chip-bar-357` job and the release
regression chain. Full local suite vs the Build 356 baseline worktree
(@7213553): identical failure sets (pre-existing environment failures
only), zero new failures.
