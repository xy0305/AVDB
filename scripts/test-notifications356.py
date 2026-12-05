#!/usr/bin/env python3
"""Build 356 (official 1.9.39 parity): station notifications.
Live evidence 2026-12-05 (anonymous, official signing): GET
/api/v1/users/notifications returns JWTVerificationError — the route
exists and is login-gated — while /api/v1/notifications,
/api/v1/users/messages and /api/v1/users/notices return 404.
Contracts: the SDK reads the verified route with the account token and
a key-tolerant wrapper; UserNotification decoding is fully flexible
(payload shape verified on device); the 我的 page links the inbox and
shows the unread badge from NotificationsStore. Static source
contracts on Linux; behaviour verified on device."""
from pathlib import Path

r = Path(__file__).resolve().parents[1]

sdk = (r/'AVDB/Services/JavDBSDK.swift').read_text()
assert 'public func notifications(page: Int = 1, limit: Int = 24) async throws -> [UserNotification]' in sdk
assert '"/api/v1/users/notifications"' in sdk

models = (r/'AVDB/Models/User.swift').read_text()
assert 'public struct UserNotification: Decodable, Identifiable, Hashable' in models
assert 'case isRead = "is_read"' in models
assert 'case readAt = "read_at"' in models

lib = (r/'AVDB/Views/User/LibraryFeaturesView.swift').read_text()
assert 'final class NotificationsStore: ObservableObject' in lib
assert 'struct NotificationsView: View' in lib
assert 'var unreadCount: Int { items.filter { $0.isRead == false }.count }' in lib
assert '.navigationTitle("站內通知")' in lib

user = (r/'AVDB/Views/User/UserView.swift').read_text()
assert 'NavigationLink { NotificationsView() }' in user
assert 'Label("站內通知", systemImage: "bell.badge")' in user
assert 'notifications-unread-badge' in user
assert 'await notifications.refresh()' in user

print("PASS notifications 356 contract")
