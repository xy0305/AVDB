#!/usr/bin/env python3
"""Build 380: 115 auto-push prefers an LTX magnet.

Source contract plus a model of OfflineCandidate.rank:
- LTX beats a larger / 4K non-LTX candidate.
- Among two LTX candidates, the existing 4K / Chinese / size order wins.
- With no LTX candidate, the previous order is unchanged.
- A cached fallback URL is only another candidate, so an LTX candidate still wins.
Not a device test.
"""
from pathlib import Path

r = Path(__file__).resolve().parents[1]
src = (r / "AVDB/Views/Player/Pan115PlayerView.swift").read_text()
rank = src.split("var rank:", 1)[1].split("\n    }", 1)[0]
assert 'let isLTX = text.contains("ltx")' in rank
assert 'let text = (name + " " + url).lowercased()' in rank
assert "return (isLTX ? 1 : 0, is4K ? 1 : 0, isChinese ? 1 : 0, sizeMB, isCracked ? 1 : 0, seeders)" in rank
assert "candidates.sorted { $0.rank > $1.rank }.first?.url ?? \"\"" in src
# Detail playback still enters the player without a user-chosen magnet.
detail = (r / "AVDB/Views/Detail/MovieDetailView.swift").read_text()
assert "Pan115PlayerView(movie: movie, historyArtwork:" in detail
assert "Pan115PlayerView(movie: movie, magnetURL:" not in detail
# Manual push of a tapped magnet is unchanged: it pushes that link directly.
assert "addOfflineTask(" in detail

def rank_of(name, url, size_mb, seeders):
    text = (name + " " + url).lower()
    is_ltx = "ltx" in text
    is_4k = "4k" in text or "2160" in text
    is_zh = "-c" in text or "中字" in text or "中文" in text or "字幕" in text
    is_cracked = "破解" in text or "无码破解" in text or "uncensored" in text or "restored" in text
    return (1 if is_ltx else 0, 1 if is_4k else 0, 1 if is_zh else 0, size_mb, 1 if is_cracked else 0, seeders)

def old_rank(name, url, size_mb, seeders):
    return rank_of(name, url, size_mb, seeders)[1:]

def choose(cands, key):
    # Stable sort, same direction as Swift sorted { $0.rank > $1.rank }.
    return sorted(cands, key=lambda c: key(*c), reverse=True)[0][1]

ltx_small = ("MIDA-859-U.LTX", "magnet:?xt=urn:btih:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", 800, 1)
big_4k = ("MIDA-859 4K 中字", "magnet:?xt=urn:btih:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb", 12000, 40)
assert choose([big_4k, ltx_small], rank_of) == ltx_small[1]
assert choose([ltx_small, big_4k], rank_of) == ltx_small[1]

ltx_4k = ("MIDA-859-U.LTX 4K", "magnet:?xt=urn:btih:cccccccccccccccccccccccccccccccccccccccc", 5000, 0)
ltx_small_2 = ("mida-859-u.ltx", "magnet:?xt=urn:btih:dddddddddddddddddddddddddddddddddddddddd", 9000, 9)
assert choose([ltx_small_2, ltx_4k], rank_of) == ltx_4k[1]

ltx_big = ("ABC-001.LTX", "magnet:?xt=urn:btih:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee", 7000, 0)
ltx_small_3 = ("ABC-001.LTX", "magnet:?xt=urn:btih:ffffffffffffffffffffffffffffffffffffffff", 1000, 3)
assert choose([ltx_small_3, ltx_big], rank_of) == ltx_big[1]

# URL-only LTX, case-insensitive, still wins over a larger non-LTX.
ltx_url = ("ABC-001", "magnet:?xt=urn:btih:1111111111111111111111111111111111111111&dn=ABC-001.ltx", 100, 0)
assert choose([big_4k, ltx_url], rank_of) == ltx_url[1]

# Cached previous magnet is appended as a fallback candidate (name == url, size 0).
fallback = ("magnet:?xt=urn:btih:2222222222222222222222222222222222222222", "magnet:?xt=urn:btih:2222222222222222222222222222222222222222", 0, 0)
assert choose([fallback, ltx_small], rank_of) == ltx_small[1]

# No LTX: old order unchanged.
plain = [
    ("AAA-001", "magnet:?xt=urn:btih:3333333333333333333333333333333333333333", 9000, 1),
    ("AAA-001 4K", "magnet:?xt=urn:btih:4444444444444444444444444444444444444444", 2000, 0),
    ("AAA-001-C", "magnet:?xt=urn:btih:5555555555555555555555555555555555555555", 3000, 2),
    ("AAA-001 4K 中字", "magnet:?xt=urn:btih:6666666666666666666666666666666666666666", 1500, 0),
    fallback,
]
assert choose(plain, rank_of) == choose(plain, old_rank) == plain[3][1]
assert choose(plain[:2], rank_of) == plain[1][1]

print("PASS build 380 LTX-first auto-push ranking (source contract + ranking model, NOT a device test)")
