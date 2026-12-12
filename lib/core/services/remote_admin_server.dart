import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';

import '../providers/display_provider.dart';
import '../../data/models/prayer_schedule.dart';
import '../../data/models/iqamah_delays.dart';
import '../../data/models/prayer_offsets.dart';
import '../../data/repositories/settings_repository.dart';
import '../../domain/occasions/islamic_occasions_engine.dart';

enum _AuthResult {
  authorized,
  forbidden,
  lockedOut,
}

/// Embedded local HTTP administration server running on Android TV.
/// Enables wireless pairing via QR code or direct LAN URL.
/// Allows mosque administrators/imams to configure settings and trigger actions
/// from any smartphone or laptop on the local Wi-Fi without needing a remote control.
class RemoteAdminServer {
  final DisplayProvider displayProvider;
  int port;

  HttpServer? _server;
  Timer? _ipRefreshTimer;
  String _sessionToken;
  String _localIp = '127.0.0.1';
  bool _isRunning = false;
  int _failedPinAttempts = 0;
  DateTime? _pinLockoutUntil;
  Future<void> _settingsSaveQueue = Future.value();

  RemoteAdminServer({
    required this.displayProvider,
    this.port = 8080,
    String? sessionToken,
  }) : _sessionToken = sessionToken ?? _generateToken();

  bool get isRunning => _isRunning;
  String get sessionToken => _sessionToken;
  String get localIp => _localIp;
  int get activePort => _server?.port ?? port;
  int get failedPinAttempts => _failedPinAttempts;
  bool get isPinLockedOut =>
      _pinLockoutUntil != null && DateTime.now().isBefore(_pinLockoutUntil!);
  Duration? get pinLockoutRemaining =>
      isPinLockedOut ? _pinLockoutUntil!.difference(DateTime.now()) : null;

  /// Direct URL without credentials.
  String get directUrl => 'http://$_localIp:$activePort';

  /// Pre-authenticated pairing URL with session token for zero-friction QR scan.
  String get pairingUrl => 'http://$_localIp:$activePort/?token=$_sessionToken';

  static String _generateToken() {
    final rand = Random.secure();
    final values = List<int>.generate(12, (_) => rand.nextInt(256));
    return values.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  /// Regenerates the session token for security.
  void regenerateToken() {
    _sessionToken = _generateToken();
  }

  /// Resolves the device's local LAN IPv4 address.
  Future<String> resolveLocalIp() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      ).timeout(const Duration(seconds: 3), onTimeout: () => []);
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (!addr.isLoopback && addr.type == InternetAddressType.IPv4) {
            // Prioritize standard local subnets (192.168.x.x, 10.x.x.x, 172.16-31.x.x)
            final ip = addr.address;
            if (ip.startsWith('192.168.') ||
                ip.startsWith('10.') ||
                ip.startsWith('172.')) {
              _localIp = ip;
              return ip;
            }
          }
        }
      }
      if (interfaces.isNotEmpty && interfaces.first.addresses.isNotEmpty) {
        _localIp = interfaces.first.addresses.first.address;
        return _localIp;
      }
    } catch (e) {
      debugPrint('Failed to resolve local IP: $e');
    }
    _localIp = '127.0.0.1';
    return _localIp;
  }

  /// Refreshes and returns the device's local LAN IPv4 address.
  Future<String> refreshLocalIp() async {
    return await resolveLocalIp();
  }

  /// Creates the configured Shelf request handler.
  Handler get handler {
    final router = _buildRouter();
    return const Pipeline()
        .addMiddleware(_corsMiddleware())
        .addMiddleware(logRequests())
        .addHandler(router.call);
  }

  /// Starts the embedded HTTP server.
  /// Gracefully attempts fallback ports if the desired port is bound.
  Future<void> start() async {
    if (_isRunning) return;

    await resolveLocalIp();

    int candidatePort = port;
    const int maxAttempts = 5;

    for (int i = 0; i < maxAttempts; i++) {
      try {
        _server = await shelf_io.serve(
          handler,
          InternetAddress.anyIPv4,
          candidatePort,
        ).timeout(const Duration(seconds: 5));
        port = candidatePort;
        _isRunning = true;
        _startIpRefreshMonitor();
        debugPrint('RemoteAdminServer running at $pairingUrl');
        return;
      } on Exception catch (e) {
        debugPrint('Port $candidatePort unavailable or timed out: $e');
        candidatePort++;
      }
    }
    throw SocketException('Failed to bind RemoteAdminServer after $maxAttempts attempts starting at port $port');
  }

  void _startIpRefreshMonitor() {
    _ipRefreshTimer?.cancel();
    if (!kIsWeb && Platform.environment.containsKey('FLUTTER_TEST')) {
      return;
    }
    _ipRefreshTimer = Timer.periodic(const Duration(seconds: 30), (_) async {
      if (!_isRunning) return;
      final previousIp = _localIp;
      final updatedIp = await resolveLocalIp();
      if (updatedIp != previousIp && updatedIp != '127.0.0.1') {
        debugPrint('RemoteAdminServer LAN IP updated: $previousIp -> $updatedIp');
        displayProvider.notifyListeners();
      }
    });
  }

  /// Stops the server.
  Future<void> stop() async {
    _ipRefreshTimer?.cancel();
    _ipRefreshTimer = null;
    if (!_isRunning) return;
    await _server?.close(force: true);
    _server = null;
    _isRunning = false;
    debugPrint('RemoteAdminServer stopped');
  }

  Middleware _corsMiddleware() {
    return (innerHandler) {
      return (request) async {
        if (request.method == 'OPTIONS') {
          return Response.ok('', headers: {
            'Access-Control-Allow-Origin': '*',
            'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
            'Access-Control-Allow-Headers': 'Origin, Content-Type, Authorization, X-Admin-Token, X-Pin-Code',
          });
        }
        final response = await innerHandler(request);
        return response.change(headers: {
          'Access-Control-Allow-Origin': '*',
          'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
          'Access-Control-Allow-Headers': 'Origin, Content-Type, Authorization, X-Admin-Token, X-Pin-Code',
        });
      };
    };
  }

  void _recordFailedPin() {
    _failedPinAttempts++;
    if (_failedPinAttempts >= 5) {
      _pinLockoutUntil = DateTime.now().add(const Duration(seconds: 60));
      debugPrint('RemoteAdminServer: PIN locked out for 60 seconds after 5 failed attempts.');
    }
  }

  void _resetFailedPin() {
    _failedPinAttempts = 0;
    _pinLockoutUntil = null;
  }

  _AuthResult _checkAuthorization(Request request, [Map<String, dynamic>? body]) {
    // 1. Session token in query
    final queryToken = request.url.queryParameters['token'];
    if (queryToken != null && queryToken.isNotEmpty && queryToken == _sessionToken) {
      return _AuthResult.authorized;
    }

    // 2. Token in custom header
    final headerToken = request.headers['x-admin-token'];
    if (headerToken != null && headerToken.isNotEmpty && headerToken == _sessionToken) {
      return _AuthResult.authorized;
    }

    // 3. Token in JSON body
    if (body != null) {
      final bodyToken = body['token'] as String?;
      if (bodyToken != null && bodyToken.isNotEmpty && bodyToken == _sessionToken) {
        return _AuthResult.authorized;
      }
    }

    // If token didn't authorize, check if PIN lockout is active
    if (isPinLockedOut) {
      return _AuthResult.lockedOut;
    }

    // 4. PIN check
    final pinHeader = request.headers['x-pin-code'];
    final bodyPin = body != null ? body['pin'] as String? : null;
    final candidatePin = pinHeader ?? bodyPin;

    if (candidatePin != null && candidatePin.isNotEmpty) {
      if (displayProvider.settings.verifyPin(candidatePin)) {
        _resetFailedPin();
        return _AuthResult.authorized;
      } else {
        _recordFailedPin();
        if (isPinLockedOut) {
          return _AuthResult.lockedOut;
        }
        return _AuthResult.forbidden;
      }
    }

    return _AuthResult.forbidden;
  }

  Future<Response> _enqueueSettingsSave(Future<Response> Function() action) {
    final completer = Completer<Response>();
    _settingsSaveQueue = _settingsSaveQueue.then((_) async {
      try {
        final res = await action();
        completer.complete(res);
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  Router _buildRouter() {
    final router = Router();

    // ── Web Dashboard (Self-contained offline HTML) ───────────────────────────
    router.get('/', (Request request) {
      final token = request.url.queryParameters['token'] ?? '';
      final html = _generateDashboardHtml(token);
      return Response.ok(
        html,
        headers: {'content-type': 'text/html; charset=utf-8'},
      );
    });

    // ── API: Status ──────────────────────────────────────────────────────────
    router.get('/api/status', (Request request) {
      final schedule = displayProvider.todaySchedule;
      final now = displayProvider.effectiveDate;
      final nextPrayer = schedule?.getNextPrayer(now);

      final data = {
        'online': true,
        'effectiveTime': displayProvider.formatTime(now),
        'hijriDate': displayProvider.hijriDate,
        'gregorianDate': displayProvider.gregorianDate,
        'displayState': displayProvider.displayState.name,
        'displayStateAr': _getDisplayStateAr(displayProvider.displayState),
        'activePrayer': displayProvider.activePrayer?.name,
        'activePrayerAr': displayProvider.activePrayer?.nameAr,
        'nextPrayer': nextPrayer?.name,
        'nextPrayerAr': (displayProvider.isFriday && nextPrayer == Prayer.dhuhr)
            ? 'صلاة الجمعة'
            : nextPrayer?.nameAr,
        'isFriday': displayProvider.isFriday,
        'isRamadan': displayProvider.isRamadan,
        'isSimulationActive': displayProvider.isSimulationActive,
        'mosqueName': displayProvider.settings.mosqueName,
        'wilayaCode': displayProvider.settings.selectedWilayaCode,
        'communeName': displayProvider.settings.selectedCommuneName,
        'countdownSeconds': displayProvider.countdownToNextAdhan.inSeconds,
        'prayers': _buildLivePrayersJson(),
      };

      return Response.ok(
        json.encode(data),
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });

    // ── API: Settings ────────────────────────────────────────────────────────
    router.get('/api/settings', (Request request) {
      final auth = _checkAuthorization(request);
      if (auth == _AuthResult.lockedOut) {
        return Response(
          429,
          body: json.encode({
            'error': 'تم قفل محاولات رمز PIN مؤقتاً لمدة 60 ثانية لتكرار إدخال رمز خاطئ',
            'lockedOut': true,
          }),
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (auth != _AuthResult.authorized) {
        return Response.forbidden(
          json.encode({'error': 'رمز الدخول أو رمز PIN مطلوب للوصول للإعدادات'}),
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      final settings = displayProvider.settings;
      final settingsJson = settings.toJson();
      settingsJson.remove('pinCode'); // Prevent leaking master PIN
      final data = {
        'settings': settingsJson,
        'isCustomPinConfigured': settings.isCustomPinConfigured,
      };
      return Response.ok(
        json.encode(data),
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });

    router.post('/api/settings', (Request request) async {
      final content = await request.readAsString();
      Map<String, dynamic> body;
      try {
        body = json.decode(content) as Map<String, dynamic>;
      } catch (_) {
        return Response.badRequest(
          body: json.encode({'error': 'تنسيق JSON غير صالح'}),
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }

      final auth = _checkAuthorization(request, body);
      if (auth == _AuthResult.lockedOut) {
        return Response(
          429,
          body: json.encode({
            'error': 'تم قفل محاولات رمز PIN مؤقتاً لمدة 60 ثانية لتكرار إدخال رمز خاطئ',
            'lockedOut': true,
          }),
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (auth != _AuthResult.authorized) {
        return Response.forbidden(
          json.encode({'error': 'رمز الدخول أو رمز PIN غير صحيح'}),
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }

      return await _enqueueSettingsSave(() async {
        try {
          final settingsMap = (body['settings'] as Map<String, dynamic>?) ?? body;
          final current = displayProvider.settings;

          // Validate pinCode if provided
          String? validatedPin;
          if (settingsMap.containsKey('pinCode')) {
            final candidatePin = (settingsMap['pinCode'] as String?)?.trim();
            if (candidatePin != null && RegExp(r'^\d{4}$').hasMatch(candidatePin)) {
              validatedPin = candidatePin;
            } else if (candidatePin != null && candidatePin.isNotEmpty) {
              return Response.badRequest(
                body: json.encode({'error': 'رمز PIN يجب أن يتكون من 4 أرقام عددية'}),
                headers: {'content-type': 'application/json; charset=utf-8'},
              );
            }
          }

          // Validate remoteAdminPort if provided
          int? validatedPort;
          if (settingsMap.containsKey('remoteAdminPort')) {
            final portNum = (settingsMap['remoteAdminPort'] as num?)?.toInt();
            if (portNum != null && portNum >= 1024 && portNum <= 65535) {
              validatedPort = portNum;
            }
          }

          // Build updated settings
          final updated = current.copyWith(
            mosqueName: settingsMap['mosqueName'] as String?,
            marqueeText: settingsMap['marqueeText'] as String?,
            selectedWilayaCode: (settingsMap['selectedWilayaCode'] as num?)?.toInt(),
            selectedCommuneCode: (settingsMap['selectedCommuneCode'] as num?)?.toInt(),
            selectedCommuneName: settingsMap['selectedCommuneName'] as String?,
            clearCommune: settingsMap['clearCommune'] == true,
            pinCode: validatedPin,
            remoteAdminPort: validatedPort,
            hijriOffsetDays: (settingsMap['hijriOffsetDays'] as num?)?.toInt(),
            blackoutDurationMinutes: (settingsMap['blackoutDurationMinutes'] as num?)?.toInt(),
            blackoutDimMode: settingsMap['blackoutDimMode'] as bool?,
            adhkarDurationMinutes: (settingsMap['adhkarDurationMinutes'] as num?)?.toInt(),
            showSeconds: settingsMap['showSeconds'] as bool?,
            showGregorianDate: settingsMap['showGregorianDate'] as bool?,
            showFastingTimes: settingsMap['showFastingTimes'] as bool?,
            watchFaceTemplate: settingsMap['watchFaceTemplate'] as String?,
            colorTheme: settingsMap['colorTheme'] as String?,
            islamicFont: settingsMap['islamicFont'] as String?,
            uiScaleFactor: (settingsMap['uiScaleFactor'] as num?)?.toDouble(),
            iqamahDelays: settingsMap['iqamahDelays'] != null
                ? IqamahDelays.fromJson(settingsMap['iqamahDelays'] as Map<String, dynamic>)
                : null,
            offsets: settingsMap['offsets'] != null
                ? PrayerOffsets.fromJson(settingsMap['offsets'] as Map<String, dynamic>)
                : null,
          );

          final wilayaChanged = current.selectedWilayaCode != updated.selectedWilayaCode;
          final communeChanged = current.selectedCommuneCode != updated.selectedCommuneCode;

          await displayProvider.updateSettings(
            updated,
            reloadSchedule: wilayaChanged || communeChanged,
          );
          try {
            await SettingsRepository.save(updated);
          } catch (e) {
            debugPrint('SettingsRepository.save error: $e');
          }

          final responseSettingsJson = updated.toJson();
          responseSettingsJson.remove('pinCode');

          return Response.ok(
            json.encode({
              'success': true,
              'message': 'تم حفظ الإعدادات وتحديث شاشة المسجد بنجاح',
              'settings': responseSettingsJson,
              'prayers': _buildLivePrayersJson(),
            }),
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        } catch (e) {
          return Response.internalServerError(
            body: json.encode({'error': 'فشل حفظ الإعدادات: $e'}),
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
      });
    });

    // ── API: Remote Actions ──────────────────────────────────────────────────
    router.post('/api/action', (Request request) async {
      final content = await request.readAsString();
      Map<String, dynamic> body;
      try {
        body = json.decode(content) as Map<String, dynamic>;
      } catch (_) {
        return Response.badRequest(
          body: json.encode({'error': 'تنسيق JSON غير صالح'}),
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }

      final auth = _checkAuthorization(request, body);
      if (auth == _AuthResult.lockedOut) {
        return Response(
          429,
          body: json.encode({
            'error': 'تم قفل محاولات رمز PIN مؤقتاً لمدة 60 ثانية لتكرار إدخال رمز خاطئ',
            'lockedOut': true,
          }),
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (auth != _AuthResult.authorized) {
        return Response.forbidden(
          json.encode({'error': 'رمز الدخول أو رمز PIN غير صحيح'}),
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }

      final action = body['action'] as String?;

      switch (action) {
        case 'dismiss':
          displayProvider.dismissActiveState();
          return Response.ok(
            json.encode({'success': true, 'message': 'تمت العودة للواجهة الرئيسية'}),
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        case 'adhkar':
          displayProvider.triggerAdhkarOnDemand();
          return Response.ok(
            json.encode({'success': true, 'message': 'تم تشغيل أذكار ما بعد الصلاة'}),
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        case 'jumuah':
          displayProvider.simulateDisplayState(
            DisplayState.jumuahKhutbah,
            prayer: Prayer.dhuhr,
          );
          return Response.ok(
            json.encode({'success': true, 'message': 'تم تفعيل وضع خطبة الجمعة والإنصات'}),
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        case 'blackout':
          displayProvider.enterBlackout();
          return Response.ok(
            json.encode({'success': true, 'message': 'تم بدء وضع صلاة الجماعة (السواد)'}),
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        case 'simulateState':
          final stateName = body['state'] as String?;
          final prayerName = body['prayer'] as String? ?? 'maghrib';
          final seconds = (body['seconds'] as num?)?.toInt();

          final state = DisplayState.values.firstWhere(
            (s) => s.name == stateName,
            orElse: () => DisplayState.standard,
          );
          final prayer = Prayer.values.firstWhere(
            (p) => p.name == prayerName,
            orElse: () => Prayer.maghrib,
          );

          displayProvider.simulateDisplayState(
            state,
            prayer: prayer,
            customDuration: seconds != null ? Duration(seconds: seconds) : null,
          );
          return Response.ok(
            json.encode({'success': true, 'message': 'تم تطبيق المحاكاة: $stateName'}),
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        case 'simulateOccasion':
          final occName = body['occasion'] as String?;
          final occasion = OccasionType.values.firstWhere(
            (o) => o.name == occName,
            orElse: () => OccasionType.friday,
          );
          await displayProvider.simulateOccasion(occasion);
          return Response.ok(
            json.encode({'success': true, 'message': 'تمت محاكاة المناسبة: $occName'}),
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        case 'resetSimulation':
          await displayProvider.resetSimulation();
          return Response.ok(
            json.encode({'success': true, 'message': 'تمت إعادة الضبط للوقت الحقيقي'}),
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        default:
          return Response.badRequest(
            body: json.encode({'error': 'إجراء غير معروف'}),
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
      }
    });

    return router;
  }

  List<Map<String, dynamic>> _buildLivePrayersJson() {
    final schedule = displayProvider.todaySchedule;
    if (schedule == null) return const [];
    final now = displayProvider.effectiveDate;
    final currentPrayer = schedule.getCurrentPrayer(now);
    final nextPrayer = schedule.getNextPrayer(now);
    final settings = displayProvider.settings;
    final delays = settings.iqamahDelays;
    final offsets = settings.offsets;
    final isFriday = displayProvider.isFriday;

    int offsetFor(Prayer p) {
      switch (p) {
        case Prayer.fajr:
          return offsets.fajr;
        case Prayer.sunrise:
          return offsets.sunrise;
        case Prayer.dhuhr:
          return offsets.dhuhr;
        case Prayer.asr:
          return offsets.asr;
        case Prayer.maghrib:
          return offsets.maghrib;
        case Prayer.isha:
          return offsets.isha;
      }
    }

    return Prayer.values.map((p) {
      final t = schedule.getTime(p);
      final adhanStr =
          '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
      final iqamahStr = p == Prayer.sunrise
          ? ''
          : delays.formatIqamahTime(p, t, isFriday: isFriday);
      final iqamahDelay = p == Prayer.sunrise
          ? 0
          : delays.getDelayFor(p, isFriday: isFriday);
      final fixedIqamah = p == Prayer.sunrise
          ? null
          : delays.getFixedTimeFor(p, isFriday: isFriday);
      return {
        'key': p.name,
        'nameAr': (isFriday && p == Prayer.dhuhr) ? 'الجمعة' : p.nameAr,
        'adhan': adhanStr,
        'iqamah': iqamahStr,
        'iqamahDelay': iqamahDelay,
        'fixedIqamah': fixedIqamah,
        'offset': offsetFor(p),
        'isCurrent': currentPrayer == p,
        'isNext': nextPrayer == p,
      };
    }).toList();
  }

  static String _getDisplayStateAr(DisplayState state) {
    switch (state) {
      case DisplayState.standard:
        return 'الواجهة الرئيسية القياسية';
      case DisplayState.adhanAlert:
        return 'تنبيه الأذان ودخول الوقت';
      case DisplayState.iqamahCountdown:
        return 'العد التنازلي لإقامة الصلاة';
      case DisplayState.jumuahKhutbah:
        return 'خطبة الجمعة (وضع الإنصات والسكينة)';
      case DisplayState.salatBlackout:
        return 'صلاة الجماعة قائمة (سواد الشاشة)';
      case DisplayState.postSalatAdhkar:
        return 'أذكار ما بعد الصلاة المفروضة';
    }
  }

  /// Self-contained offline HTML web dashboard (Kiswah Black + Gold, mobile-first).
  /// Zero CDN links, zero external CSS/JS, 100% offline-ready.
  String _generateDashboardHtml(String token) {
    return '''<!DOCTYPE html>
<html lang="ar" dir="rtl">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
<title>منارة المساجد — لوحة الإدارة</title>
<style>
:root {
  --bg-deep: #040406;
  --bg-mid: #0d0d12;
  --bg-card: #14141b;
  --bg-input: #0a0a0e;
  --gold-primary: #f2c94c;
  --gold-accent: #d4af37;
  --gold-dim: #a9882b;
  --gold-light: #fce588;
  --text-main: #f5f0e8;
  --text-dim: #a9a496;
  --success: #2ecc71;
  --danger: #e74c3c;
  --radius: 14px;
}
* { box-sizing: border-box; margin: 0; padding: 0; }
body {
  font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, "Cairo", sans-serif;
  background: radial-gradient(circle at top, #13131b 0%, var(--bg-deep) 70%);
  color: var(--text-main);
  min-height: 100vh;
  padding: 14px;
  line-height: 1.5;
}
.container { max-width: 920px; margin: 0 auto; }
header {
  text-align: center;
  padding: 16px;
  background: linear-gradient(145deg, #16161f, #0a0a0e);
  border: 1px solid rgba(242, 201, 76, 0.35);
  border-radius: var(--radius);
  margin-bottom: 14px;
  box-shadow: 0 6px 24px rgba(0,0,0,0.6);
}
h1 { color: var(--gold-primary); font-size: 1.45rem; margin-bottom: 4px; }
.subtitle { color: var(--text-dim); font-size: 0.85rem; }
.header-meta { display: flex; justify-content: center; flex-wrap: wrap; gap: 8px; margin-top: 8px; }
.badge {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  padding: 4px 12px;
  border-radius: 20px;
  font-size: 0.8rem;
  font-weight: bold;
  background: rgba(242, 201, 76, 0.14);
  color: var(--gold-primary);
  border: 1px solid rgba(242, 201, 76, 0.45);
}
.badge.online { background: rgba(46, 204, 113, 0.15); color: #2ecc71; border-color: rgba(46, 204, 113, 0.5); }
.badge.offline { background: rgba(231, 76, 60, 0.2); color: #ff7675; border-color: var(--danger); }

.auth-bar {
  display: none;
  background: rgba(242, 201, 76, 0.1);
  border: 1px solid var(--gold-primary);
  border-radius: var(--radius);
  padding: 14px;
  margin-bottom: 14px;
}
.auth-bar.show { display: block; }
.auth-row { display: flex; gap: 8px; margin-top: 8px; }
.auth-row input { flex: 1; text-align: center; letter-spacing: 6px; font-size: 1.1rem; font-weight: bold; }

.live-status {
  display: grid;
  grid-template-columns: repeat(auto-fit, minmax(145px, 1fr));
  gap: 10px;
  margin-bottom: 14px;
}
.status-box {
  background: var(--bg-card);
  padding: 12px;
  border-radius: var(--radius);
  border: 1px solid rgba(242, 201, 76, 0.22);
  text-align: center;
}
.status-box .title { font-size: 0.75rem; color: var(--text-dim); }
.status-box .val {
  font-size: 1.2rem;
  color: var(--gold-light);
  font-weight: 800;
  margin-top: 2px;
  font-variant-numeric: tabular-nums;
}

.tabs {
  display: grid;
  grid-template-columns: repeat(3, 1fr);
  gap: 8px;
  margin-bottom: 14px;
  background: var(--bg-mid);
  padding: 6px;
  border-radius: var(--radius);
  border: 1px solid rgba(242, 201, 76, 0.2);
}
.tab-btn {
  background: transparent;
  color: var(--text-dim);
  padding: 10px 8px;
  border-radius: 10px;
  font-size: 0.9rem;
  font-weight: 700;
}
.tab-btn.active {
  background: linear-gradient(135deg, var(--gold-primary), var(--gold-accent));
  color: #08080b;
}
.tab-panel { display: none; }
.tab-panel.active { display: block; }

.card {
  background: var(--bg-card);
  border: 1px solid rgba(242, 201, 76, 0.25);
  border-radius: var(--radius);
  padding: 16px;
  margin-bottom: 14px;
  box-shadow: 0 4px 16px rgba(0,0,0,0.45);
}
.card-header {
  display: flex;
  justify-content: space-between;
  align-items: center;
  flex-wrap: wrap;
  gap: 8px;
  border-bottom: 1px solid rgba(242, 201, 76, 0.2);
  padding-bottom: 10px;
  margin-bottom: 14px;
}
.card h2 { font-size: 1.08rem; color: var(--gold-primary); display: flex; align-items: center; gap: 8px; }

/* Live TV Prayer Mirror List */
.prayer-list { display: flex; flex-direction: column; gap: 10px; }
.prayer-row {
  display: grid;
  grid-template-columns: 1.2fr 1.2fr auto;
  align-items: center;
  gap: 10px;
  padding: 12px 14px;
  background: linear-gradient(135deg, #191922, #0e0e13);
  border: 1px solid rgba(242, 201, 76, 0.18);
  border-radius: 12px;
}
.prayer-row.current {
  background: linear-gradient(135deg, #2d230e, #151006);
  border-color: var(--gold-primary);
  box-shadow: 0 0 14px rgba(242, 201, 76, 0.22);
}
.prayer-row.next {
  background: linear-gradient(135deg, #201a0c, #0f0d07);
  border-color: rgba(242, 201, 76, 0.55);
}
.p-name-wrap { display: flex; align-items: center; gap: 8px; flex-wrap: wrap; }
.p-name { font-size: 1.1rem; font-weight: 800; color: var(--text-main); }
.prayer-row.current .p-name { color: var(--gold-primary); }
.p-tag {
  font-size: 0.7rem;
  padding: 2px 8px;
  border-radius: 10px;
  font-weight: 700;
  background: rgba(242, 201, 76, 0.2);
  color: var(--gold-light);
  border: 1px solid rgba(242, 201, 76, 0.5);
}
.p-times { text-align: center; font-variant-numeric: tabular-nums; }
.p-adhan { font-size: 1.4rem; font-weight: 900; color: #fff; letter-spacing: 1px; line-height: 1.15; }
.prayer-row.current .p-adhan { color: var(--gold-primary); }
.p-iqamah { font-size: 0.8rem; color: var(--gold-light); opacity: 0.9; margin-top: 2px; }
.p-stepper { display: flex; align-items: center; gap: 6px; }
.step-btn {
  width: 38px;
  height: 38px;
  padding: 0;
  border-radius: 10px;
  background: #20202b;
  color: var(--gold-primary);
  border: 1px solid rgba(242, 201, 76, 0.4);
  font-size: 1.15rem;
  font-weight: 900;
}
.step-btn:active { transform: scale(0.94); background: var(--gold-primary); color: #040406; }
.offset-pill {
  min-width: 52px;
  text-align: center;
  font-size: 0.85rem;
  font-weight: 800;
  padding: 5px 6px;
  border-radius: 8px;
  background: #0a0a0e;
  color: var(--text-dim);
  border: 1px solid rgba(255,255,255,0.1);
  font-variant-numeric: tabular-nums;
}
.offset-pill.nonzero { color: var(--gold-primary); border-color: var(--gold-dim); }

@media (max-width: 520px) {
  .prayer-row { grid-template-columns: 1fr auto; }
  .p-stepper { grid-column: 1 / -1; justify-content: space-between; border-top: 1px solid rgba(255,255,255,0.06); padding-top: 8px; }
  .step-btn { flex: 1; max-width: 90px; }
}

.btn-grid {
  display: grid;
  grid-template-columns: repeat(auto-fit, minmax(135px, 1fr));
  gap: 10px;
}
button {
  cursor: pointer;
  border: none;
  border-radius: 10px;
  padding: 12px 14px;
  font-size: 0.9rem;
  font-weight: bold;
  font-family: inherit;
  transition: all 0.18s;
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 6px;
}
.btn-gold {
  background: linear-gradient(135deg, var(--gold-primary), var(--gold-accent));
  color: #060608;
}
.btn-gold:hover { filter: brightness(1.08); }
.btn-action {
  background: #1b1b24;
  color: var(--text-main);
  border: 1px solid rgba(242, 201, 76, 0.35);
}
.btn-action:hover { background: rgba(242, 201, 76, 0.16); color: var(--gold-primary); }
.btn-sm { padding: 7px 12px; font-size: 0.8rem; }
.btn-danger {
  background: rgba(231, 76, 60, 0.2);
  color: #ff7675;
  border: 1px solid var(--danger);
}
.btn-danger:hover { background: var(--danger); color: white; }

.form-group { margin-bottom: 12px; }
label {
  display: block;
  font-size: 0.82rem;
  color: var(--text-dim);
  margin-bottom: 4px;
  font-weight: 600;
}
input[type="text"], input[type="number"], input[type="password"], input[type="time"], select, textarea {
  width: 100%;
  padding: 10px 12px;
  background: var(--bg-input);
  border: 1px solid rgba(242, 201, 76, 0.32);
  border-radius: 10px;
  color: var(--text-main);
  font-size: 0.95rem;
  font-family: inherit;
  direction: rtl;
}
input:focus, select:focus, textarea:focus {
  outline: none;
  border-color: var(--gold-primary);
  box-shadow: 0 0 8px rgba(242, 201, 76, 0.28);
}
.row {
  display: grid;
  grid-template-columns: repeat(auto-fit, minmax(145px, 1fr));
  gap: 10px;
}
.iq-grid {
  display: grid;
  grid-template-columns: repeat(auto-fit, minmax(170px, 1fr));
  gap: 10px;
}
.iq-box {
  background: #0d0d13;
  border: 1px solid rgba(242, 201, 76, 0.18);
  border-radius: 10px;
  padding: 10px;
}
.iq-box .iq-title { color: var(--gold-primary); font-weight: 700; font-size: 0.9rem; margin-bottom: 6px; }
.toggle-row {
  display: flex;
  align-items: center;
  justify-content: space-between;
  padding: 11px 12px;
  background: var(--bg-input);
  border-radius: 10px;
  border: 1px solid rgba(242, 201, 76, 0.2);
  margin-bottom: 8px;
  font-size: 0.9rem;
}
.toggle-row input[type="checkbox"] {
  width: 20px;
  height: 20px;
  accent-color: var(--gold-primary);
  cursor: pointer;
}
.toast {
  position: fixed;
  bottom: 20px;
  left: 50%;
  transform: translateX(-50%);
  background: #27ae60;
  color: white;
  padding: 12px 24px;
  border-radius: 30px;
  font-weight: bold;
  box-shadow: 0 4px 20px rgba(0,0,0,0.6);
  display: none;
  z-index: 1000;
  text-align: center;
  max-width: 90vw;
}
.toast.error { background: #e74c3c; }
footer {
  text-align: center;
  font-size: 0.78rem;
  color: var(--text-dim);
  padding: 16px 0;
}
</style>
</head>
<body>
<div class="container">
  <header>
    <h1 id="headerMosqueName">🕌 منارة المساجد — لوحة الإدارة</h1>
    <div class="subtitle" id="headerDate">التحكم اللاسلكي الفوري عبر شبكة المسجد المحلية</div>
    <div class="header-meta">
      <span class="badge online" id="tvConnectionBadge">● متصل بشاشة التلفاز</span>
      <span class="badge" id="stState">الواجهة الرئيسية</span>
    </div>
  </header>

  <!-- PIN Unlock Bar (only shown if opened without valid token) -->
  <div class="auth-bar" id="authBar">
    <div style="font-weight:700;color:var(--gold-primary);">🔐 أدخل رمز PIN (4 أرقام) لفتح التعديل وحفظ الجلسة على هذا الجهاز:</div>
    <div class="auth-row">
      <input type="password" id="loginPin" maxlength="4" inputmode="numeric" placeholder="••••">
      <button type="button" class="btn-gold" onclick="unlockWithPin()">دخول</button>
    </div>
  </div>

  <!-- Live Status Strip -->
  <div class="live-status">
    <div class="status-box">
      <div class="title">ساعة التلفاز الآن</div>
      <div class="val" id="stTime">--:--:--</div>
    </div>
    <div class="status-box">
      <div class="title">الصلاة القادمة</div>
      <div class="val" id="stNextPrayer">--</div>
    </div>
    <div class="status-box">
      <div class="title">الوقت المتبقي</div>
      <div class="val" id="stCountdown">--:--</div>
    </div>
  </div>

  <!-- Mobile-First Navigation Tabs -->
  <div class="tabs">
    <button type="button" class="tab-btn active" onclick="switchTab('timetable', this)">🕌 المواقيت</button>
    <button type="button" class="tab-btn" onclick="switchTab('control', this)">⚡ التحكم السريع</button>
    <button type="button" class="tab-btn" onclick="switchTab('settings', this)">⚙️ الإعدادات</button>
  </div>

  <!-- TAB 1: Live TV Prayer Timetable & Instant +/- Calibration -->
  <div id="tab-timetable" class="tab-panel active">
    <div class="card">
      <div class="card-header">
        <h2>🕐 مواقيت التلفاز المباشرة ومعايرة الدقائق (±1 د)</h2>
        <button type="button" class="btn-action btn-sm" onclick="resetAllOffsets()">إعادة ضبط الكل (0)</button>
      </div>
      <div class="prayer-list" id="prayerList">
        <div style="text-align:center;color:var(--text-dim);padding:20px;">جاري تحميل مواقيت شاشة التلفاز...</div>
      </div>
    </div>
  </div>

  <!-- TAB 2: Quick Actions & Instant Announcement -->
  <div id="tab-control" class="tab-panel">
    <div class="card">
      <div class="card-header"><h2>⚡ أوامر فورية للشاشة</h2></div>
      <div class="btn-grid">
        <button type="button" class="btn-action" onclick="sendAction('jumuah')">🕌 خطبة الجمعة</button>
        <button type="button" class="btn-action" onclick="sendAction('blackout')">🕋 صلاة الجماعة</button>
        <button type="button" class="btn-action" onclick="sendAction('adhkar')">📿 تشغيل الأذكار</button>
        <button type="button" class="btn-action" onclick="sendAction('dismiss')">↩ الشاشة الرئيسية</button>
        <button type="button" class="btn-action" onclick="sendAction('simulateOccasion', {occasion: 'ramadan'})">🌙 محاكاة رمضان</button>
        <button type="button" class="btn-danger" onclick="sendAction('resetSimulation')">🔄 إنهاء المحاكاة</button>
      </div>
    </div>

    <div class="card">
      <div class="card-header"><h2>📢 نشر إعلان فوري في الشريط السفلي</h2></div>
      <div class="form-group">
        <label>نص الإعلان (كل سطر يظهر كإعلان مستقل):</label>
        <textarea id="quickMarquee" rows="3" placeholder="مثال: درس الجمعة اليوم بعد صلاة المغرب..."></textarea>
      </div>
      <button type="button" class="btn-gold" style="width:100%;" onclick="publishQuickAnnouncement()">
        📢 نشر الإعلان على الشاشة فوراً
      </button>
    </div>
  </div>

  <!-- TAB 3: Full Settings Form -->
  <div id="tab-settings" class="tab-panel">
    <form id="settingsForm" onsubmit="saveSettings(event)">
      <div class="card">
        <div class="card-header"><h2>🏛️ معلومات المسجد والولاية</h2></div>
        <div class="form-group">
          <label>اسم المسجد:</label>
          <input type="text" id="mosqueName" required>
        </div>
        <div class="row">
          <div class="form-group">
            <label>الولاية الجزائرية (1 - 58):</label>
            <select id="selectedWilayaCode"></select>
          </div>
          <div class="form-group">
            <label>اسم البلدية (اختياري):</label>
            <input type="text" id="selectedCommuneName" placeholder="اتركه فارغاً لمركز الولاية">
          </div>
        </div>
        <div class="form-group">
          <label>نص الشريط الإعلاني:</label>
          <textarea id="marqueeText" rows="2"></textarea>
        </div>
      </div>

      <div class="card">
        <div class="card-header"><h2>⏳ الإقامة (دقائق تأخير أو وقت ثابت HH:MM)</h2></div>
        <div class="iq-grid">
          <div class="iq-box">
            <div class="iq-title">الفجر</div>
            <label>التأخير (5-60 د):</label>
            <input type="number" id="iqFajr" min="5" max="60">
            <label style="margin-top:6px;">أو وقت ثابت (اختياري):</label>
            <input type="time" id="fixFajr">
          </div>
          <div class="iq-box">
            <div class="iq-title">الظهر</div>
            <label>التأخير (5-45 د):</label>
            <input type="number" id="iqDhuhr" min="5" max="45">
            <label style="margin-top:6px;">أو وقت ثابت (اختياري):</label>
            <input type="time" id="fixDhuhr">
          </div>
          <div class="iq-box">
            <div class="iq-title">العصر</div>
            <label>التأخير (5-45 د):</label>
            <input type="number" id="iqAsr" min="5" max="45">
            <label style="margin-top:6px;">أو وقت ثابت (اختياري):</label>
            <input type="time" id="fixAsr">
          </div>
          <div class="iq-box">
            <div class="iq-title">المغرب</div>
            <label>التأخير (3-30 د):</label>
            <input type="number" id="iqMaghrib" min="3" max="30">
            <label style="margin-top:6px;">أو وقت ثابت (اختياري):</label>
            <input type="time" id="fixMaghrib">
          </div>
          <div class="iq-box">
            <div class="iq-title">العشاء</div>
            <label>التأخير (5-45 د):</label>
            <input type="number" id="iqIsha" min="5" max="45">
            <label style="margin-top:6px;">أو وقت ثابت (اختياري):</label>
            <input type="time" id="fixIsha">
          </div>
          <div class="iq-box">
            <div class="iq-title">خطبة الجمعة</div>
            <label>المدة (15-90 د):</label>
            <input type="number" id="iqJumuah" min="15" max="90">
            <label style="margin-top:6px;">أو وقت ثابت (اختياري):</label>
            <input type="time" id="fixJumuah">
          </div>
        </div>
      </div>

      <div class="card">
        <div class="card-header"><h2>🎨 المظهر والعرض البصري</h2></div>
        <div class="row">
          <div class="form-group">
            <label>القالب البصري:</label>
            <select id="watchFaceTemplate">
              <option value="classicAstrolabe">الأسطرلاب الكلاسيكي المتوازن</option>
              <option value="modernHorizontal">الشريط الأفقي العصري</option>
              <option value="grandClock">الساعة الملكية الكبرى</option>
              <option value="traditionalMinbar">المحراب الأندلسي التقليدي</option>
            </select>
          </div>
          <div class="form-group">
            <label>الطابع اللوني:</label>
            <select id="colorTheme">
              <option value="kiswahBlack">سواد الكسوة الشريفة — OLED (الافتراضي)</option>
              <option value="royalEmerald">الزمرد الملكي الذهبي</option>
              <option value="midnightSapphire">الياقوت الأزرق الليلي</option>
              <option value="andalusianOnyx">العقيق الأندلسي الداكن</option>
            </select>
          </div>
        </div>
        <div class="row">
          <div class="form-group">
            <label>الخط القرآني للأدعية:</label>
            <select id="islamicFont">
              <option value="amiriQuran">الخط القرآني (Amiri Quran)</option>
              <option value="scheherazadeNew">خط شهرزاد المطور</option>
              <option value="amiri">خط النسخ التراثي (Amiri)</option>
              <option value="arefRuqaa">خط الرقعة الأصيل</option>
              <option value="cairo">الخط الحديث (Cairo)</option>
            </select>
          </div>
          <div class="form-group">
            <label>مقياس الشاشة:</label>
            <select id="uiScaleFactor">
              <option value="0.80">80% - صغير (720p)</option>
              <option value="0.90">90% - مدمج</option>
              <option value="1.00">100% - قياسي افتراضي</option>
              <option value="1.10">110% - كبير</option>
              <option value="1.20">120% - فائق الوضوح (4K)</option>
            </select>
          </div>
        </div>
        <div class="row">
          <div class="form-group">
            <label>مدة صلاة الجماعة (5-45 د):</label>
            <input type="number" id="blackoutDurationMinutes" min="5" max="45">
          </div>
          <div class="form-group">
            <label>مدة الأذكار (2-15 د):</label>
            <input type="number" id="adhkarDurationMinutes" min="2" max="15">
          </div>
          <div class="form-group">
            <label>تعديل الهجري (-2 إلى +2):</label>
            <input type="number" id="hijriOffsetDays" min="-2" max="2">
          </div>
        </div>
        <div class="toggle-row">
          <span>وضع الشاشة الخافتة أثناء الصلاة</span>
          <input type="checkbox" id="blackoutDimMode">
        </div>
        <div class="toggle-row">
          <span>إظهار الثواني في الساعة</span>
          <input type="checkbox" id="showSeconds">
        </div>
        <div class="toggle-row">
          <span>إظهار التاريخ الميلادي</span>
          <input type="checkbox" id="showGregorianDate">
        </div>
        <div class="toggle-row">
          <span>إظهار الإمساك والإفطار في الصيام</span>
          <input type="checkbox" id="showFastingTimes">
        </div>
      </div>

      <div class="card">
        <div class="card-header"><h2>🔒 تغيير رمز PIN (اختياري)</h2></div>
        <div class="form-group">
          <label>اتركه فارغاً للإبقاء على الرمز الحالي، أو أدخل 4 أرقام جديدة:</label>
          <input type="text" id="pinCode" maxlength="4" pattern="[0-9]{4}" placeholder="اتركه فارغاً لعدم التغيير">
        </div>
      </div>

      <button type="submit" class="btn-gold" style="width:100%;padding:15px;font-size:1.05rem;margin-bottom:20px;">
        💾 حفظ وتطبيق الإعدادات على التلفاز فوراً
      </button>
    </form>
  </div>

  <footer>
    منارة المساجد — نظام التلفاز الجزائري لمواقيت الصلاة • احفظ هذه الصفحة في المفضلة للوصول السريع
  </footer>
</div>

<div id="toast" class="toast">✓ تم تطبيق التعديل بنجاح</div>

<script>
const URL_TOKEN = "$token" || new URLSearchParams(window.location.search).get('token') || '';
if (URL_TOKEN) {
  try { localStorage.setItem('mosque_admin_token', URL_TOKEN); } catch (_) {}
}
let TOKEN = URL_TOKEN || (function(){ try { return localStorage.getItem('mosque_admin_token') || ''; } catch (_) { return ''; } })();
let SAVED_PIN = (function(){ try { return localStorage.getItem('mosque_admin_pin') || ''; } catch (_) { return ''; } })();
let CURRENT_OFFSETS = { fajr: 0, sunrise: 0, dhuhr: 0, asr: 0, maghrib: 0, isha: 0 };

const WILAYAS = [
  [1, "أدرار"], [2, "الشلف"], [3, "الأغواط"], [4, "أم البواقي"], [5, "باتنة"],
  [6, "بجاية"], [7, "بسكرة"], [8, "بشار"], [9, "البليدة"], [10, "البويرة"],
  [11, "تمنراست"], [12, "تبسة"], [13, "تلمسان"], [14, "تيارت"], [15, "تيزي وزو"],
  [16, "الجزائر العاصمة"], [17, "الجلفة"], [18, "جيجل"], [19, "سطيف"], [20, "سعيدة"],
  [21, "سكيكدة"], [22, "سيدي بلعباس"], [23, "عنابة"], [24, "قالمة"], [25, "قسنطينة"],
  [26, "المدية"], [27, "مستغانم"], [28, "المسيلة"], [29, "معسكر"], [30, "ورقلة"],
  [31, "وهران"], [32, "البيض"], [33, "إليزي"], [34, "برج بوعريريج"], [35, "بومرداس"],
  [36, "الطارف"], [37, "تندوف"], [38, "تيسمسيلت"], [39, "الوادي"], [40, "خنشلة"],
  [41, "سوق أهراس"], [42, "تيبازة"], [43, "ميلة"], [44, "عين الدفلى"], [45, "النعامة"],
  [46, "عين تموشنت"], [47, "غرداية"], [48, "غليزان"], [49, "تيميمون"], [50, "برج باجي مختار"],
  [51, "أولاد جلال"], [52, "بني عباس"], [53, "عين صالح"], [54, "عين قزام"], [55, "تقرت"],
  [56, "جانت"], [57, "المغير"], [58, "المنيعة"]
];

function authHeaders() {
  const h = { 'Content-Type': 'application/json' };
  if (TOKEN) h['X-Admin-Token'] = TOKEN;
  if (SAVED_PIN) h['X-Pin-Code'] = SAVED_PIN;
  return h;
}

function switchTab(id, btn) {
  document.querySelectorAll('.tab-panel').forEach(p => p.classList.remove('active'));
  document.querySelectorAll('.tab-btn').forEach(b => b.classList.remove('active'));
  document.getElementById('tab-' + id).classList.add('active');
  btn.classList.add('active');
}

function initWilayas() {
  const sel = document.getElementById('selectedWilayaCode');
  sel.innerHTML = WILAYAS.map(([code, name]) =>
    `<option value="\${code}">\${code} - \${name}</option>`
  ).join('');
}

function showToast(msg, isError = false) {
  const t = document.getElementById('toast');
  t.textContent = msg;
  t.className = isError ? 'toast error' : 'toast';
  t.style.display = 'block';
  clearTimeout(window._toastTimer);
  window._toastTimer = setTimeout(() => { t.style.display = 'none'; }, 3000);
}

function formatCountdown(sec) {
  if (sec <= 0) return '00:00';
  const h = Math.floor(sec / 3600);
  const m = Math.floor((sec % 3600) / 60);
  const s = sec % 60;
  if (h > 0) return `\${h}:\${m.toString().padStart(2, '0')}:\${s.toString().padStart(2, '0')}`;
  return `\${m.toString().padStart(2, '0')}:\${s.toString().padStart(2, '0')}`;
}

function renderPrayers(prayers) {
  if (!Array.isArray(prayers) || prayers.length === 0) return;
  const container = document.getElementById('prayerList');
  container.innerHTML = prayers.map(p => {
    CURRENT_OFFSETS[p.key] = p.offset || 0;
    const rowCls = p.isCurrent ? 'prayer-row current' : (p.isNext ? 'prayer-row next' : 'prayer-row');
    const tag = p.isCurrent ? '<span class="p-tag">★ الآن</span>' : (p.isNext ? '<span class="p-tag">✦ القادمة</span>' : '');
    const iqText = p.iqamah
      ? (p.fixedIqamah ? `الإقامة \${p.iqamah} (ثابت)` : `الإقامة \${p.iqamah} (+\${p.iqamahDelay} د)`)
      : 'الشروق';
    const offVal = p.offset || 0;
    const offStr = offVal === 0 ? '0 د' : (offVal > 0 ? `+\${offVal} د` : `\${offVal} د`);
    const offCls = offVal !== 0 ? 'offset-pill nonzero' : 'offset-pill';
    return `<div class="\${rowCls}">
      <div class="p-name-wrap">
        <span class="p-name">\${p.nameAr}</span>
        \${tag}
      </div>
      <div class="p-times">
        <div class="p-adhan">\${p.adhan}</div>
        <div class="p-iqamah">\${iqText}</div>
      </div>
      <div class="p-stepper">
        <button type="button" class="step-btn" onclick="adjustOffset('\${p.key}', -1)">−</button>
        <div class="\${offCls}">\${offStr}</div>
        <button type="button" class="step-btn" onclick="adjustOffset('\${p.key}', 1)">+</button>
      </div>
    </div>`;
  }).join('');
}

async function adjustOffset(prayerKey, delta) {
  const nextVal = Math.max(-60, Math.min(60, (CURRENT_OFFSETS[prayerKey] || 0) + delta));
  const updatedOffsets = { ...CURRENT_OFFSETS, [prayerKey]: nextVal };
  try {
    const res = await fetch('/api/settings', {
      method: 'POST',
      headers: authHeaders(),
      body: JSON.stringify({ token: TOKEN, pin: SAVED_PIN, settings: { offsets: updatedOffsets } })
    });
    const data = await res.json();
    if (res.ok) {
      if (data.prayers) renderPrayers(data.prayers);
      showToast(`✓ تم تحديث المعايرة (\${nextVal > 0 ? '+' + nextVal : nextVal} د)`);
      fetchStatus();
    } else {
      if (res.status === 403) document.getElementById('authBar').classList.add('show');
      showToast(data.error || 'يرجى إدخال رمز PIN أولاً', true);
    }
  } catch (e) {
    showToast('تعذر الاتصال بشاشة التلفاز', true);
  }
}

async function resetAllOffsets() {
  const zero = { fajr: 0, sunrise: 0, dhuhr: 0, asr: 0, maghrib: 0, isha: 0 };
  try {
    const res = await fetch('/api/settings', {
      method: 'POST',
      headers: authHeaders(),
      body: JSON.stringify({ token: TOKEN, pin: SAVED_PIN, settings: { offsets: zero } })
    });
    const data = await res.json();
    if (res.ok) {
      if (data.prayers) renderPrayers(data.prayers);
      showToast('✓ تمت إعادة ضبط جميع المعايرات إلى 0');
      fetchStatus();
    } else {
      if (res.status === 403) document.getElementById('authBar').classList.add('show');
      showToast(data.error || 'فشل إعادة الضبط', true);
    }
  } catch (e) {
    showToast('تعذر الاتصال بالتلفاز', true);
  }
}

async function unlockWithPin() {
  const pin = document.getElementById('loginPin').value.trim();
  if (!/^\\d{4}\$/.test(pin)) {
    showToast('أدخل 4 أرقام صحيحة', true);
    return;
  }
  SAVED_PIN = pin;
  try { localStorage.setItem('mosque_admin_pin', pin); } catch (_) {}
  const ok = await fetchSettings();
  if (ok) {
    document.getElementById('authBar').classList.remove('show');
    showToast('✓ تم فتح لوحة التحكم وحفظ الدخول');
  } else {
    showToast('رمز PIN غير صحيح', true);
  }
}

async function fetchStatus() {
  try {
    const res = await fetch('/api/status?token=' + encodeURIComponent(TOKEN));
    if (!res.ok) return;
    const data = await res.json();
    const badge = document.getElementById('tvConnectionBadge');
    badge.className = 'badge online';
    badge.textContent = '● متصل بشاشة التلفاز';
    document.getElementById('stTime').textContent = data.effectiveTime || '--:--:--';
    document.getElementById('stState').textContent = data.displayStateAr || 'الرئيسية';
    document.getElementById('stNextPrayer').textContent = data.nextPrayerAr || '--';
    document.getElementById('stCountdown').textContent = formatCountdown(data.countdownSeconds || 0);
    if (data.mosqueName) {
      document.getElementById('headerMosqueName').textContent = '🕌 ' + data.mosqueName;
    }
    if (data.hijriDate) {
      document.getElementById('headerDate').textContent =
        data.hijriDate + (data.gregorianDate ? '  •  ' + data.gregorianDate : '');
    }
    if (data.prayers) {
      renderPrayers(data.prayers);
    }
  } catch (e) {
    const badge = document.getElementById('tvConnectionBadge');
    badge.className = 'badge offline';
    badge.textContent = '● غير متصل بالتلفاز';
  }
}

async function fetchSettings() {
  try {
    const res = await fetch('/api/settings?token=' + encodeURIComponent(TOKEN), {
      headers: authHeaders()
    });
    if (res.status === 403) {
      document.getElementById('authBar').classList.add('show');
      return false;
    }
    if (!res.ok) return false;
    document.getElementById('authBar').classList.remove('show');
    const { settings } = await res.json();
    if (!settings) return false;

    document.getElementById('mosqueName').value = settings.mosqueName || '';
    document.getElementById('marqueeText').value = settings.marqueeText || '';
    document.getElementById('quickMarquee').value = settings.marqueeText || '';
    document.getElementById('selectedWilayaCode').value = settings.selectedWilayaCode || 16;
    document.getElementById('selectedCommuneName').value = settings.selectedCommuneName || '';

    if (settings.iqamahDelays) {
      const iq = settings.iqamahDelays;
      const ft = iq.fixedTimes || {};
      document.getElementById('iqFajr').value = iq.fajr || 20;
      document.getElementById('iqDhuhr').value = iq.dhuhr || 15;
      document.getElementById('iqAsr').value = iq.asr || 15;
      document.getElementById('iqMaghrib').value = iq.maghrib || 5;
      document.getElementById('iqIsha').value = iq.isha || 15;
      document.getElementById('iqJumuah').value = iq.jumuah || 40;
      document.getElementById('fixFajr').value = ft.fajr || '';
      document.getElementById('fixDhuhr').value = ft.dhuhr || '';
      document.getElementById('fixAsr').value = ft.asr || '';
      document.getElementById('fixMaghrib').value = ft.maghrib || '';
      document.getElementById('fixIsha').value = ft.isha || '';
      document.getElementById('fixJumuah').value = ft.jumuah || '';
    }

    if (settings.offsets) {
      CURRENT_OFFSETS = { ...CURRENT_OFFSETS, ...settings.offsets };
    }

    document.getElementById('blackoutDurationMinutes').value = settings.blackoutDurationMinutes || 20;
    document.getElementById('blackoutDimMode').checked = !!settings.blackoutDimMode;
    document.getElementById('adhkarDurationMinutes').value = settings.adhkarDurationMinutes || 7;
    document.getElementById('hijriOffsetDays').value = settings.hijriOffsetDays || 0;

    document.getElementById('watchFaceTemplate').value = settings.watchFaceTemplate || 'classicAstrolabe';
    document.getElementById('colorTheme').value = settings.colorTheme || 'kiswahBlack';
    document.getElementById('islamicFont').value = settings.islamicFont || 'amiriQuran';
    document.getElementById('uiScaleFactor').value = (settings.uiScaleFactor || 1.0).toFixed(2);
    document.getElementById('showSeconds').checked = settings.showSeconds !== false;
    document.getElementById('showGregorianDate').checked = settings.showGregorianDate !== false;
    document.getElementById('showFastingTimes').checked = settings.showFastingTimes !== false;
    return true;
  } catch (e) {
    console.error('Settings fetch error', e);
    return false;
  }
}

async function publishQuickAnnouncement() {
  const txt = document.getElementById('quickMarquee').value.trim();
  try {
    const res = await fetch('/api/settings', {
      method: 'POST',
      headers: authHeaders(),
      body: JSON.stringify({ token: TOKEN, pin: SAVED_PIN, settings: { marqueeText: txt } })
    });
    const data = await res.json();
    if (res.ok) {
      document.getElementById('marqueeText').value = txt;
      showToast('✓ تم نشر الإعلان على شاشة المسجد فوراً');
    } else {
      if (res.status === 403) document.getElementById('authBar').classList.add('show');
      showToast(data.error || 'فشل نشر الإعلان', true);
    }
  } catch (e) {
    showToast('تعذر الاتصال بالتلفاز', true);
  }
}

async function sendAction(action, extra = {}) {
  try {
    const res = await fetch('/api/action', {
      method: 'POST',
      headers: authHeaders(),
      body: JSON.stringify({ action, token: TOKEN, pin: SAVED_PIN, ...extra })
    });
    const data = await res.json();
    if (res.ok) {
      showToast(data.message || 'تم تنفيذ الأمر');
      fetchStatus();
    } else {
      if (res.status === 403) document.getElementById('authBar').classList.add('show');
      showToast(data.error || 'فشل تنفيذ الأمر', true);
    }
  } catch (e) {
    showToast('تعذر الاتصال بالشاشة', true);
  }
}

async function saveSettings(e) {
  e.preventDefault();
  const fixedTimes = {};
  [['fajr','fixFajr'],['dhuhr','fixDhuhr'],['asr','fixAsr'],['maghrib','fixMaghrib'],['isha','fixIsha'],['jumuah','fixJumuah']].forEach(([k, id]) => {
    const v = document.getElementById(id).value.trim();
    if (v) fixedTimes[k] = v;
  });

  const newPin = document.getElementById('pinCode').value.trim();
  const settingsPayload = {
    mosqueName: document.getElementById('mosqueName').value.trim(),
    marqueeText: document.getElementById('marqueeText').value.trim(),
    selectedWilayaCode: parseInt(document.getElementById('selectedWilayaCode').value, 10),
    selectedCommuneName: document.getElementById('selectedCommuneName').value.trim() || null,
    blackoutDurationMinutes: parseInt(document.getElementById('blackoutDurationMinutes').value, 10),
    blackoutDimMode: document.getElementById('blackoutDimMode').checked,
    adhkarDurationMinutes: parseInt(document.getElementById('adhkarDurationMinutes').value, 10),
    hijriOffsetDays: parseInt(document.getElementById('hijriOffsetDays').value, 10),
    watchFaceTemplate: document.getElementById('watchFaceTemplate').value,
    colorTheme: document.getElementById('colorTheme').value,
    islamicFont: document.getElementById('islamicFont').value,
    uiScaleFactor: parseFloat(document.getElementById('uiScaleFactor').value),
    showSeconds: document.getElementById('showSeconds').checked,
    showGregorianDate: document.getElementById('showGregorianDate').checked,
    showFastingTimes: document.getElementById('showFastingTimes').checked,
    iqamahDelays: {
      fajr: parseInt(document.getElementById('iqFajr').value, 10),
      dhuhr: parseInt(document.getElementById('iqDhuhr').value, 10),
      asr: parseInt(document.getElementById('iqAsr').value, 10),
      maghrib: parseInt(document.getElementById('iqMaghrib').value, 10),
      isha: parseInt(document.getElementById('iqIsha').value, 10),
      jumuah: parseInt(document.getElementById('iqJumuah').value, 10),
      fixedTimes: fixedTimes,
    },
    offsets: CURRENT_OFFSETS
  };
  if (newPin) settingsPayload.pinCode = newPin;

  try {
    const res = await fetch('/api/settings', {
      method: 'POST',
      headers: authHeaders(),
      body: JSON.stringify({ token: TOKEN, pin: SAVED_PIN, settings: settingsPayload })
    });
    const data = await res.json();
    if (res.ok) {
      if (newPin) {
        SAVED_PIN = newPin;
        try { localStorage.setItem('mosque_admin_pin', newPin); } catch (_) {}
        document.getElementById('pinCode').value = '';
      }
      if (data.prayers) renderPrayers(data.prayers);
      document.getElementById('quickMarquee').value = settingsPayload.marqueeText;
      showToast('✓ تم حفظ الإعدادات وتحديث شاشة المسجد بنجاح');
      fetchStatus();
    } else {
      if (res.status === 403) document.getElementById('authBar').classList.add('show');
      showToast(data.error || 'فشل حفظ الإعدادات', true);
    }
  } catch (e) {
    showToast('تعذر الاتصال بالشاشة للحفظ', true);
  }
}

initWilayas();
fetchSettings();
fetchStatus();
setInterval(fetchStatus, 3000);
</script>
</body>
</html>''';
  }
}
