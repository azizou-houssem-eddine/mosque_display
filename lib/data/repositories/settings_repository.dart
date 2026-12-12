import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/mosque_settings.dart';

/// Local persistence repository for TV mosque settings via SharedPreferences.
class SettingsRepository {
  static const String _key = 'mosque_settings';
  static const String _adminTokenKey = 'remote_admin_session_token';

  /// Saves the current [MosqueSettings] to local flash storage.
  static Future<void> save(MosqueSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(settings.toJson()));
  }

  /// Returns true if settings have been saved at least once before.
  static Future<bool> hasSavedSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    return raw != null && raw.isNotEmpty;
  }

  /// Loads the persisted remote admin session token, if any.
  static Future<String?> loadAdminToken() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString(_adminTokenKey);
      return (token != null && token.isNotEmpty) ? token : null;
    } catch (_) {
      return null;
    }
  }

  /// Persists the remote admin session token so bookmarks survive TV reboots.
  static Future<void> saveAdminToken(String token) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_adminTokenKey, token);
    } catch (_) {}
  }

  /// Loads saved [MosqueSettings] from local flash storage, or returns defaults.
  static Future<MosqueSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        return MosqueSettings.fromJson(decoded);
      } catch (_) {
        // Fallback to defaults on parse corruption
      }
    }
    return const MosqueSettings();
  }
}
