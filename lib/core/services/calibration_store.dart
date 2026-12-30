import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';
import 'service_interfaces.dart';

class PrefsCalibrationStore implements CalibrationStore {
  PrefsCalibrationStore({SharedPreferencesAsync? preferences})
    : _injected = preferences;

  static const String storageKey = 'calibration_profile';

  final SharedPreferencesAsync? _injected;
  late final SharedPreferencesAsync _prefs =
      _injected ?? SharedPreferencesAsync();

  /// Unreadable or corrupt data gives the defaults.
  @override
  Future<CalibrationProfile> load() async {
    try {
      final text = await _prefs.getString(storageKey);
      if (text == null) return const CalibrationProfile();
      final json = jsonDecode(text);
      if (json is Map<String, Object?>) {
        return CalibrationProfile.fromJson(json);
      }
    } catch (_) {
      // Fall through to the defaults.
    }
    return const CalibrationProfile();
  }

  /// Throws if the platform cannot store the value.
  @override
  Future<void> save(CalibrationProfile profile) =>
      _prefs.setString(storageKey, jsonEncode(profile.toJson()));

  @override
  Future<CalibrationProfile> reset() async {
    final current = await load();
    final profile = CalibrationProfile(
      acknowledgedDisclaimer: current.acknowledgedDisclaimer,
    );
    await save(profile);
    return profile;
  }
}
