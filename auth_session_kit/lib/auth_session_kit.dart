/// In-memory login session for PDA apps: holds the Access Token until it
/// expires, is rejected (401) or the user logs out, and announces the end on
/// a stream. Pure Dart: no Flutter, no HTTP client, no disk.
library;

export 'src/login_session.dart';
export 'src/session_store.dart';
