import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import '../../data/models/prayer_schedule.dart';
import '../../data/models/mosque_settings.dart';
import '../../data/models/commune.dart';
import '../../data/repositories/prayer_repository.dart';
import '../../data/repositories/settings_repository.dart';
import '../../domain/calculation/hijri_calculator.dart';
import '../../domain/occasions/islamic_occasions_engine.dart';
import '../services/remote_admin_server.dart';

/// Display states the TV cycles through during a prayer day.
enum DisplayState {
  standard, // Clock, prayer cards, countdown gauge, ticker
  adhanAlert, // Prayer time entered — visual pulse
  iqamahCountdown, // Counting down to Iqamah start
  salatBlackout, // Congregational prayer in progress — screen blackout
  postSalatAdhkar, // 7-min post-prayer Adhkar carousel
  jumuahKhutbah, // Friday Khutbah & reverence mode (dedicated lifecycle)
}

/// Central state provider for the mosque display app.
/// Manages prayer schedule, current time, display state transitions,
/// settings, and Hijri date.
class DisplayProvider extends ChangeNotifier {
  final IPrayerRepository _prayerRepo;
  final DateTime Function() _clock;

  // ── Remote Administration Server ───────────────────────────────────────────
  RemoteAdminServer? _remoteAdminServer;

  // ── State ──────────────────────────────────────────────────────────────────
  MosqueSettings _settings;
  PrayerSchedule? _todaySchedule;
  DateTime? _loadedScheduleDate;
  bool _isReloadingForDateChange = false;
  Commune? _activeCommune;
  DisplayState _displayState = DisplayState.standard;
  Prayer? _activePrayer;
  Duration _iqamahRemaining = Duration.zero;
  Duration _jumuahRemaining = Duration.zero;
  Duration _blackoutRemaining = Duration.zero;
  Duration _adhkarRemaining = Duration.zero;
  String _hijriDate = '';
  String _gregorianDate = '';
  bool _isLoading = true;
  String? _error;

  // On-demand Adhkar shortcut (D-pad menu trigger)
  bool _adhkarShortcutActive = false;

  // ── Simulation / Testing State ──────────────────────────────────────────────
  bool _isSimulationActive = false;
  bool _isManualStateSimulated = false;
  DateTime? _simulatedDate;
  DateTime? _simulatedAnchorTime;
  DateTime? _simulationStartedAt;
  OccasionType? _activeSimulatedOccasion;

  DisplayProvider({
    required IPrayerRepository prayerRepo,
    MosqueSettings? initialSettings,
    DateTime Function()? clock,
  })  : _prayerRepo = prayerRepo,
        _clock = clock ?? DateTime.now,
        _settings = initialSettings ?? const MosqueSettings();

  // ── Getters ────────────────────────────────────────────────────────────────
  IPrayerRepository get prayerRepo => _prayerRepo;
  MosqueSettings get settings => _settings;
  PrayerSchedule? get todaySchedule => _todaySchedule;
  Commune? get activeCommune => _activeCommune;
  DisplayState get displayState => _displayState;
  Prayer? get activePrayer => _activePrayer;
  Duration get iqamahRemaining => _iqamahRemaining;
  Duration get jumuahRemaining => _jumuahRemaining;
  Duration get blackoutRemaining => _blackoutRemaining;
  Duration get adhkarRemaining => _adhkarRemaining;
  bool get isFriday =>
      effectiveDate.weekday == DateTime.friday ||
      _activeSimulatedOccasion == OccasionType.friday;
  bool get isJumuahActive => isFriday && _activePrayer == Prayer.dhuhr;
  String get hijriDate => _hijriDate;
  String get gregorianDate => _gregorianDate;
  bool get isLoading => _isLoading;
  String? get error => _error;
  bool get adhkarShortcutActive => _adhkarShortcutActive;
  bool get isSimulationActive => _isSimulationActive;

  // Remote Admin Server Getters
  RemoteAdminServer? get remoteAdminServer => _remoteAdminServer;
  String? get remoteAdminUrl => _remoteAdminServer?.pairingUrl;
  String? get remoteAdminDirectUrl => _remoteAdminServer?.directUrl;
  String? get remoteAdminIp => _remoteAdminServer?.localIp;
  int? get remoteAdminPort => _remoteAdminServer?.activePort;
  bool get isRemoteAdminRunning => _remoteAdminServer?.isRunning ?? false;

  /// Effective date-time currently active, using the device's local wall-clock time.
  /// Using local time avoids ±1h+ shifts on offline Android TV boxes whose system
  /// timezone differs from UTC+1 after manual clock configuration.
  /// When simulation is active, anchors to the simulated representative time
  /// and ticks synchronously second-by-second for live TV inspection.
  DateTime get effectiveDate {
    if (_simulatedDate != null) {
      final base = _simulatedAnchorTime ?? _simulatedDate!;
      final elapsed = _simulationStartedAt != null
          ? _clock().difference(_simulationStartedAt!)
          : Duration.zero;
      return base.add(elapsed);
    }
    return _clock();
  }

  OccasionType? get activeSimulatedOccasion => _activeSimulatedOccasion;

  Future<List<Commune>> getCommunesForWilaya(int wilayaCode) {
    return _prayerRepo.getCommunesForWilaya(wilayaCode);
  }

  List<IslamicOccasion> get activeOccasions {
    final list = IslamicOccasionsEngine.getOccasions(
      effectiveDate,
      hijriOffsetDays: _settings.hijriOffsetDays,
    );
    if (_activeSimulatedOccasion != null) {
      final idx = list.indexWhere((o) => o.type == _activeSimulatedOccasion);
      if (idx > 0) {
        final occ = list.removeAt(idx);
        list.insert(0, occ);
      } else if (idx == -1) {
        final occ = IslamicOccasionsEngine.getOccasionForType(
          _activeSimulatedOccasion!,
          date: effectiveDate,
          hijriOffsetDays: _settings.hijriOffsetDays,
        );
        list.insert(0, occ);
      }
    }
    return list;
  }

  IslamicOccasion? get primaryOccasion {
    final list = activeOccasions;
    return list.isNotEmpty ? list.first : null;
  }

  bool get isRamadan {
    if (_activeSimulatedOccasion == OccasionType.ramadan) return true;
    final hijri = HijriCalculator.calculate(
      gregorianDate: effectiveDate,
      offsetDays: _settings.hijriOffsetDays,
    );
    return hijri.month == 9;
  }

  bool get isEid {
    if (_activeSimulatedOccasion == OccasionType.eidFitr ||
        _activeSimulatedOccasion == OccasionType.eidAdha) {
      return true;
    }
    return activeOccasions.any(
      (o) => o.type == OccasionType.eidFitr || o.type == OccasionType.eidAdha,
    );
  }

  bool get isFastingDay {
    if (isRamadan) return true;
    return activeOccasions.any(
      (o) => o.type == OccasionType.arafah || o.type == OccasionType.ashura,
    );
  }

  DateTime? get imsakTime => _todaySchedule?.imsak;
  DateTime? get iftarTime => _todaySchedule?.iftar;
  DateTime? get eidPrayerTime => _todaySchedule?.eidPrayer;

  List<String> get occasionDuas {
    final list = activeOccasions;
    final results = <String>[];
    for (final occ in list) {
      results.addAll(occ.duasAr);
    }
    return results;
  }

  // ── Init ───────────────────────────────────────────────────────────────────
  Future<void> init({bool? autoRecoverWallClock}) async {
    await _loadTodaySchedule();
    _refreshHijriDate();
    final isTest = !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');
    final shouldRecover = autoRecoverWallClock ?? !isTest;
    if (shouldRecover) {
      recoverWallClockState();
    }
    if (_settings.remoteAdminEnabled) {
      await _startRemoteAdminServer();
    }
  }

  Future<void> _startRemoteAdminServer() async {
    try {
      final persistedToken = await SettingsRepository.loadAdminToken();
      _remoteAdminServer = RemoteAdminServer(
        displayProvider: this,
        port: _settings.remoteAdminPort,
        sessionToken: persistedToken,
      );
      if (persistedToken == null) {
        await SettingsRepository.saveAdminToken(_remoteAdminServer!.sessionToken);
      }
      await _remoteAdminServer?.start();
      notifyListeners();
    } catch (e) {
      debugPrint('Failed to start remote admin server: $e');
    }
  }

  Future<void> startRemoteAdminServer({int? port, bool persist = true}) async {
    await stopRemoteAdminServer(persist: false);
    try {
      final targetPort = port ?? _settings.remoteAdminPort;
      if (persist && (!_settings.remoteAdminEnabled || _settings.remoteAdminPort != targetPort)) {
        _settings = _settings.copyWith(
          remoteAdminEnabled: true,
          remoteAdminPort: targetPort,
        );
        try {
          await SettingsRepository.save(_settings);
        } catch (_) {}
      }
      final persistedToken = await SettingsRepository.loadAdminToken();
      _remoteAdminServer = RemoteAdminServer(
        displayProvider: this,
        port: targetPort,
        sessionToken: persistedToken,
      );
      if (persistedToken == null) {
        await SettingsRepository.saveAdminToken(_remoteAdminServer!.sessionToken);
      }
      await _remoteAdminServer?.start();
      notifyListeners();
    } catch (e) {
      debugPrint('Failed to start remote admin server: $e');
    }
  }

  Future<void> stopRemoteAdminServer({bool persist = true}) async {
    if (persist && _settings.remoteAdminEnabled) {
      _settings = _settings.copyWith(remoteAdminEnabled: false);
      try {
        await SettingsRepository.save(_settings);
      } catch (_) {}
    }
    await _remoteAdminServer?.stop();
    _remoteAdminServer = null;
    notifyListeners();
  }

  /// Regenerates the session token for remote admin and persists it.
  void regenerateRemoteAdminToken() {
    _remoteAdminServer?.regenerateToken();
    final newToken = _remoteAdminServer?.sessionToken;
    if (newToken != null) {
      unawaited(SettingsRepository.saveAdminToken(newToken));
    }
    notifyListeners();
  }

  /// Forces dynamic re-resolution of the local LAN IP on the remote admin server.
  Future<void> refreshRemoteAdminIp() async {
    if (_remoteAdminServer != null) {
      await _remoteAdminServer!.refreshLocalIp();
      notifyListeners();
    }
  }

  Prayer? _dismissedPrayer;

  /// Performs cold-boot wall-clock recovery: if device time falls within an
  /// active Friday Khutbah, Iqamah countdown, Salat Blackout, or Post-Salat Adhkar window,
  /// transitions into that state upon initialization rather than defaulting to standard.
  void recoverWallClockState([DateTime? targetTime]) {
    final schedule = _todaySchedule;
    if (schedule == null) return;
    final now = targetTime ?? effectiveDate;

    for (final prayer in Prayer.values) {
      if (!prayer.isSalat) continue;
      if (prayer == _dismissedPrayer) continue;

      final scheduleTime = schedule.getTime(prayer);
      final pTime = DateTime(
        now.year,
        now.month,
        now.day,
        scheduleTime.hour,
        scheduleTime.minute,
        scheduleTime.second,
      );
      final isJumuah = (targetTime != null
              ? (targetTime.weekday == DateTime.friday ||
                  _activeSimulatedOccasion == OccasionType.friday)
              : isFriday) &&
          prayer == Prayer.dhuhr;
      final delayMinutes = _settings.iqamahDelays.getDelayFor(prayer, isFriday: isJumuah);
      final iqamahTime = pTime.add(Duration(minutes: delayMinutes));
      final blackoutTime = iqamahTime.add(Duration(minutes: _settings.blackoutDurationMinutes));
      final adhkarTime = blackoutTime.add(Duration(minutes: _settings.adhkarDurationMinutes));

      // 1. Adhan Alert window: within [pTime - 30s, pTime + 90s)
      if (now.isAfter(pTime.subtract(const Duration(seconds: 30))) &&
          now.isBefore(pTime.add(const Duration(seconds: 90)))) {
        _activePrayer = prayer;
        _displayState = DisplayState.adhanAlert;
        return;
      }

      // 2. Iqamah countdown / Friday Khutbah window: [pTime + 90s, iqamahTime)
      if (now.isAfter(pTime.add(const Duration(seconds: 89))) &&
          now.isBefore(iqamahTime)) {
        _activePrayer = prayer;
        if (isJumuah) {
          _displayState = DisplayState.jumuahKhutbah;
          _jumuahRemaining = iqamahTime.difference(now);
          if (_jumuahRemaining.isNegative) _jumuahRemaining = Duration.zero;
        } else {
          _displayState = DisplayState.iqamahCountdown;
          _iqamahRemaining = iqamahTime.difference(now);
          if (_iqamahRemaining.isNegative) _iqamahRemaining = Duration.zero;
        }
        return;
      }

      // 3. Salat Blackout window: [iqamahTime, blackoutTime)
      if ((now.isAtSameMomentAs(iqamahTime) || now.isAfter(iqamahTime)) &&
          now.isBefore(blackoutTime)) {
        _activePrayer = prayer;
        _displayState = DisplayState.salatBlackout;
        _blackoutRemaining = blackoutTime.difference(now);
        if (_blackoutRemaining.isNegative) _blackoutRemaining = Duration.zero;
        return;
      }

      // 4. Post-Salat Adhkar window: [blackoutTime, adhkarTime)
      if ((now.isAtSameMomentAs(blackoutTime) || now.isAfter(blackoutTime)) &&
          now.isBefore(adhkarTime)) {
        _activePrayer = prayer;
        _displayState = DisplayState.postSalatAdhkar;
        _adhkarRemaining = adhkarTime.difference(now);
        if (_adhkarRemaining.isNegative) _adhkarRemaining = Duration.zero;
        return;
      }
    }
  }

  Future<void> _loadTodaySchedule() async {
    _isLoading = true;
    _error = null;
    notifyListeners();
    try {
      final now = effectiveDate;
      if (_settings.selectedCommuneCode != null) {
        _activeCommune = await _prayerRepo.getCommuneByCode(_settings.selectedCommuneCode!);
      } else {
        _activeCommune = null;
      }

      _todaySchedule = await _prayerRepo.getPrayerTimes(
        wilayaCode: _settings.selectedWilayaCode,
        commune: _activeCommune,
        date: now,
        offsets: _settings.offsets,
      );
      _loadedScheduleDate = DateTime(now.year, now.month, now.day);
    } catch (e) {
      _error = e.toString();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  void _refreshHijriDate() {
    final now = effectiveDate;
    final hijri = HijriCalculator.calculate(
      gregorianDate: now,
      offsetDays: _settings.hijriOffsetDays,
    );
    _hijriDate = hijri.fullFormattedAr;
    _gregorianDate = HijriCalculator.formatGregorian(now);
    notifyListeners();
  }

  // ── Tick (called by timer, once per second) ────────────────────────────────
  void tick() {
    final now = effectiveDate;
    // Calendar date change (midnight crossover, skipped :00 tick, or offline clock fix)
    if (_loadedScheduleDate != null &&
        (_loadedScheduleDate!.year != now.year ||
            _loadedScheduleDate!.month != now.month ||
            _loadedScheduleDate!.day != now.day) &&
        !_isReloadingForDateChange) {
      _isReloadingForDateChange = true;
      _dismissedPrayer = null;
      _loadTodaySchedule().whenComplete(() {
        _isReloadingForDateChange = false;
        _refreshHijriDate();
      });
    }
    _evaluateStateTransitions(now);
    notifyListeners();
  }

  void _evaluateStateTransitions(DateTime now) {
    if (_isManualStateSimulated) {
      // In manual simulation mode, decrement simulated timers
      switch (_displayState) {
        case DisplayState.iqamahCountdown:
          if (_iqamahRemaining.inSeconds > 0) {
            _iqamahRemaining -= const Duration(seconds: 1);
            if (_iqamahRemaining.inSeconds <= 0) {
              _blackoutRemaining =
                  Duration(minutes: _settings.blackoutDurationMinutes);
              _displayState = DisplayState.salatBlackout;
            }
          } else {
            _blackoutRemaining =
                Duration(minutes: _settings.blackoutDurationMinutes);
            _displayState = DisplayState.salatBlackout;
          }
          break;
        case DisplayState.jumuahKhutbah:
          if (_jumuahRemaining.inSeconds > 0) {
            _jumuahRemaining -= const Duration(seconds: 1);
            if (_jumuahRemaining.inSeconds <= 0) {
              _blackoutRemaining =
                  Duration(minutes: _settings.blackoutDurationMinutes);
              _displayState = DisplayState.salatBlackout;
            }
          } else {
            _blackoutRemaining =
                Duration(minutes: _settings.blackoutDurationMinutes);
            _displayState = DisplayState.salatBlackout;
          }
          break;
        case DisplayState.salatBlackout:
          if (_blackoutRemaining.inSeconds > 0) {
            _blackoutRemaining -= const Duration(seconds: 1);
            if (_blackoutRemaining.inSeconds <= 0) {
              _adhkarRemaining =
                  Duration(minutes: _settings.adhkarDurationMinutes);
              _displayState = DisplayState.postSalatAdhkar;
            }
          } else {
            _adhkarRemaining =
                Duration(minutes: _settings.adhkarDurationMinutes);
            _displayState = DisplayState.postSalatAdhkar;
          }
          break;
        case DisplayState.postSalatAdhkar:
          if (_adhkarRemaining.inSeconds > 0) {
            _adhkarRemaining -= const Duration(seconds: 1);
            if (_adhkarRemaining.inSeconds <= 0) {
              _dismissAdhkar();
            }
          } else {
            _dismissAdhkar();
          }
          break;
        default:
          break;
      }
      return;
    }

    final schedule = _todaySchedule;
    if (schedule == null) return;

    switch (_displayState) {
      case DisplayState.standard:
        _checkForAdhanEntry(schedule, now);
        break;
      case DisplayState.adhanAlert:
        _checkAdhanToIqamah(schedule, now);
        break;
      case DisplayState.iqamahCountdown:
        _tickIqamah(now);
        break;
      case DisplayState.jumuahKhutbah:
        _tickJumuah(now);
        break;
      case DisplayState.salatBlackout:
        _tickBlackout(now);
        break;
      case DisplayState.postSalatAdhkar:
        _tickAdhkar(now);
        break;
    }
  }

  void _checkForAdhanEntry(PrayerSchedule schedule, DateTime now) {
    for (final prayer in Prayer.values) {
      if (!prayer.isSalat) continue;
      final pTime = schedule.getTime(prayer);
      // Within ±30 seconds of prayer time
      if ((now.difference(pTime).inSeconds).abs() <= 30 &&
          now.isAfter(pTime.subtract(const Duration(seconds: 30)))) {
        _dismissedPrayer = null;
        _activePrayer = prayer;
        _displayState = DisplayState.adhanAlert;
        return;
      }
    }
  }

  void _checkAdhanToIqamah(PrayerSchedule schedule, DateTime now) {
    final prayer = _activePrayer;
    if (prayer == null) return;
    final pTime = schedule.getTime(prayer);
    // After 90 sec Adhan display, switch to Jumu'ah Khutbah mode on Friday Dhuhr,
    // or standard Iqamah countdown for other prayers.
    if (now.isAfter(pTime.add(const Duration(seconds: 90)))) {
      if (isFriday && prayer == Prayer.dhuhr) {
        final jumuahDelay = Duration(
          minutes: _settings.iqamahDelays.getDelayFor(prayer, isFriday: true),
        );
        final iqamahTime = pTime.add(jumuahDelay);
        _jumuahRemaining = iqamahTime.difference(now);
        if (_jumuahRemaining.isNegative) _jumuahRemaining = Duration.zero;
        _displayState = DisplayState.jumuahKhutbah;
      } else {
        final iqamahDelay = Duration(minutes: _settings.iqamahDelays.getDelayFor(prayer));
        final iqamahTime = pTime.add(iqamahDelay);
        _iqamahRemaining = iqamahTime.difference(now);
        if (_iqamahRemaining.isNegative) _iqamahRemaining = Duration.zero;
        _displayState = DisplayState.iqamahCountdown;
      }
    }
  }

  void _tickIqamah(DateTime now) {
    final prayer = _activePrayer;
    if (prayer == null) return;
    final schedule = _todaySchedule!;
    final pTime = schedule.getTime(prayer);
    final iqamahDelay = Duration(minutes: _settings.iqamahDelays.getDelayFor(prayer));
    final iqamahTime = pTime.add(iqamahDelay);
    _iqamahRemaining = iqamahTime.difference(now);
    if (_iqamahRemaining.isNegative || _iqamahRemaining == Duration.zero) {
      _iqamahRemaining = Duration.zero;
      _blackoutRemaining =
          Duration(minutes: _settings.blackoutDurationMinutes);
      _displayState = DisplayState.salatBlackout;
    }
  }

  void _tickJumuah(DateTime now) {
    final prayer = _activePrayer;
    if (prayer == null) return;
    final schedule = _todaySchedule;
    if (schedule == null) return;
    final pTime = schedule.getTime(prayer);
    final jumuahDelay = Duration(
      minutes: _settings.iqamahDelays.getDelayFor(prayer, isFriday: true),
    );
    final iqamahTime = pTime.add(jumuahDelay);
    _jumuahRemaining = iqamahTime.difference(now);
    if (_jumuahRemaining.isNegative || _jumuahRemaining == Duration.zero) {
      _jumuahRemaining = Duration.zero;
      _blackoutRemaining =
          Duration(minutes: _settings.blackoutDurationMinutes);
      _displayState = DisplayState.salatBlackout;
    }
  }

  void _tickBlackout(DateTime now) {
    if (_blackoutRemaining.inSeconds > 0) {
      _blackoutRemaining -= const Duration(seconds: 1);
      if (_blackoutRemaining.inSeconds <= 0) {
        _adhkarRemaining = Duration(minutes: _settings.adhkarDurationMinutes);
        _displayState = DisplayState.postSalatAdhkar;
      }
    } else {
      _adhkarRemaining = Duration(minutes: _settings.adhkarDurationMinutes);
      _displayState = DisplayState.postSalatAdhkar;
    }
  }

  void _tickAdhkar(DateTime now) {
    if (_adhkarRemaining.inSeconds > 0) {
      _adhkarRemaining -= const Duration(seconds: 1);
      if (_adhkarRemaining.inSeconds <= 0) {
        _dismissAdhkar();
      }
    } else {
      _dismissAdhkar();
    }
  }

  // ── Public Actions ─────────────────────────────────────────────────────────

  /// D-pad shortcut: trigger Adhkar on demand.
  void triggerAdhkarOnDemand() {
    _activePrayer = null;
    _adhkarShortcutActive = true;
    _adhkarRemaining = Duration(minutes: _settings.adhkarDurationMinutes);
    _displayState = DisplayState.postSalatAdhkar;
    notifyListeners();
  }

  /// D-pad Back: dismiss Adhkar early.
  void dismissAdhkar() {
    _dismissAdhkar();
  }

  /// Begins congregational prayer blackout immediately (e.g. when Imam starts prayer early).
  void enterBlackout() {
    _iqamahRemaining = Duration.zero;
    _jumuahRemaining = Duration.zero;
    _blackoutRemaining = Duration(minutes: _settings.blackoutDurationMinutes);
    _displayState = DisplayState.salatBlackout;
    notifyListeners();
  }

  /// Dismisses any active prayer state (Adhan alert, Iqamah countdown, Blackout, Adhkar)
  /// and returns to the standard dashboard view.
  void dismissActiveState() {
    if (_isSimulationActive) {
      _isSimulationActive = false;
      _isManualStateSimulated = false;
      _simulatedDate = null;
      _simulatedAnchorTime = null;
      _simulationStartedAt = null;
      _activeSimulatedOccasion = null;
      _displayState = DisplayState.standard;
      _activePrayer = null;
      _iqamahRemaining = Duration.zero;
      _jumuahRemaining = Duration.zero;
      _blackoutRemaining = Duration.zero;
      _adhkarRemaining = Duration.zero;
      notifyListeners();
      _loadTodaySchedule().then((_) => _refreshHijriDate());
      return;
    }
    _dismissedPrayer = _activePrayer;
    _adhkarShortcutActive = false;
    _iqamahRemaining = Duration.zero;
    _jumuahRemaining = Duration.zero;
    _blackoutRemaining = Duration.zero;
    _adhkarRemaining = Duration.zero;
    _activePrayer = null;
    _displayState = DisplayState.standard;
    notifyListeners();
  }

  void _dismissAdhkar() {
    _dismissedPrayer = _activePrayer;
    _adhkarShortcutActive = false;
    _adhkarRemaining = Duration.zero;
    _activePrayer = null;
    _displayState = DisplayState.standard;
    notifyListeners();
  }

  Future<void> _settingsUpdateQueue = Future.value();

  /// Update settings (from settings screen or remote admin) and reload.
  /// When only fine offsets or display options change, preserves in-memory schedule
  /// without triggering full-screen loading spinners.
  /// All calls are serialized sequentially to prevent concurrent update corruption.
  Future<void> updateSettings(MosqueSettings newSettings, {bool reloadSchedule = false}) {
    final completer = Completer<void>();
    _settingsUpdateQueue = _settingsUpdateQueue.then((_) async {
      try {
        await _performUpdateSettings(newSettings, reloadSchedule: reloadSchedule);
        completer.complete();
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  Future<void> _performUpdateSettings(MosqueSettings newSettings, {bool reloadSchedule = false}) async {
    final wilayaChanged = _settings.selectedWilayaCode != newSettings.selectedWilayaCode;
    final communeChanged = _settings.selectedCommuneCode != newSettings.selectedCommuneCode;
    final hijriChanged = _settings.hijriOffsetDays != newSettings.hijriOffsetDays;
    final offsetsChanged = _settings.offsets != newSettings.offsets;
    final remoteAdminChanged = _settings.remoteAdminEnabled != newSettings.remoteAdminEnabled ||
        _settings.remoteAdminPort != newSettings.remoteAdminPort;

    _settings = newSettings;

    if (wilayaChanged || communeChanged || reloadSchedule) {
      await _loadTodaySchedule();
    } else if (offsetsChanged && _todaySchedule != null) {
      final now = effectiveDate;
      _todaySchedule = await _prayerRepo.getPrayerTimes(
        wilayaCode: _settings.selectedWilayaCode,
        commune: _activeCommune,
        date: now,
        offsets: _settings.offsets,
      );
    }

    if (hijriChanged) {
      _refreshHijriDate();
    }

    if (remoteAdminChanged) {
      if (newSettings.remoteAdminEnabled) {
        await startRemoteAdminServer(port: newSettings.remoteAdminPort, persist: false);
      } else {
        await stopRemoteAdminServer(persist: false);
      }
    }

    notifyListeners();
  }

  /// Countdown to next Adhan from now.
  Duration get countdownToNextAdhan {
    final schedule = _todaySchedule;
    if (schedule == null) return Duration.zero;
    return schedule.getTimeRemainingToNextPrayer(effectiveDate);
  }

  /// Format duration as "HH:MM:SS".
  static String formatDuration(Duration d) {
    final h = d.inHours.toString().padLeft(2, '0');
    final m = (d.inMinutes % 60).toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  /// Format duration as "MM:SS" (for Iqamah countdown).
  static String formatMinSec(Duration d) {
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  /// Format DateTime as "HH:MM:SS".
  String formatTime(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    final s = dt.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  // ── Testing & Simulation Methods ────────────────────────────────────────────

  /// Simulates a specific display state on-demand for testing.
  void simulateDisplayState(
    DisplayState state, {
    Prayer prayer = Prayer.maghrib,
    Duration? customDuration,
  }) {
    _isSimulationActive = true;
    _isManualStateSimulated = true;
    _activePrayer = prayer;
    _displayState = state;

    switch (state) {
      case DisplayState.standard:
        _iqamahRemaining = Duration.zero;
        _jumuahRemaining = Duration.zero;
        _blackoutRemaining = Duration.zero;
        _adhkarRemaining = Duration.zero;
        break;
      case DisplayState.adhanAlert:
        break;
      case DisplayState.iqamahCountdown:
        _iqamahRemaining = customDuration ?? const Duration(minutes: 5);
        break;
      case DisplayState.jumuahKhutbah:
        _activePrayer = Prayer.dhuhr;
        _jumuahRemaining = customDuration ??
            Duration(minutes: _settings.iqamahDelays.jumuah);
        break;
      case DisplayState.salatBlackout:
        _blackoutRemaining = customDuration ??
            Duration(minutes: _settings.blackoutDurationMinutes);
        break;
      case DisplayState.postSalatAdhkar:
        _adhkarRemaining = customDuration ??
            Duration(minutes: _settings.adhkarDurationMinutes);
        break;
    }
    notifyListeners();
  }

  /// Simulates a specific religious occasion by date manipulation.
  /// Anchors the clock to a realistic daytime hour and advances second-by-second.
  Future<void> simulateOccasion(
    OccasionType type, {
    DateTime? customDateTime,
  }) async {
    _isSimulationActive = true;
    _isManualStateSimulated = false;
    _activeSimulatedOccasion = type;
    final repDate = customDateTime ?? IslamicOccasionsEngine.getRepresentativeDate(type);
    _simulatedDate = repDate;
    _simulatedAnchorTime = repDate;
    _simulationStartedAt = _clock();
    _displayState = DisplayState.standard;
    _activePrayer = null;
    await _loadTodaySchedule();
    _refreshHijriDate();
  }

  /// Resets all simulated overrides back to real-world live time.
  Future<void> resetSimulation() async {
    _isSimulationActive = false;
    _isManualStateSimulated = false;
    _simulatedDate = null;
    _simulatedAnchorTime = null;
    _simulationStartedAt = null;
    _activeSimulatedOccasion = null;
    _displayState = DisplayState.standard;
    _activePrayer = null;
    _iqamahRemaining = Duration.zero;
    _jumuahRemaining = Duration.zero;
    _blackoutRemaining = Duration.zero;
    _adhkarRemaining = Duration.zero;
    await _loadTodaySchedule();
    _refreshHijriDate();
  }

  bool _isDisposed = false;

  @override
  void notifyListeners() {
    if (_isDisposed) return;
    super.notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    _remoteAdminServer?.stop();
    super.dispose();
  }
}
