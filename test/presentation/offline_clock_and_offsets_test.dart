import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mosque_display/core/providers/display_provider.dart';
import 'package:mosque_display/data/models/commune.dart';
import 'package:mosque_display/data/models/prayer_offsets.dart';
import 'package:mosque_display/data/models/prayer_schedule.dart';
import 'package:mosque_display/data/models/wilaya.dart';
import 'package:mosque_display/data/repositories/prayer_repository.dart';

class _DateAwarePrayerRepo implements IPrayerRepository {
  final List<DateTime> requestedDates = [];

  @override
  Future<List<Wilaya>> getAllWilayas() async => algerianWilayas;

  @override
  Future<PrayerSchedule> getPrayerTimes({
    required int wilayaCode,
    Commune? commune,
    required DateTime date,
    PrayerOffsets offsets = const PrayerOffsets(),
  }) async {
    requestedDates.add(DateTime(date.year, date.month, date.day));
    // Distinct times per month/day to prove schedule reloaded
    return PrayerSchedule(
      fajr: DateTime(date.year, date.month, date.day, 5, date.day % 60),
      sunrise: DateTime(date.year, date.month, date.day, 6, 45),
      dhuhr: DateTime(date.year, date.month, date.day, 12, 35),
      asr: DateTime(date.year, date.month, date.day, 15, 50),
      maghrib: DateTime(date.year, date.month, date.day, 18, 20),
      isha: DateTime(date.year, date.month, date.day, 19, 45),
    ).applyOffsets(offsets);
  }

  @override
  Future<List<Commune>> getCommunesForWilaya(int wilayaCode) async => [];

  @override
  Future<Commune?> getCommuneByCode(int communeCode) async => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Offline Clock, Date-Change Reload & ±60 Min Offsets', () {
    test('effectiveDate uses local clock directly without forced UTC+1 shift', () async {
      final fakeNow = DateTime(2026, 12, 9, 17, 5, 30);
      final repo = _DateAwarePrayerRepo();
      final provider = DisplayProvider(
        prayerRepo: repo,
        clock: () => fakeNow,
      );
      await provider.init();

      expect(provider.effectiveDate, equals(fakeNow));
    });

    test('tick() reloads schedule when midnight :00 second is skipped', () async {
      var currentTime = DateTime(2026, 12, 9, 23, 59, 59);
      final repo = _DateAwarePrayerRepo();
      final provider = DisplayProvider(
        prayerRepo: repo,
        clock: () => currentTime,
      );
      await provider.init();

      expect(provider.todaySchedule!.fajr.day, equals(9));
      expect(repo.requestedDates.length, equals(1));

      // Skip 00:00:00 and tick at 00:00:02 on Dec 10
      currentTime = DateTime(2026, 12, 10, 0, 0, 2);
      provider.tick();
      await Future<void>.delayed(Duration.zero);

      expect(repo.requestedDates.length, equals(2));
      expect(provider.todaySchedule!.fajr.day, equals(10));
    });

    test('tick() reloads schedule when offline TV date is corrected after boot', () async {
      // Simulate offline Android TV booting on stale date 2020-01-01
      var currentTime = DateTime(2020, 1, 1, 8, 0, 0);
      final repo = _DateAwarePrayerRepo();
      final provider = DisplayProvider(
        prayerRepo: repo,
        clock: () => currentTime,
      );
      await provider.init();

      expect(provider.todaySchedule!.fajr.year, equals(2020));
      expect(provider.todaySchedule!.fajr.month, equals(1));
      expect(provider.todaySchedule!.fajr.day, equals(1));

      // Caretaker corrects Android TV system date/time to 2026-12-09
      currentTime = DateTime(2026, 12, 9, 17, 5, 0);
      provider.tick();
      await Future<void>.delayed(Duration.zero);

      expect(provider.todaySchedule!.fajr.year, equals(2026));
      expect(provider.todaySchedule!.fajr.month, equals(12));
      expect(provider.todaySchedule!.fajr.day, equals(9));
    });

    test('PrayerOffsets supports manual adjustments up to ±60 minutes', () async {
      final repo = _DateAwarePrayerRepo();
      final provider = DisplayProvider(
        prayerRepo: repo,
        clock: () => DateTime(2026, 12, 9, 12, 0),
      );
      await provider.init();

      const offsets = PrayerOffsets(
        fajr: 60,
        sunrise: -60,
        dhuhr: 30,
        asr: -45,
        maghrib: 25,
        isha: -20,
      );
      await provider.updateSettings(provider.settings.copyWith(offsets: offsets));

      expect(provider.settings.offsets.fajr, equals(60));
      expect(provider.settings.offsets.sunrise, equals(-60));
      expect(provider.todaySchedule!.fajr.hour, equals(6)); // 05:09 + 60m = 06:09
      expect(provider.todaySchedule!.maghrib.hour, equals(18));
      expect(provider.todaySchedule!.maghrib.minute, equals(45)); // 18:20 + 25m
    });
  });
}
