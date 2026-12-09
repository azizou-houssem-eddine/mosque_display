import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Result returned from the native Android TV EditText input dialog.
class TvTextInputResult {
  final bool confirmed;
  final String text;

  const TvTextInputResult({
    required this.confirmed,
    required this.text,
  });
}

/// Bridges D-pad text entry on Android TV / Google TV to a native Android
/// `EditText` dialog so Gboard TV receives hardware D-pad navigation directly,
/// sidestepping Flutter's engine `TextInputPlugin` D-pad capture issues (#154924).
class TvInputBridge {
  static const MethodChannel _channel =
      MethodChannel('com.algeria.mosque_display/tv_input');

  static bool? _cachedIsTv;

  /// Clears cached TV capability check for unit/widget tests.
  @visibleForTesting
  static void resetForTesting() {
    _cachedIsTv = null;
  }

  /// Returns `true` when running on an Android TV / Google TV / non-touch box.
  /// Returns `false` cleanly in headless widget tests or non-Android targets.
  static Future<bool> isTvDevice() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return false;
    }
    if (_cachedIsTv != null) return _cachedIsTv!;
    try {
      final res = await _channel.invokeMethod<bool>('isTvDevice');
      _cachedIsTv = res ?? false;
      return _cachedIsTv!;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Opens the native Android TV `EditText` dialog and shows Gboard.
  /// Returns `null` when unavailable (e.g. headless tests or desktop hosts) so
  /// callers fall back seamlessly to Flutter's inline `TextField`.
  static Future<TvTextInputResult?> openTextInput({
    required String label,
    required String initialText,
    required String hint,
    int maxLines = 1,
    String actionType = 'done',
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return null;
    }
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'openTextInput',
        <String, dynamic>{
          'label': label,
          'initialText': initialText,
          'hint': hint,
          'maxLines': maxLines,
          'actionType': actionType,
        },
      );
      if (raw == null) return null;
      return TvTextInputResult(
        confirmed: raw['confirmed'] == true,
        text: (raw['text'] as String?) ?? initialText,
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Dismisses an active native text-input dialog if emergency blackout / adhan
  /// takes over the screen.
  static Future<void> closeIfOpen() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return;
    }
    try {
      await _channel.invokeMethod<void>('closeTextInput');
    } on MissingPluginException {
      // No-op in headless widget tests.
    } on PlatformException {
      // Best-effort cleanup.
    }
  }
}
