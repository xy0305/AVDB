# Build 355 — Image CDN (JavDB 新图床 tp.mllsh.com，兼容旧址 tp.spfcas.com)

Delivered by Muse (Kai) for the AVDB project. This package is **unsigned**
(`AVDB-unsigned-1.0.2-355-imgcdn.ipa`). Based on the Build 352 line
(`revert/to-build-352`); build numbers 353/354 stay with the archived
MPlayKit line and are not reused. The official app package the user
supplied (jdb_official_v1.9.43.7.ipa) was inspected for reference; the
host change itself is server-side and is proven by the live audit below.

## Why

The user reported on 2026-12-05: 「适配 JavDB 新图床，修复封面、缩略图、
剧照和演员头像无法显示的问题，兼容旧图片地址。」 JavDB moved the API
image CDN to a new host. AVDB recognised JavDB's encrypted image stream
only on the old host, so every API image (covers, thumbnails, stills,
actor avatars) failed to decode or was rejected by the poster gates and
rendered blank.

## Live audit (2026-12-05, official signature, no token)

- `GET /api/v1/movies/latest` — `cover_url` / `thumb_url` now on
  `https://tp.mllsh.com/rhe951l4q/covers/...` and `.../small_covers/...`
  (same token segment and path layout as the old host).
- `GET /api/v1/actors?type=0` — `avatar_url` on the same new host
  (`/avatars/...`).
- A fetched new-host cover is the same single-byte-XOR encrypted JPEG
  stream: `JavDBSignature.decryptImage` output starts `FFD8FFE0` (JFIF).
  The encryption scheme did not change.
- The old host still serves the identical file for the same path
  (HTTP 200, byte-identical length), so old URLs stored in favourites
  and caches keep working; both hosts are accepted.
- Movie detail (v4) still requires a token, so detail-only image fields
  (stills/samples) were not probed anonymously; they flow through the
  same host-based gates and are covered by the same fix.

## Change

- `JavDBConstants.imageCDNHost` is now `tp.mllsh.com`; the old host is
  kept as `JavDBConstants.legacyImageCDNHost = "tp.spfcas.com"`.
- Every JavDB image gate accepts both hosts: `ImageLoader.isEncryptedCDN`
  (decryption routing for all list/detail/avatar/still loads),
  `JavDBCoverEnhance.isJavDBNativeCover`, `FrontPosterPolicy.isKnownWrap`,
  `DetailPosterResolver.allowed` and its decrypt step, and
  `PosterProvenance` labelling (settings text updated to match).
- Script stubs that compile production policy code
  (test-front-posters, test-javbus-posters, HomeHQPolicy298,
  HomeHQSimulatorStubs298) mirror the new constants.
- No other host was added anywhere; the web CDN `c0.jdbstatic.com`
  handling is unchanged.

## Gate

`scripts/test-imgcdn355.py` (dedicated `imgcdn-355` CI job, the shared
gates list, and the release regressions chain).
