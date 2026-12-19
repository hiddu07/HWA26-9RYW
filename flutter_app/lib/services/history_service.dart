import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/emergency_history.dart';

class EmergencyHistoryService extends ChangeNotifier {
  EmergencyHistoryService._();

  static final EmergencyHistoryService instance =
      EmergencyHistoryService._();

  static const String _storageKey =
      "secure360_emergency_history";

  final List<EmergencyHistory> _entries =
      <EmergencyHistory>[];

  bool _loaded = false;

  List<EmergencyHistory> get entries =>
      List<EmergencyHistory>.unmodifiable(_entries);

  Future<void> initialize() async {
    if (_loaded) {
      return;
    }

    final preferences =
        await SharedPreferences.getInstance();

    final raw =
        preferences.getStringList(_storageKey) ??
        <String>[];

    _entries
      ..clear()
      ..addAll(
        raw
            .map((item) {
              try {
                return EmergencyHistory.fromJson(
                  jsonDecode(item)
                      as Map<String, dynamic>,
                );
              } catch (_) {
                return null;
              }
            })
            .whereType<EmergencyHistory>(),
      );

    _entries.sort(
      (a, b) => b.timestamp.compareTo(a.timestamp),
    );

    _loaded = true;
    notifyListeners();
  }

  Future<String> addEntry({
    required String type,
    required String status,
    double? latitude,
    double? longitude,
    double? speed,
    int? satellites,
    String? contactNumber,
  }) async {
    await initialize();

    final now = DateTime.now();

    final entry = EmergencyHistory(
      id: now.microsecondsSinceEpoch.toString(),
      type: type,
      timestamp: now,
      status: status,
      latitude: latitude,
      longitude: longitude,
      speed: speed,
      satellites: satellites,
      contactNumber: contactNumber,
    );

    _entries.insert(0, entry);

    await _save();
    notifyListeners();

    return entry.id;
  }

  Future<void> updateLatestLocation({
    required String entryId,
    double? latitude,
    double? longitude,
    double? speed,
    int? satellites,
  }) async {
    await initialize();

    final index = _entries.indexWhere(
      (entry) => entry.id == entryId,
    );

    if (index < 0) {
      return;
    }

    final old = _entries[index];

    _entries[index] = EmergencyHistory(
      id: old.id,
      type: old.type,
      timestamp: old.timestamp,
      status: old.status,
      latitude: latitude,
      longitude: longitude,
      speed: speed,
      satellites: satellites,
      contactNumber: old.contactNumber,
    );

    await _save();
    notifyListeners();
  }

  Future<void> clearHistory() async {
    await initialize();

    _entries.clear();

    final preferences =
        await SharedPreferences.getInstance();

    await preferences.remove(_storageKey);

    notifyListeners();
  }

  Future<void> _save() async {
    final preferences =
        await SharedPreferences.getInstance();

    await preferences.setStringList(
      _storageKey,
      _entries
          .map(
            (entry) => jsonEncode(entry.toJson()),
          )
          .toList(),
    );
  }
}
