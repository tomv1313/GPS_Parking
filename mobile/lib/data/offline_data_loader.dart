import 'dart:convert';

import 'package:flutter/services.dart';

import '../domain/parking_rules.dart';

const String feriadosAssetPath = 'assets/data/feriados_ar.json';
const String barriosIndexAssetPath = 'assets/data/barrios_index.json';
const String cabaPmtilesAssetPath = 'assets/data/caba_estacionamiento.pmtiles';

List<HolidayItem> parseHolidaysJson(String rawJson) {
  final decoded = jsonDecode(rawJson);
  final list = decoded is Map<String, dynamic>
      ? decoded['holidays']
      : (decoded is List ? decoded : null);
  if (list is! List) return const [];
  return list
      .whereType<Map<String, dynamic>>()
      .map(HolidayItem.fromJson)
      .where((item) => item.fecha.isNotEmpty)
      .toList(growable: false);
}

List<BarrioIndexItem> parseBarriosIndexJson(String rawJson) {
  final decoded = jsonDecode(rawJson);
  final list = decoded is Map<String, dynamic>
      ? decoded['barrios']
      : (decoded is List ? decoded : null);
  if (list is! List) return const [];
  return list
      .whereType<Map<String, dynamic>>()
      .map(BarrioIndexItem.fromJson)
      .where((item) => item.name.isNotEmpty)
      .toList(growable: false);
}

class OfflineDataLoader {
  OfflineDataLoader({AssetBundle? bundle}) : _bundle = bundle ?? rootBundle;

  final AssetBundle _bundle;

  Future<List<HolidayItem>> loadHolidays() async {
    final raw = await _bundle.loadString(feriadosAssetPath);
    return parseHolidaysJson(raw);
  }

  Future<Map<String, String>> loadHolidayMap() async {
    final items = await loadHolidays();
    return buildHolidayMap(items);
  }

  Future<List<BarrioIndexItem>> loadBarrios() async {
    final raw = await _bundle.loadString(barriosIndexAssetPath);
    return parseBarriosIndexJson(raw);
  }
}
