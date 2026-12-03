# auth_session_kit

Package **Dart thuần** giữ **Phiên đăng nhập** (Access Token, `expiresAt`, `user`) trong bộ nhớ cho app PDA và phát sự kiện khi phiên kết thúc kèm lý do: hết hạn, bị từ chối (401), người dùng đăng xuất. Mọi màn hình nghe một stream để biết khi nào quay về màn hình đăng nhập.

Kit **tùy chọn**: khai báo khi app có đăng nhập theo chuẩn xác thực JWT (`AUTH_STANDARD.md` của `project_standard`). Tag: `auth_session_kit-vX.Y.Z`. Lịch sử: [CHANGELOG.md](./CHANGELOG.md).

Kit **không** gọi HTTP, **không** ghi đĩa, **không** có giao diện và **không** giải mã token (token là chuỗi mờ). Tắt app là phiên mất; không có "ghi nhớ đăng nhập", không có refresh token.

## 1. Khai báo

```yaml
dependencies:
  auth_session_kit:
    git:
      url: https://github.com/vanvinh1204/code_design_flutter.git
      path: auth_session_kit
      ref: auth_session_kit-v0.1.0
```

Yêu cầu: Dart `^3.12.0`. Không phụ thuộc Flutter hay thư viện HTTP: dùng được với `dio` hoặc `http`, test bằng `dart test`.

## 2. API chính

| Thành phần | Vai trò |
| :--- | :--- |
| `LoginSession(accessToken:, expiresAt:, user:)` | Giá trị bất biến của một phiên. `expiresAt` lưu theo UTC; `user` là map không sửa được (kể cả map / list lồng bên trong), đúng như server trả. `isExpiredAt(now)` đúng từ thời điểm `expiresAt` trở đi. `toString()` không in token. |
| `LoginSession.fromLoginResponse(json)` | Dựng phiên từ body response đăng nhập chuẩn: `access_token`, `token_type` (`bearer`), `expires_at` (ISO 8601 có múi giờ, chuẩn dùng hậu tố `Z`), `user` (object). Thiếu khóa hoặc sai dạng thì ném `FormatException`. |
| `SessionStore(clock:, timerFactory:)` | Kho phiên trong bộ nhớ, mỗi app một đối tượng. Mặc định đồng hồ hệ thống (UTC) và `Timer.new`. |
| `store.start(session)` | Bắt đầu phiên và hẹn giờ tự kết thúc tại `expiresAt`. Đang có phiên thì thay thế **không phát sự kiện**; bộ hẹn giờ của phiên cũ bị hủy và không kết thúc được phiên mới. Phiên đã quá hạn thì kết thúc ngay với lý do hết hạn. |
| `store.current` | Phiên đang hoạt động hoặc `null`. Đồng hồ đã quá `expiresAt` (bộ hẹn giờ chưa kịp chạy, ví dụ app vừa quay lại từ nền) thì kết thúc phiên với lý do hết hạn và trả `null`. |
| `store.logout()` | Kết thúc phiên với lý do `loggedOut`. Không có phiên thì không làm gì. |
| `store.reportUnauthorized({token})` | Gọi khi server trả 401 cho request có gửi token: kết thúc phiên với lý do `rejected`. Truyền `token` đã gửi để bỏ qua 401 đến muộn của một phiên cũ. |
| `store.checkExpiry()` | Kiểm hết hạn ngay; gọi trong observer vòng đời khi app quay lại (`resumed`). |
| `store.onSessionEnd` | Stream broadcast phát `SessionEnd(session, reason)`. Mỗi phiên phát tối đa **một** sự kiện; gọi `logout()` / `reportUnauthorized()` lần hai không phát thêm. Sự kiện giao bất đồng bộ và không phát lại cho listener đăng ký sau. |
| `SessionEndReason` | `expired` (tới `expiresAt`), `rejected` (401), `loggedOut` (người dùng đăng xuất). Phiên đã quá hạn thì luôn kết thúc với `expired`, kể cả khi bị phát hiện qua `logout()` hay `reportUnauthorized()`. |
| `store.dispose()` | Hủy bộ hẹn giờ, bỏ phiên (không phát sự kiện), đóng stream. |
| `SessionClock`, `SessionTimerFactory` | Kiểu của đồng hồ (`DateTime Function()`) và bộ hẹn giờ (`Timer Function(Duration, void Function())`) để tiêm bản giả khi test. |

## 3. Nối vào app

### 3.1. Đăng nhập

```dart
import 'package:auth_session_kit/auth_session_kit.dart';

final sessions = SessionStore(); // một đối tượng cho cả app

Future<void> login(Dio dio, String username, String password) async {
  final res = await dio.post(
    '/api/v1/auth/login',
    data: {'username': username, 'password': password},
  );
  sessions.start(LoginSession.fromLoginResponse(res.data as Map<String, Object?>));
}
```

Đăng nhập bằng QR hay khuôn mặt cũng trả response cùng hình dạng, nên dựng phiên giống hệt.

### 3.2. Interceptor HTTP (`dio`)

Gắn token vào mọi request khi có phiên; nhận 401 cho request **có gửi token** thì báo cho kit một dòng. 401 của lời gọi đăng nhập (chưa có token) là sai mật khẩu, không phải hết phiên, nên không báo. Không tự gửi lại request.

```dart
class AuthInterceptor extends Interceptor {
  AuthInterceptor(this.sessions);

  final SessionStore sessions;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    final session = sessions.current; // quá hạn thì null và đã phát sự kiện
    if (session != null) {
      options.headers['Authorization'] = 'Bearer ${session.accessToken}';
    }
    handler.next(options);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    final sent = err.requestOptions.headers['Authorization'];
    if (err.response?.statusCode == 401 &&
        sent is String &&
        sent.startsWith('Bearer ')) {
      sessions.reportUnauthorized(token: sent.substring('Bearer '.length));
    }
    handler.next(err);
  }
}
```

Với package `http`: bọc `http.Client` trong một hàm gửi request, đọc `sessions.current` trước khi gửi và gọi `sessions.reportUnauthorized(token: ...)` khi `response.statusCode == 401` và request có token.

### 3.3. Nghe kết thúc phiên và observer vòng đời

Một chỗ duy nhất (widget gốc) nghe `onSessionEnd` để về màn hình đăng nhập. Observer vòng đời gọi `checkExpiry()` khi app quay lại từ nền, vì bộ hẹn giờ có thể đã trễ trong lúc app ở nền.

```dart
class _AppState extends State<App> with WidgetsBindingObserver {
  final _navigatorKey = GlobalKey<NavigatorState>();
  late final StreamSubscription<SessionEnd> _sessionEnd;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sessionEnd = sessions.onSessionEnd.listen(_onSessionEnd);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) sessions.checkExpiry();
  }

  void _onSessionEnd(SessionEnd end) {
    final message = switch (end.reason) {
      SessionEndReason.expired => 'Phiên đăng nhập đã hết hạn',
      SessionEndReason.rejected => 'Phiên đăng nhập không còn hiệu lực',
      SessionEndReason.loggedOut => null,
    };
    _navigatorKey.currentState?.pushNamedAndRemoveUntil(
      '/login',
      (_) => false,
      arguments: message,
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sessionEnd.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      MaterialApp(navigatorKey: _navigatorKey, /* routes ... */);
}
```

Nút đăng xuất chỉ cần gọi `sessions.logout()`; điều hướng do listener ở trên làm. Chuẩn không có logout phía API nên không cần gọi server.

## 4. Test

```bash
dart test   # hoặc: flutter test
```

Test của app tiêm đồng hồ và bộ hẹn giờ giả để kiểm hết hạn mà không chờ thật:

```dart
var now = DateTime.utc(2026, 12, 3, 6);
final timers = <void Function()>[];
final store = SessionStore(
  clock: () => now,
  timerFactory: (delay, callback) {
    timers.add(callback);
    return Timer(Duration.zero, () {})..cancel(); // timer giả, không tự chạy
  },
);

store.start(LoginSession(
  accessToken: 't',
  expiresAt: now.add(const Duration(hours: 12)),
  user: const {'id': 1, 'username': 'nv001', 'full_name': 'Nguyễn Văn A'},
));
now = now.add(const Duration(hours: 12));
store.current; // null, onSessionEnd phát SessionEndReason.expired
```

Bộ giả đầy đủ hơn (đếm timer còn hoạt động, chạy timer theo ý muốn) xem `test/fakes.dart`.
