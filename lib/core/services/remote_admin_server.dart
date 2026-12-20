import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';

import '../providers/display_provider.dart';
import 'remote_admin_dashboard_html.dart';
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
    throw SocketException(
      'Failed to bind RemoteAdminServer after $maxAttempts attempts starting at port $port',
    );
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
            'Access-Control-Allow-Headers':
                'Origin, Content-Type, Authorization, X-Admin-Token, X-Pin-Code',
          });
        }
        final response = await innerHandler(request);
        return response.change(headers: {
          'Access-Control-Allow-Origin': '*',
          'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
          'Access-Control-Allow-Headers':
              'Origin, Content-Type, Authorization, X-Admin-Token, X-Pin-Code',
        });
      };
    };
  }

  void _recordFailedPin() {
    _failedPinAttempts++;
    if (_failedPinAttempts >= 5) {
      _pinLockoutUntil = DateTime.now().add(const Duration(seconds: 60));
      debugPrint(
        'RemoteAdminServer: PIN locked out for 60 seconds after 5 failed attempts.',
      );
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
      final html = buildRemoteAdminDashboardHtml(token);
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

    // ── API: Communes for Wilaya ─────────────────────────────────────────────
    router.get('/api/communes', (Request request) async {
      final wilayaParam = request.url.queryParameters['wilaya'];
      final wilayaCode = int.tryParse(wilayaParam ?? '') ??
          displayProvider.settings.selectedWilayaCode;
      final clamped = wilayaCode.clamp(1, 58);
      try {
        final communes = await displayProvider.getCommunesForWilaya(clamped);
        return Response.ok(
          json.encode({
            'wilayaCode': clamped,
            'communes': communes
                .map((c) => {
                      'code': c.code,
                      'nameAr': c.nameAr,
                      'nameFr': c.nameFr,
                    })
                .toList(),
          }),
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      } catch (e) {
        return Response.ok(
          json.encode({
            'wilayaCode': clamped,
            'communes': <Map<String, dynamic>>[],
          }),
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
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
            blackoutDurationMinutes:
                (settingsMap['blackoutDurationMinutes'] as num?)?.toInt(),
            blackoutDimMode: settingsMap['blackoutDimMode'] as bool?,
            adhkarDurationMinutes:
                (settingsMap['adhkarDurationMinutes'] as num?)?.toInt(),
            showSeconds: settingsMap['showSeconds'] as bool?,
            showGregorianDate: settingsMap['showGregorianDate'] as bool?,
            showFastingTimes: settingsMap['showFastingTimes'] as bool?,
            watchFaceTemplate: settingsMap['watchFaceTemplate'] as String?,
            colorTheme: settingsMap['colorTheme'] as String?,
            islamicFont: settingsMap['islamicFont'] as String?,
            tickerCategory: settingsMap['tickerCategory'] as String?,
            uiScaleFactor: (settingsMap['uiScaleFactor'] as num?)?.toDouble(),
            iqamahDelays: settingsMap['iqamahDelays'] != null
                ? IqamahDelays.fromJson(
                    settingsMap['iqamahDelays'] as Map<String, dynamic>,
                  )
                : null,
            offsets: settingsMap['offsets'] != null
                ? PrayerOffsets.fromJson(
                    settingsMap['offsets'] as Map<String, dynamic>,
                  )
                : null,
          );

          final wilayaChanged = current.selectedWilayaCode != updated.selectedWilayaCode;
          final communeChanged =
              current.selectedCommuneCode != updated.selectedCommuneCode;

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
}
