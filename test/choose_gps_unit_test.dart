// Unit tests for chooseGps() - Logic model, Predicate Coverage.
// chooseGps() is a pure function: each test builds the two GPS readings
// (external device and phone) and checks the reading that is selected.
// Pattern: Arrange - Act - Assert.
import 'package:flutter_test/flutter_test.dart';
import 'package:mersad_app/services/telemetry/telemetry_codec.dart';

void main() {
  final now = DateTime.utc(2026, 12, 10, 12);

  // Builds one GPS reading. [age] is how many seconds before [now] it was captured.
  Map<String, dynamic> gps(
    double accuracy, {
    double lat = 21.5,
    int age = 0,
    bool fixed = true,
    double speed = 10.0,
    double? speedAccuracy,
  }) => {
    'captured_at': now.subtract(Duration(seconds: age)).toIso8601String(),
    'fix_ok': fixed,
    'latitude': lat,
    'longitude': 39.2,
    'horizontal_accuracy_m': accuracy,
    'speed_mps': speed,
    'speed_accuracy_mps': ?speedAccuracy,
  };

  // TC1 - P1, P2, P3, P4, P5 all False: a valid external reading is selected.
  test('TC1 a valid external reading is selected', () {
    final result = chooseGps(gps(10), null, now);
    expect(result?['position_source'], 'external_gps');
  });

  // TC2 - P1 True: a reading without a valid fix is rejected.
  test('TC2 a reading without a fix is rejected', () {
    expect(chooseGps(gps(10, fixed: false), null, now), isNull);
  });

  // TC3 - P2 True: coordinates outside the valid range are rejected.
  test('TC3 impossible coordinates are rejected', () {
    expect(chooseGps(gps(10, lat: 999), null, now), isNull);
  });

  // TC4 - P3 True: an accuracy worse than 50 m is rejected.
  test('TC4 an inaccurate reading is rejected', () {
    expect(chooseGps(gps(51), null, now), isNull);
  });

  // TC5 - P4 True: a reading older than 3 seconds is rejected.
  test('TC5 a stale reading is rejected', () {
    expect(chooseGps(gps(10, age: 4), null, now), isNull);
  });

  // TC6 - P4 True: a reading more than 1 second in the future is rejected.
  test('TC6 a future reading is rejected', () {
    expect(chooseGps(gps(10, age: -2), null, now), isNull);
  });

  // TC7 - P5 False, no previous source: the more accurate of two readings is selected.
  test('TC7 the more accurate source is selected', () {
    final result = chooseGps(gps(10), gps(5, lat: 21.6), now);
    expect(result?['position_source'], 'phone_gps');
    expect(result?['latitude'], 21.6);
  });

  // TC8 - P6 True: the previous source is kept when the other one is not clearly better.
  test('TC8 the previous source is kept when the improvement is small', () {
    final result = chooseGps(
      gps(10),
      gps(8, lat: 21.6),
      now,
      previousSource: 'external_gps',
    );
    expect(result?['position_source'], 'external_gps');
  });

  // TC9 - P6 False: the source changes when the other one is clearly more accurate (below 70%).
  test('TC9 the source changes when the other is clearly better', () {
    final result = chooseGps(
      gps(10),
      gps(6, lat: 21.6),
      now,
      previousSource: 'external_gps',
    );
    expect(result?['position_source'], 'phone_gps');
  });

  // TC10 - P7 False: a speed with accuracy worse than 2 m/s is not used.
  test('TC10 an uncertain speed is dropped', () {
    final result = chooseGps(gps(10, speedAccuracy: 3), null, now);
    expect(result?['position_source'], 'external_gps');
    expect(result?['speed_mps'], isNull);
  });

  // TC11 - P7 True: a speed with accuracy of 2 m/s or better is kept.
  test('TC11 a reliable speed is kept', () {
    final result = chooseGps(gps(10, speedAccuracy: 1), null, now);
    expect(result?['speed_mps'], 10.0);
  });
}
