import 'package:auth_session_kit/auth_session_kit.dart';
import 'package:test/test.dart';

Map<String, Object?> loginResponse() => {
  'access_token': 'header.payload.signature',
  'token_type': 'bearer',
  'expires_at': '2026-12-03T18:00:00Z',
  'user': {
    'id': 7,
    'username': 'nv001',
    'full_name': 'Nguyễn Văn A',
    'menus': ['scan', 'inventory'],
  },
};

void main() {
  group('LoginSession.fromLoginResponse', () {
    test('reads token, expiry and user from the standard login response', () {
      final session = LoginSession.fromLoginResponse(loginResponse());

      expect(session.accessToken, 'header.payload.signature');
      expect(session.expiresAt, DateTime.utc(2026, 12, 3, 18));
      expect(session.expiresAt.isUtc, isTrue);
      expect(session.user['id'], 7);
      expect(session.user['username'], 'nv001');
      expect(session.user['full_name'], 'Nguyễn Văn A');
      expect(session.user['menus'], ['scan', 'inventory']);
    });

    test('accepts an expires_at with an explicit offset', () {
      final json = loginResponse()
        ..['expires_at'] = '2026-12-04T01:00:00+07:00';
      final session = LoginSession.fromLoginResponse(json);
      expect(session.expiresAt, DateTime.utc(2026, 12, 3, 18));
    });

    for (final key in ['access_token', 'token_type', 'expires_at', 'user']) {
      test('rejects a response without "$key"', () {
        final json = loginResponse()..remove(key);
        expect(
          () => LoginSession.fromLoginResponse(json),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              contains(key),
            ),
          ),
        );
      });

      test('rejects a response with null "$key"', () {
        final json = loginResponse()..[key] = null;
        expect(
          () => LoginSession.fromLoginResponse(json),
          throwsFormatException,
        );
      });
    }

    test('rejects an empty access_token', () {
      final json = loginResponse()..['access_token'] = '';
      expect(() => LoginSession.fromLoginResponse(json), throwsFormatException);
    });

    test('rejects a token_type other than bearer', () {
      final json = loginResponse()..['token_type'] = 'mac';
      expect(() => LoginSession.fromLoginResponse(json), throwsFormatException);
    });

    test('rejects an expires_at that is not ISO 8601', () {
      final json = loginResponse()..['expires_at'] = 'tomorrow';
      expect(() => LoginSession.fromLoginResponse(json), throwsFormatException);
    });

    for (final local in ['2026-12-03T18:00:00', '2026-12-03']) {
      test('rejects an expires_at without a time zone ("$local")', () {
        final json = loginResponse()..['expires_at'] = local;
        expect(
          () => LoginSession.fromLoginResponse(json),
          throwsFormatException,
        );
      });
    }

    test('accepts fractional seconds with the Z suffix', () {
      final json = loginResponse()..['expires_at'] = '2026-12-03T18:00:00.250Z';
      expect(
        LoginSession.fromLoginResponse(json).expiresAt,
        DateTime.utc(2026, 12, 3, 18, 0, 0, 250),
      );
    });

    test('rejects a user that is not a JSON object', () {
      final json = loginResponse()..['user'] = 'nv001';
      expect(() => LoginSession.fromLoginResponse(json), throwsFormatException);
    });
  });

  group('LoginSession value', () {
    test('user map cannot be modified, including nested values', () {
      final session = LoginSession.fromLoginResponse(loginResponse());
      expect(() => session.user['id'] = 8, throwsUnsupportedError);
      expect(
        () => (session.user['menus'] as List).add('admin'),
        throwsUnsupportedError,
      );
    });

    test('later changes to the source map do not leak into the session', () {
      final user = <String, Object?>{'id': 1, 'username': 'a'};
      final session = LoginSession(
        accessToken: 't',
        expiresAt: DateTime.utc(2026, 12, 3, 18),
        user: user,
      );
      user['username'] = 'b';
      expect(session.user['username'], 'a');
    });

    test('stores expiresAt in UTC', () {
      final local = DateTime.utc(2026, 12, 3, 18).toLocal();
      final session = LoginSession(
        accessToken: 't',
        expiresAt: local,
        user: const {},
      );
      expect(session.expiresAt.isUtc, isTrue);
      expect(session.expiresAt, DateTime.utc(2026, 12, 3, 18));
    });

    test('isExpiredAt is true from expiresAt onwards', () {
      final session = LoginSession.fromLoginResponse(loginResponse());
      final expiry = DateTime.utc(2026, 12, 3, 18);
      expect(
        session.isExpiredAt(expiry.subtract(const Duration(seconds: 1))),
        isFalse,
      );
      expect(session.isExpiredAt(expiry), isTrue);
    });

    test('toString does not reveal the access token', () {
      final session = LoginSession.fromLoginResponse(loginResponse());
      expect(session.toString(), isNot(contains('header.payload.signature')));
    });
  });
}
