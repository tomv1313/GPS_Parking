import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/models/parking_models.dart';

const String activeParkingSessionStorageKey = 'baquia_active_session_v1';

/// Persists the active local "Estacioné acá" parking session offline in
/// SharedPreferences (designed to merge cleanly with Firestore in Phase 4).
class ParkingSessionRepository {
  ParkingSessionRepository(this._prefs);

  final SharedPreferences _prefs;

  static Future<ParkingSessionRepository> open() async {
    final prefs = await SharedPreferences.getInstance();
    return ParkingSessionRepository(prefs);
  }

  ParkingSession? loadActiveSession() {
    try {
      final raw = _prefs.getString(activeParkingSessionStorageKey);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final session = ParkingSession.fromJson(decoded);
      if (!session.active || session.id.isEmpty) return null;
      return session;
    } catch (_) {
      return null;
    }
  }

  Future<void> saveActiveSession(ParkingSession session) async {
    try {
      await _prefs.setString(
        activeParkingSessionStorageKey,
        jsonEncode(session.toJson()),
      );
    } catch (_) {
      // Ignore storage errors gracefully.
    }
  }

  Future<void> clearActiveSession() async {
    try {
      await _prefs.remove(activeParkingSessionStorageKey);
    } catch (_) {
      // Ignore storage errors gracefully.
    }
  }
}
