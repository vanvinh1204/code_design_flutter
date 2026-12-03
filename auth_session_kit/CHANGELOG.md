# Changelog

Tất cả các thay đổi đáng chú ý của package `auth_session_kit` được ghi chép tại tệp này.

Định dạng tuân theo [Keep a Changelog](https://keepachangelog.com/vi/1.1.0/)
và quy chuẩn [Semantic Versioning](https://semver.org/lang/vi/).
Tag phát hành theo dạng `auth_session_kit-vX.Y.Z`.

---

## [Unreleased]

---

## [0.1.0] - 2026-12-03

### Đã thêm (Added)
- `LoginSession`: giá trị bất biến của Phiên đăng nhập gồm `accessToken`, `expiresAt` (UTC), `user` (map không sửa được, kể cả map / list lồng bên trong); `isExpiredAt(now)`.
- `LoginSession.fromLoginResponse(json)`: dựng phiên từ response đăng nhập chuẩn (`access_token`, `token_type`, `expires_at`, `user`); thiếu khóa, `token_type` khác `bearer`, `expires_at` không phải ISO 8601 có múi giờ thì ném `FormatException`.
- `SessionStore`: giữ phiên trong bộ nhớ với `start()`, `current`, `logout()`, `reportUnauthorized({token})`, `checkExpiry()`, `dispose()`; bộ hẹn giờ tự kết thúc phiên tại `expiresAt`; `current` tự kết thúc phiên khi đồng hồ đã quá hạn mà bộ hẹn giờ chưa chạy.
- `onSessionEnd`: stream broadcast phát `SessionEnd(session, reason)` với `SessionEndReason.expired` / `rejected` / `loggedOut`; mỗi phiên phát tối đa một sự kiện.
- `SessionClock`, `SessionTimerFactory`: đồng hồ và bộ hẹn giờ tiêm được để test không chờ thật.
