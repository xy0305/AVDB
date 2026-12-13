#!/usr/bin/env python3
"""Build 359 login captcha gate. Live-proven 2026-12-13 (fake account,
three rounds): POST /api/v1/auth/captcha returns captcha_type image +
captcha_key + base64 GIF image + expires_in 300; POST /api/v1/sessions
without captcha/captcha_key returns UpgradeRequired, wrong captcha
returns InvalidCaptcha, correct captcha reaches credential check
(NonExistentUser for the fake account). Static contracts only."""
from pathlib import Path
r = Path(__file__).resolve().parents[1]
sdk = (r/'AVDB/Services/JavDBSDK.swift').read_text()
assert '"/api/v1/auth/captcha"' in sdk
assert 'captcha_key' in sdk and '"captcha": captcha' in sdk
assert 'func fetchCaptcha()' in sdk
login = (r/'AVDB/Views/User/LoginView.swift').read_text()
assert 'fetchCaptcha' in login and 'captcha' in login.lower()
print("PASS captcha 359 contract")
