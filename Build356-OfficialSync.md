# Build 356 — Official feature sync (JavDB 官方 1.9.39 / 1.9.42 / 1.9.43)

Delivered by Muse (Kai) for the AVDB project. This package is **unsigned**
(`AVDB-unsigned-1.0.2-356-official.ipa`). Based on the Build 352 line
(`revert/to-build-352`) on top of Build 355. Scope was set by the owner on
2026-12-05: every applicable item from the three official updates; the
offline-download subsystem was explicitly removed from scope the same
evening and is not present (no scaffolding). Two official items were
audited as not applicable (Android-only high-refresh-rate; official
account/payment registration flows) and are not included.

## Probe record (2026-12-05, official signature, anonymous, 3 rounds each)

Raw captures: `/tmp/probe356/` (script `/tmp/probe356.py`). No account
credentials were used; no 403/429 was hit.

- **First-magnet badge (⑬)**: `/api/v1/movies/latest` payload carries
  `first_magnets` as the literal strings `"today"` / `"yesterday"` /
  null — three rounds identical. Payload also carries `crack_model`
  (`{"key":"ltx","name":"LTX"}`) on LTX titles.
- **LTX magnet filter (④)**: `filter_by=ltx_magnets` returns
  JWTVerificationError in all three rounds — the value name exists but
  the filter requires login. No server value name exists for "LTX
  playable": 11 candidates plus `crack_model`/`crack` query params were
  all silently ignored → composed client-side (server `can_play` +
  client `crack_model` filter).
- **Hot reviews (⑫)**: `/api/v1/reviews/hotly` now **requires** `period`
  (missing → ParameterInvalid「参数不能为空: period」— this drift is why
  the short-review page had no data since Build 352). `week`=this week,
  `weekly`=last week, `monthly`=last month, `all`=all time; unknown
  values fall back to week. Three rounds consistent.
- **Notifications (⑩)**: `GET /api/v1/users/notifications` →
  JWTVerificationError (endpoint exists, login required). `/api/v1/
  notifications`, `/users/messages`, `/users/notices` → 404. Payload
  shape needs a token → tolerant decoding, **verify on device**.
- **Feedback (⑪)**: `GET /api/v1/feedbacks` and `/feedbacks/1` →
  JWTVerificationError (exist). `GET /feedbacks/1/replies` → 404, so
  the reply call `POST /api/v1/feedbacks/{id}/replies` is an **inferred
  contract** (marked in code), **verify on device**. No image-upload
  endpoint is known; attachments are rendered, not sent.
- **Category playable (⑭)**: `/api/v1/movies/tags` is login-gated and
  auth runs before parameter validation (baseline and can_play-segment
  filters alike return JWTVerificationError anonymously) → no server
  slot confirmable without an account; composed client-side from the
  payload's proven `can_play` field.
- **Advanced search ranges (⑧)**: `/api/v2/search` likewise validates
  auth before parameters (every parameter set returns
  JWTVerificationError) → release-date / score range parameters are
  unverifiable anonymously and are **not shipped**; the form states
  this in its footer.

## Changes by item

1. **Privacy shield** — `PrivacyShieldView` (AVDBApp.swift) covers the
   UI with a material blur whenever scenePhase ≠ active.
2. **Screen awake** — `ScreenAwakeSettings` toggle in 我 tab
   (UserDefaults `avdb.settings.screenAwake`, drives
   `UIApplication.isIdleTimerDisabled`, applied at launch).
3. **手气不错 (lucky draw)** — `LuckyMoviesView` on the daily-draw
   stack: 9 picks from recommend + latest pools, 「換一組」 walks one
   page deeper per round; home quick action (13 total).
4. **Latest LTX filters + first-magnet badges** — `Movie.firstMagnets`
   / `crackModelKey` decoding, 「今日首種」/「昨日首種」 grid badges,
   `LatestListFilter.ltxMagnets` (token) and `.ltxPlayable`
   (server can_play + client LTX filter, 3 server pages per UI page).
5. **Non-linear seek** — `SeekGestureCurve`: 30pt fine zone at
   0.06 s/pt, then a power curve capped at 85% of duration at 420pt;
   the old linear scale is deleted.
6. **Follow restore** — preset common tags （有碼/無碼/歐美/巨乳） with
   one-tap re-follow through the existing `followTag(name:value:)`.
   Preset values use proven filter protocols (category defaults;
   tag id 17 = 巨乳 per the existing recommendation source).
7. **Feedback** — submit form (existing `submitFeedback`) plus my
   threads list, thread detail with reply history, attachment
   rendering and a reply box (inferred contract, see probes).
8. **Advanced search** — form composing keyword + type/filter/sort
   (proven search parameters) with actor/maker/director/series/tag
   pickers resolved through existing endpoints.
9. **Notifications** — `UserNotification` tolerant model, unread badge
   on the 我 tab entry, list page.
10. **Hot reviews** — `hotReviews(period:)` with 本週/上週/上月/全部
    segments; errors now surface instead of silently emptying.

## Gates

Eleven new static gates (`scripts/test-*356.py`) plus version pins in
all of them; five older gates were updated where the new features
legitimately changed their pinned contracts (quick-action count 12→13,
seek linear scale → curve, `latestMovies` opt-in token defaulting to
anonymous). Full local suite vs the Build 355 baseline worktree:
identical failure sets (pre-existing environment failures only), zero
new failures.
