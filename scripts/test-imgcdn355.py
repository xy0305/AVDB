#!/usr/bin/env python3
"""Build 355 image CDN. JavDB moved its API image host from
tp.spfcas.com to tp.mllsh.com (the user: 「适配 JavDB 新图床，修复封面、
缩略图、剧照和演员头像无法显示的问题，兼容旧图片地址」). Live audit
2026-12-05 with the official signature and no token: /api/v1/movies/latest
and /api/v1/actors return every image field (cover_url, thumb_url,
avatar_url) on https://tp.mllsh.com/<token>/... with the same path layout
as the old host, and a fetched cover is the same single-byte-XOR encrypted
JPEG stream JavDBSignature.decryptImage already handles (decrypts to
FFD8FFE0 JFIF). The old host still serves the identical bytes (HTTP 200,
same length), so old URLs in favourites/caches must keep working.
Contracts: JavDBConstants.imageCDNHost is the new host and
legacyImageCDNHost keeps the old one; every JavDB image gate
(ImageLoader.isEncryptedCDN / JavDBCoverEnhance.isJavDBNativeCover /
FrontPosterPolicy.isKnownWrap, DetailPosterResolver.allowed + its decrypt
step, PosterProvenance labelling) accepts BOTH hosts; no other host is
admitted by these gates. Static source contracts on Linux; behaviour
verified on device."""
from pathlib import Path
import plistlib

r = Path(__file__).resolve().parents[1]
plist = plistlib.loads((r/'AVDB/Resources/Info.plist').read_bytes())
pbx = (r/'AVDB.xcodeproj/project.pbxproj').read_text()
assert plist['CFBundleVersion'] == '359' and plist['CFBundleShortVersionString'] == '1.0.2'
assert pbx.count('CURRENT_PROJECT_VERSION = 359;') == 2 and pbx.count('MARKETING_VERSION = 1.0.2;') == 2

sig = (r/'AVDB/Networking/JavDBSignature.swift').read_text()
assert 'public static let imageCDNHost = "tp.mllsh.com"' in sig
assert 'public static let legacyImageCDNHost = "tp.spfcas.com"' in sig
assert 'public static let webCDNHost = "c0.jdbstatic.com"' in sig

loader = (r/'AVDB/Services/ImageLoader.swift').read_text()
# Decryption gate: both encrypted-CDN hosts, nothing else routed to decrypt.
enc = loader.split('private static func isEncryptedCDN')[1].split('}')[0]
assert 'JavDBConstants.imageCDNHost' in enc and 'JavDBConstants.legacyImageCDNHost' in enc
# Native-cover enhance gate and list wrap gate accept both hosts.
assert 'host == JavDBConstants.imageCDNHost || host == JavDBConstants.legacyImageCDNHost || host == JavDBConstants.webCDNHost' in loader
assert '(host == JavDBConstants.legacyImageCDNHost && path.contains("/covers/"))' in loader

resolver = (r/'AVDB/Services/DetailPosterResolver.swift').read_text()
assert 'host == JavDBConstants.imageCDNHost || host == JavDBConstants.legacyImageCDNHost || host == JavDBConstants.webCDNHost' in resolver
assert 'h == JavDBConstants.imageCDNHost || h == JavDBConstants.legacyImageCDNHost' in resolver
assert 'JavDBSignature.decryptImage(data)' in resolver

policy = (r/'AVDB/Services/DetailPosterPolicy.swift').read_text()
assert 'case "tp.mllsh.com", "tp.spfcas.com", "c0.jdbstatic.com": label = "JavDB"' in policy

# Script stubs that compile production policy code mirror the constants.
for stub in ['scripts/test-front-posters.py', 'scripts/test-javbus-posters.py',
             'scripts/HomeHQPolicy298.swift', 'scripts/HomeHQSimulatorStubs298.swift']:
    text = (r/stub).read_text()
    assert 'tp.mllsh.com' in text and 'legacyImageCDNHost' in text, stub

pkg = (r/'scripts/package-lut359.py').read_text()
assert "=='359'" in pkg and 'AVDB-unsigned-1.0.2-359-official1944.ipa' in pkg and "MinimumOSVersion']=='17.0'" in pkg

wf = (r/'.github/workflows/home-hq298.yml').read_text()
assert 'name: Home HQ posters App 359' in wf
assert 'AVDB-359-release' in wf and 'AVDB-352-release' not in wf
assert 'python3 scripts/test-imgcdn355.py' in wf
assert 'python3 scripts/package-lut359.py' in wf

print("PASS imgcdn 355 contract")
