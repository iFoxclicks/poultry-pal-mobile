import '../utils/parsing.dart';

/// One stock item that can carry a rate (retail or wholesale).
class RateItem {
  final String id;
  final String name;
  final String size;
  final String type; // retail | wholesale
  final String stockUnit;

  RateItem({
    required this.id,
    required this.name,
    this.size = '',
    this.type = 'retail',
    this.stockUnit = '',
  });

  String get displayName =>
      size.trim().isEmpty ? name : '$name · ${size.trim().toUpperCase()}';

  factory RateItem.fromJson(Map<String, dynamic> j) => RateItem(
        id: asString(j['id']),
        name: asString(j['name']),
        size: asString(j['size']),
        type: asString(j['type'], 'retail'),
        stockUnit: asString(j['unit']),
      );
}

/// A rate already saved for the selected date.
class SavedRate {
  final String id;
  final String stockId;
  final double rate;
  final String unit; // kg | piece

  SavedRate({
    required this.id,
    required this.stockId,
    required this.rate,
    required this.unit,
  });

  factory SavedRate.fromJson(Map<String, dynamic> j) => SavedRate(
        id: asString(j['id']),
        stockId: asString(j['stockId']),
        rate: asDouble(j['rate']),
        unit: asString(j['unit'], 'kg'),
      );
}

/// The most recent rate saved before the selected date.
class PreviousRate {
  final double rate;
  final String unit;
  final String date; // yyyy-MM-dd

  PreviousRate({required this.rate, required this.unit, required this.date});

  factory PreviousRate.fromJson(Map<String, dynamic> j) => PreviousRate(
        rate: asDouble(j['rate']),
        unit: asString(j['unit'], 'kg'),
        date: asString(j['date']),
      );
}

class RateSheet {
  final String date;
  final List<RateItem> items;
  final Map<String, SavedRate> rates; // by stockId
  final Map<String, PreviousRate> previous; // by stockId

  RateSheet({
    required this.date,
    required this.items,
    required this.rates,
    required this.previous,
  });

  factory RateSheet.fromJson(Map<String, dynamic> j) {
    final saved = listOf(j, 'rates')
        .whereType<Map<String, dynamic>>()
        .map(SavedRate.fromJson);
    final prev = <String, PreviousRate>{};
    final rawPrev = j['previous'];
    if (rawPrev is Map) {
      rawPrev.forEach((k, v) {
        if (v is Map<String, dynamic>) prev[k.toString()] = PreviousRate.fromJson(v);
      });
    }
    return RateSheet(
      date: asString(j['date']),
      items: listOf(j, 'items')
          .whereType<Map<String, dynamic>>()
          .map(RateItem.fromJson)
          .toList(),
      rates: {for (final r in saved) r.stockId: r},
      previous: prev,
    );
  }
}

/// One rate saved on a day (calendar view).
class CalendarRate {
  final String date; // yyyy-MM-dd
  final String stockId;
  final double rate;
  final String unit; // kg | piece

  CalendarRate({
    required this.date,
    required this.stockId,
    required this.rate,
    required this.unit,
  });

  factory CalendarRate.fromJson(Map<String, dynamic> j) => CalendarRate(
        date: asString(j['date']),
        stockId: asString(j['stockId']),
        rate: asDouble(j['rate']),
        unit: asString(j['unit'], 'kg'),
      );
}

/// All rates saved in one month, grouped by date.
class RateCalendar {
  final String month; // yyyy-MM
  final List<RateItem> items;
  final Map<String, List<CalendarRate>> byDate;

  RateCalendar({required this.month, required this.items, required this.byDate});

  factory RateCalendar.fromJson(Map<String, dynamic> j) {
    final byDate = <String, List<CalendarRate>>{};
    for (final r in listOf(j, 'rates').whereType<Map<String, dynamic>>()) {
      final cr = CalendarRate.fromJson(r);
      (byDate[cr.date] ??= []).add(cr);
    }
    return RateCalendar(
      month: asString(j['month']),
      items: listOf(j, 'items')
          .whereType<Map<String, dynamic>>()
          .map(RateItem.fromJson)
          .toList(),
      byDate: byDate,
    );
  }

  int get totalRates => byDate.values.fold(0, (s, l) => s + l.length);
}