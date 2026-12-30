import 'package:flutter_test/flutter_test.dart';
import 'package:phys_sense/core/models/models.dart';
import 'package:phys_sense/core/services/calibration_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
// The in-memory store is not exported by shared_preferences itself.
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

const defaults = CalibrationProfile();
const custom = CalibrationProfile(
  micTrimDb: -3.5,
  qnhPressureHpa: 1002.25,
  useAutoQnh: false,
  unitSystem: UnitSystem.imperial,
  enableCameraLuxProxy: true,
  acknowledgedDisclaimer: true,
);

void main() {
  void seed(Map<String, Object> data) =>
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.withData(data);

  setUp(() => seed({}));

  test('defaults when nothing is stored', () async {
    final p = await PrefsCalibrationStore().load();
    expect(p.toJson(), defaults.toJson());
  });

  test('round trip through a new store, under one string key', () async {
    await PrefsCalibrationStore().save(custom);
    expect((await PrefsCalibrationStore().load()).toJson(), custom.toJson());
    final all = await SharedPreferencesAsync().getAll();
    expect(all.keys, [PrefsCalibrationStore.storageKey]);
    expect(all.values.single, isA<String>());
  });

  for (final Object bad in ['{"micTrimDb":', '[]', 'null', '', 42]) {
    test('corrupt data gives defaults: "$bad"', () async {
      seed({PrefsCalibrationStore.storageKey: bad});
      final p = await PrefsCalibrationStore().load();
      expect(p.toJson(), defaults.toJson());
    });
  }

  test('one bad field does not lose the others', () async {
    seed({
      PrefsCalibrationStore.storageKey:
          '{"micTrimDb":"loud","qnhPressureHpa":1002.25}',
    });
    final p = await PrefsCalibrationStore().load();
    expect(p.micTrimDb, 0);
    expect(p.qnhPressureHpa, 1002.25);
  });

  for (final acknowledged in [true, false]) {
    test('reset keeps acknowledgedDisclaimer = $acknowledged', () async {
      final store = PrefsCalibrationStore();
      await store.save(custom.copyWith(acknowledgedDisclaimer: acknowledged));
      final expected = {
        ...defaults.toJson(),
        'acknowledgedDisclaimer': acknowledged,
      };
      expect((await store.reset()).toJson(), expected);
      expect((await store.load()).toJson(), expected);
    });
  }
}
