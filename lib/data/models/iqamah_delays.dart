import 'package:flutter/foundation.dart';
import 'prayer_schedule.dart';

/// Configurable waiting duration (in minutes) OR optional fixed clock time ('HH:MM')
/// between Adhan and Iqamah for each prayer and Jumu'ah.
@immutable
class IqamahDelays {
  final int fajr;
  final int dhuhr;
  final int asr;
  final int maghrib;
  final int isha;
  final int jumuah;

  /// Optional per-prayer fixed Iqamah times in 'HH:MM' 24h format
  /// (keys: 'fajr', 'dhuhr', 'asr', 'maghrib', 'isha', 'jumuah').
  /// When set for a prayer, overrides the relative delay minutes.
  final Map<String, String> fixedTimes;

  const IqamahDelays({
    this.fajr = 20,
    this.dhuhr = 15,
    this.asr = 15,
    this.maghrib = 5,
    this.isha = 15,
    this.jumuah = 40,
    this.fixedTimes = const {},
  })  : assert(fajr >= 5 && fajr <= 60,
            'Fajr Iqamah delay must be between 5 and 60 minutes'),
        assert(dhuhr >= 5 && dhuhr <= 45,
            'Dhuhr Iqamah delay must be between 5 and 45 minutes'),
        assert(asr >= 5 && asr <= 45,
            'Asr Iqamah delay must be between 5 and 45 minutes'),
        assert(maghrib >= 3 && maghrib <= 30,
            'Maghrib Iqamah delay must be between 3 and 30 minutes'),
        assert(isha >= 5 && isha <= 45,
            'Isha Iqamah delay must be between 5 and 45 minutes'),
        assert(jumuah >= 15 && jumuah <= 90,
            'Jumuah Iqamah delay must be between 15 and 90 minutes');

  static String? _keyFor(Prayer prayer, {bool isFriday = false}) {
    if (prayer == Prayer.dhuhr && isFriday) return 'jumuah';
    switch (prayer) {
      case Prayer.fajr:
        return 'fajr';
      case Prayer.dhuhr:
        return 'dhuhr';
      case Prayer.asr:
        return 'asr';
      case Prayer.maghrib:
        return 'maghrib';
      case Prayer.isha:
        return 'isha';
      case Prayer.sunrise:
        return null;
    }
  }

  static bool isValidFixedTime(String? value) {
    if (value == null) return false;
    final parts = value.trim().split(':');
    if (parts.length != 2) return false;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    return h != null && m != null && h >= 0 && h <= 23 && m >= 0 && m <= 59;
  }

  /// Returns the optional fixed 'HH:MM' time for [prayer], or null if using relative delay.
  String? getFixedTimeFor(Prayer prayer, {bool isFriday = false}) {
    final key = _keyFor(prayer, isFriday: isFriday);
    if (key == null) return null;
    final val = fixedTimes[key];
    return isValidFixedTime(val) ? val : null;
  }

  /// Resolves the exact Iqamah [DateTime] for [prayer] given its [adhanTime].
  DateTime resolveIqamahTime(
    Prayer prayer,
    DateTime adhanTime, {
    bool isFriday = false,
  }) {
    final fixed = getFixedTimeFor(prayer, isFriday: isFriday);
    if (fixed != null) {
      final parts = fixed.split(':');
      final h = int.parse(parts[0]);
      final m = int.parse(parts[1]);
      return DateTime(adhanTime.year, adhanTime.month, adhanTime.day, h, m);
    }
    return adhanTime.add(Duration(minutes: getDelayFor(prayer, isFriday: isFriday)));
  }

  /// Formats the resolved Iqamah time as 'HH:MM' (empty string for Sunrise).
  String formatIqamahTime(
    Prayer prayer,
    DateTime adhanTime, {
    bool isFriday = false,
  }) {
    if (prayer == Prayer.sunrise) return '';
    final dt = resolveIqamahTime(prayer, adhanTime, isFriday: isFriday);
    return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  /// Returns the configured Iqamah delay for the given [prayer].
  int getDelayFor(Prayer prayer, {bool isFriday = false}) {
    if (prayer == Prayer.dhuhr && isFriday) {
      return jumuah;
    }
    switch (prayer) {
      case Prayer.fajr:
        return fajr;
      case Prayer.dhuhr:
        return dhuhr;
      case Prayer.asr:
        return asr;
      case Prayer.maghrib:
        return maghrib;
      case Prayer.isha:
        return isha;
      case Prayer.sunrise:
        return 0;
    }
  }

  IqamahDelays copyWith({
    int? fajr,
    int? dhuhr,
    int? asr,
    int? maghrib,
    int? isha,
    int? jumuah,
    Map<String, String>? fixedTimes,
  }) {
    return IqamahDelays(
      fajr: fajr != null ? fajr.clamp(5, 60) : this.fajr,
      dhuhr: dhuhr != null ? dhuhr.clamp(5, 45) : this.dhuhr,
      asr: asr != null ? asr.clamp(5, 45) : this.asr,
      maghrib: maghrib != null ? maghrib.clamp(3, 30) : this.maghrib,
      isha: isha != null ? isha.clamp(5, 45) : this.isha,
      jumuah: jumuah != null ? jumuah.clamp(15, 90) : this.jumuah,
      fixedTimes: fixedTimes ?? this.fixedTimes,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'fajr': fajr,
      'dhuhr': dhuhr,
      'asr': asr,
      'maghrib': maghrib,
      'isha': isha,
      'jumuah': jumuah,
      if (fixedTimes.isNotEmpty) 'fixedTimes': fixedTimes,
    };
  }

  factory IqamahDelays.fromJson(Map<String, dynamic> json) {
    final rawFixed = json['fixedTimes'];
    final parsedFixed = <String, String>{};
    if (rawFixed is Map) {
      for (final entry in rawFixed.entries) {
        final k = entry.key.toString();
        final v = entry.value?.toString().trim();
        if (isValidFixedTime(v)) {
          parsedFixed[k] = v!;
        }
      }
    }
    return IqamahDelays(
      fajr: ((json['fajr'] as num?)?.toInt() ?? 20).clamp(5, 60),
      dhuhr: ((json['dhuhr'] as num?)?.toInt() ?? 15).clamp(5, 45),
      asr: ((json['asr'] as num?)?.toInt() ?? 15).clamp(5, 45),
      maghrib: ((json['maghrib'] as num?)?.toInt() ?? 5).clamp(3, 30),
      isha: ((json['isha'] as num?)?.toInt() ?? 15).clamp(5, 45),
      jumuah: ((json['jumuah'] as num?)?.toInt() ?? 40).clamp(15, 90),
      fixedTimes: Map<String, String>.unmodifiable(parsedFixed),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is IqamahDelays &&
          runtimeType == other.runtimeType &&
          fajr == other.fajr &&
          dhuhr == other.dhuhr &&
          asr == other.asr &&
          maghrib == other.maghrib &&
          isha == other.isha &&
          jumuah == other.jumuah &&
          mapEquals(fixedTimes, other.fixedTimes);

  @override
  int get hashCode => Object.hash(
        fajr,
        dhuhr,
        asr,
        maghrib,
        isha,
        jumuah,
        Object.hashAllUnordered(
          fixedTimes.entries.map((e) => Object.hash(e.key, e.value)),
        ),
      );

  @override
  String toString() =>
      'IqamahDelays(fajr: $fajr, dhuhr: $dhuhr, asr: $asr, maghrib: $maghrib, isha: $isha, jumuah: $jumuah, fixedTimes: $fixedTimes)';
}
