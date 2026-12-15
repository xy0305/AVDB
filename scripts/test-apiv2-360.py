#!/usr/bin/env python3
"""Build 360 ApiSignerV2 gate. Live-proven 2026-12-15: server forced
X-JD device signing (legacy jdsignature -> UpgradeRequired on captcha,
startup, movies/latest; version/UA/host changes did not pass).
Canonical: JD2\\nMETHOD\\napiPath\\nquery\\nsha256(body)hex\\nts\\nnonce\\nidentity.
Registration POST /api/v2/devices (JSON, X-JD-Key + app-key HMAC) returned
device_id/device_secret/server_time; signed captcha + movies/latest then
success=1, cover_url host tp.mllsh.com. Static contracts only."""
from pathlib import Path
r = Path(__file__).resolve().parents[1]
sig = (r/'AVDB/Networking/JavDBSignature.swift').read_text()
assert 'appVersionNumber = "1.9.44"' in sig
assert '"JD2"' in sig and 'joined(separator: "\\n")' in sig
assert 'apiV2KeyId' in sig and 'apiV2KeyBlobA' in sig and 'apiV2KeyBlobB' in sig
assert 'HMAC<SHA256>' in sig and 'SHA256.hash' in sig
assert 'kSecClassGenericPassword' in sig  # device_secret in Keychain
client = (r/'AVDB/Networking/APIClient.swift').read_text()
assert '"/api/v2/devices"' in client
for header in ('X-JD-Device', 'X-JD-Ts', 'X-JD-Nonce', 'X-JD-Sign', 'X-JD-Key'):
    assert header in client, header
assert 'DeviceExpired' in client and 'InvalidSignature' in client and 'ClockSkew' in client
assert 'device_secret' in client and 'server_time' in client
print("PASS apiv2 360 contract")
