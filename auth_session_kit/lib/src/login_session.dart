/// A login session as held by the client: the Access Token, its expiry and
/// the `user` object exactly as the server returned it.
///
/// Immutable. The token is an opaque string; this kit never decodes it.
class LoginSession {
  /// Creates a session. [expiresAt] is stored in UTC and [user] is copied
  /// into a deeply unmodifiable map.
  LoginSession({
    required this.accessToken,
    required DateTime expiresAt,
    required Map<String, Object?> user,
  }) : expiresAt = expiresAt.toUtc(),
       user = _freezeMap(user);

  /// Builds a session from the standard login response body
  /// (`access_token`, `token_type`, `expires_at`, `user`).
  ///
  /// Throws [FormatException] when a key is missing or has the wrong shape:
  /// `access_token` must be a non-empty string, `token_type` must be
  /// `bearer`, `expires_at` must be an ISO 8601 timestamp with a time zone
  /// (the standard uses the `Z` suffix), and `user` must be a JSON object.
  factory LoginSession.fromLoginResponse(Map<String, Object?> json) {
    final token = _require<String>(json, 'access_token', 'a string');
    if (token.isEmpty) {
      throw const FormatException('Login response: "access_token" is empty.');
    }
    final tokenType = _require<String>(json, 'token_type', 'a string');
    if (tokenType.toLowerCase() != 'bearer') {
      throw FormatException(
        'Login response: "token_type" must be "bearer", got "$tokenType".',
      );
    }
    final user = _require<Map<Object?, Object?>>(json, 'user', 'an object');
    return LoginSession(
      accessToken: token,
      expiresAt: _parseExpiry(_require<String>(json, 'expires_at', 'a string')),
      user: {
        for (final entry in user.entries) entry.key.toString(): entry.value,
      },
    );
  }

  /// The Access Token, sent as `Authorization: Bearer <accessToken>`.
  final String accessToken;

  /// When the session ends on its own, in UTC.
  final DateTime expiresAt;

  /// The `user` object of the login response, unmodifiable.
  final Map<String, Object?> user;

  /// Whether the session is over at [now] (expiry is inclusive).
  bool isExpiredAt(DateTime now) => !expiresAt.isAfter(now);

  @override
  String toString() =>
      'LoginSession(expiresAt: ${expiresAt.toIso8601String()}, user: $user)';
}

T _require<T>(Map<String, Object?> json, String key, String expected) {
  final value = json[key];
  if (value == null) {
    throw FormatException('Login response: missing "$key".');
  }
  if (value is T) return value as T;
  throw FormatException(
    'Login response: "$key" must be $expected, got ${value.runtimeType}.',
  );
}

// A time part followed by `Z` or a numeric offset, e.g. `T18:00:00Z`,
// `T18:00:00.5+07:00`. Rejects date-only and zone-less (local) timestamps.
final _timeZoneSuffix = RegExp(
  r'[T ][0-9:.,]+(Z|[+-]\d{2}(:?\d{2})?)$',
  caseSensitive: false,
);

DateTime _parseExpiry(String text) {
  final parsed = DateTime.tryParse(text);
  if (parsed == null || !_timeZoneSuffix.hasMatch(text.trim())) {
    throw FormatException(
      'Login response: "expires_at" must be ISO 8601 with a time zone.',
      text,
    );
  }
  return parsed.toUtc();
}

Map<String, Object?> _freezeMap(Map<Object?, Object?> source) =>
    Map<String, Object?>.unmodifiable({
      for (final entry in source.entries)
        entry.key.toString(): _freeze(entry.value),
    });

Object? _freeze(Object? value) => switch (value) {
  Map<Object?, Object?>() => _freezeMap(value),
  List<Object?>() => List<Object?>.unmodifiable(value.map(_freeze)),
  _ => value,
};
