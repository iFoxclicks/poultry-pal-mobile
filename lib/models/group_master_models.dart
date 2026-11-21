import '../utils/parsing.dart';

/// Next free numeric item code (highest numeric code + 1) — used as an editable default.
String nextItemCode(Iterable<String> codes) {
  var max = 0;
  for (final c in codes) {
    final n = int.tryParse(c.trim());
    if (n != null && n > max) max = n;
  }
  return '${max + 1}';
}

/// One Group Master row (an item sold to a customer in a slot).
class GmGroup {
  final String id;
  final String party;
  final String slot; // slot1 | slot2 | slot3
  final String itemCode; // short code typed in the sale form to find the item
  final String itemName;
  final String unit; // kg | piece
  final String stockType;
  final double conversionPercent;
  final double rate; // group rate added on top of the Rate Master rate
  final double baseRate; // latest Rate Master rate of the stock type

  const GmGroup({
    required this.id,
    required this.party,
    required this.slot,
    this.itemCode = '',
    required this.itemName,
    this.unit = 'kg',
    this.stockType = '',
    this.conversionPercent = 0,
    this.rate = 0,
    this.baseRate = 0,
  });

  factory GmGroup.fromJson(Map<String, dynamic> j) => GmGroup(
        id: asString(j['id']),
        party: asString(j['party']),
        slot: asString(j['slot'], 'slot1'),
        itemCode: asString(j['itemCode']),
        itemName: asString(j['itemName']),
        unit: asString(j['unit'], 'kg') == 'piece' ? 'piece' : 'kg',
        stockType: asString(j['stockType']),
        conversionPercent: asDouble(j['conversionPercent']),
        rate: asDouble(j['rate']),
        baseRate: asDouble(j['baseRate']),
      );
}

class GmParty {
  final String id;
  final String name;
  final String phone;
  final String type;
  final int itemCount;
  const GmParty({
    required this.id,
    required this.name,
    this.phone = '',
    this.type = '',
    this.itemCount = 0,
  });

  factory GmParty.fromJson(Map<String, dynamic> j) => GmParty(
        id: asString(j['id']),
        name: asString(j['name']),
        phone: asString(j['phone']),
        type: asString(j['type']),
        itemCount: asDouble(j['itemCount']).toInt(),
      );
}

/// A name used in the cutting report: picking it fills stock type + conversion %.
class GmCuttingName {
  final String name;
  final String stockType;
  final double conversionPercent;
  const GmCuttingName({
    required this.name,
    this.stockType = '',
    this.conversionPercent = 0,
  });

  factory GmCuttingName.fromJson(Map<String, dynamic> j) => GmCuttingName(
        name: asString(j['name']),
        stockType: asString(j['stockType']),
        conversionPercent: asDouble(j['conversionPercent']),
      );
}

class GroupMasterData {
  final List<GmGroup> groups;
  final List<GmParty> parties;
  final List<String> stockTypes;
  final List<GmCuttingName> cuttingNames;
  final Map<String, double> baseRates; // stock type -> latest Rate Master rate

  const GroupMasterData({
    this.groups = const [],
    this.parties = const [],
    this.stockTypes = const [],
    this.cuttingNames = const [],
    this.baseRates = const {},
  });

  factory GroupMasterData.fromJson(Map<String, dynamic> j) {
    List<T> list<T>(String key, T Function(Map<String, dynamic>) f) {
      final raw = j[key];
      if (raw is! List) return <T>[];
      return raw
          .whereType<Map>()
          .map((e) => f(e.cast<String, dynamic>()))
          .toList();
    }

    final rates = <String, double>{};
    final rawRates = j['baseRates'];
    if (rawRates is Map) {
      rawRates.forEach((k, v) => rates[k.toString()] = asDouble(v));
    }
    return GroupMasterData(
      groups: list('groups', GmGroup.fromJson),
      parties: list('parties', GmParty.fromJson),
      stockTypes: (j['stockTypes'] is List)
          ? (j['stockTypes'] as List).map((e) => e.toString()).toList()
          : const [],
      cuttingNames: list('cuttingNames', GmCuttingName.fromJson),
      baseRates: rates,
    );
  }
}