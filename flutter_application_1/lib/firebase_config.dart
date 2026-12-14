import 'package:flutter/foundation.dart';
import 'package:firebase_core/firebase_core.dart';

class FirebaseConfig {
  static const _apiKey = String.fromEnvironment('FIREBASE_API_KEY');
  static const _projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
  static const _senderId = String.fromEnvironment(
    'FIREBASE_MESSAGING_SENDER_ID',
  );
  static const _storageBucket = String.fromEnvironment(
    'FIREBASE_STORAGE_BUCKET',
  );
  static const _webAppId = String.fromEnvironment('FIREBASE_WEB_APP_ID');
  static const _androidAppId = String.fromEnvironment(
    'FIREBASE_ANDROID_APP_ID',
  );
  static const _iosAppId = String.fromEnvironment('FIREBASE_IOS_APP_ID');
  static const _macosAppId = String.fromEnvironment('FIREBASE_MACOS_APP_ID');
  static const _authDomain = String.fromEnvironment('FIREBASE_AUTH_DOMAIN');

  static bool get hasAnyConfiguration =>
      _apiKey.isNotEmpty ||
      _projectId.isNotEmpty ||
      _senderId.isNotEmpty ||
      _storageBucket.isNotEmpty ||
      _webAppId.isNotEmpty ||
      _androidAppId.isNotEmpty ||
      _iosAppId.isNotEmpty ||
      _macosAppId.isNotEmpty ||
      _authDomain.isNotEmpty;

  static FirebaseOptions? get currentPlatform {
    final appId = kIsWeb
        ? _webAppId
        : switch (defaultTargetPlatform) {
            TargetPlatform.android => _androidAppId,
            TargetPlatform.iOS => _iosAppId,
            TargetPlatform.macOS => _macosAppId,
            _ => '',
          };
    if (_apiKey.isEmpty ||
        _projectId.isEmpty ||
        _senderId.isEmpty ||
        _storageBucket.isEmpty ||
        appId.isEmpty ||
        (kIsWeb && _authDomain.isEmpty)) {
      return null;
    }

    return FirebaseOptions(
      apiKey: _apiKey,
      appId: appId,
      messagingSenderId: _senderId,
      projectId: _projectId,
      storageBucket: _storageBucket,
      authDomain: _authDomain.isEmpty ? null : _authDomain,
    );
  }
}
