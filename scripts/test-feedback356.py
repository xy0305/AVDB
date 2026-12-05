#!/usr/bin/env python3
"""Build 356 (official 1.9.39 parity): feedback submit UI + my-feedback.
Live evidence 2026-12-05 (anonymous, official signing): GET
/api/v1/feedbacks and /api/v1/feedbacks/1 return JWTVerificationError
(routes exist, login-gated); GET /api/v1/feedbacks/1/replies returns
404, so the reply POST is an inferred contract (documented on the SDK
method) and failures surface in the UI. Contracts: FeedbackView wires
the pre-existing submitFeedback endpoint to a real form, lists the
account's threads, and the detail screen renders the conversation
(including image attachments when present). Static source contracts
on Linux; behaviour verified on device."""
from pathlib import Path

r = Path(__file__).resolve().parents[1]

sdk = (r/'AVDB/Services/JavDBSDK.swift').read_text()
assert 'public func myFeedbacks(page: Int = 1, limit: Int = 24) async throws -> [FeedbackThread]' in sdk
assert '"/api/v1/feedbacks"' in sdk
assert 'public func feedbackDetail(_ id: String) async throws -> FeedbackThread?' in sdk
assert 'public func replyFeedback(_ id: String, content: String) async throws -> Bool' in sdk
assert 'INFERRED contract' in sdk

models = (r/'AVDB/Models/User.swift').read_text()
assert 'public struct FeedbackThread: Decodable, Identifiable, Hashable' in models
assert 'public struct FeedbackReply: Decodable, Identifiable, Hashable' in models
assert 'case imageURL = "image_url"' in models

lib = (r/'AVDB/Views/User/LibraryFeaturesView.swift').read_text()
assert 'struct FeedbackView: View' in lib
assert 'struct FeedbackDetailView: View' in lib
assert 'JavDBSDK.shared.submitFeedback(content: content)' in lib
assert 'JavDBSDK.shared.myFeedbacks()' in lib
assert 'JavDBSDK.shared.replyFeedback(thread.id, content: content)' in lib
assert 'feedback-draft' in lib

user = (r/'AVDB/Views/User/UserView.swift').read_text()
assert 'NavigationLink {\n                            FeedbackView()' in user
assert 'Label("我的反饋", systemImage: "text.bubble")' in user

import plistlib
_pl = plistlib.loads((r/'AVDB/Resources/Info.plist').read_bytes())
_pbx = (r/'AVDB.xcodeproj/project.pbxproj').read_text()
assert _pl['CFBundleVersion'] == '357' and _pl['CFBundleShortVersionString'] == '1.0.2'
assert _pbx.count('CURRENT_PROJECT_VERSION = 357;') == 2 and _pbx.count('MARKETING_VERSION = 1.0.2;') == 2

print("PASS feedback 356 contract")
