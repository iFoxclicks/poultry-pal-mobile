import '../utils/parsing.dart';

// Mortality + shrinkage report (admin / wholesale accountant only).
// Calculated on the server from the driver's purchase + delivery entries.

double _d(dynamic v) => asDouble(v);

class LossTotals {
  final int cycles, completeCycles;
  final double purchasedBirds, purchasedKg, soldBirds, soldKg;
  final double deadFarm, deadTransit, deadCustomer, totalDead;
  final double mortalityPct, lossKg, deadEstKg, liveLossKg, lossPct, shrinkagePct;

  const LossTotals({
    this.cycles = 0,
    this.completeCycles = 0,
    this.purchasedBirds = 0,
    this.purchasedKg = 0,
    this.soldBirds = 0,
    this.soldKg = 0,
    this.deadFarm = 0,
    this.deadTransit = 0,
    this.deadCustomer = 0,
    this.totalDead = 0,
    this.mortalityPct = 0,
    this.lossKg = 0,
    this.deadEstKg = 0,
    this.liveLossKg = 0,
    this.lossPct = 0,
    this.shrinkagePct = 0,
  });

  factory LossTotals.fromJson(Map<String, dynamic> j) => LossTotals(
        cycles: _d(j['cycles']).toInt(),
        completeCycles: _d(j['completeCycles']).toInt(),
        purchasedBirds: _d(j['purchasedBirds']),
        purchasedKg: _d(j['purchasedKg']),
        soldBirds: _d(j['soldBirds']),
        soldKg: _d(j['soldKg']),
        deadFarm: _d(j['deadFarm']),
        deadTransit: _d(j['deadTransit']),
        deadCustomer: _d(j['deadCustomer']),
        totalDead: _d(j['totalDead']),
        mortalityPct: _d(j['mortalityPct']),
        lossKg: _d(j['lossKg']),
        deadEstKg: _d(j['deadEstKg']),
        liveLossKg: _d(j['liveLossKg']),
        lossPct: _d(j['lossPct']),
        shrinkagePct: _d(j['shrinkagePct']),
      );
}

class LossCycle {
  final String key, date, driverName, status; // complete | partial | waiting_sales | no_purchase
  final List<String> vehicles, farms, customers;
  final double purchasedBirds, purchasedKg, soldBirds, soldKg;
  final double deadFarm, deadTransit, deadCustomer, deadCustomerKg, totalDead;
  final double mortalityPct, lossKg, deadEstKg, liveLossKg, lossPct, shrinkagePct;

  const LossCycle({
    required this.key,
    required this.date,
    required this.driverName,
    required this.status,
    this.vehicles = const [],
    this.farms = const [],
    this.customers = const [],
    this.purchasedBirds = 0,
    this.purchasedKg = 0,
    this.soldBirds = 0,
    this.soldKg = 0,
    this.deadFarm = 0,
    this.deadTransit = 0,
    this.deadCustomer = 0,
    this.deadCustomerKg = 0,
    this.totalDead = 0,
    this.mortalityPct = 0,
    this.lossKg = 0,
    this.deadEstKg = 0,
    this.liveLossKg = 0,
    this.lossPct = 0,
    this.shrinkagePct = 0,
  });

  bool get isComplete => status == 'complete';

  static List<String> _strs(dynamic v) =>
      v is List ? v.map((e) => e.toString()).where((s) => s.isNotEmpty).toList() : <String>[];

  factory LossCycle.fromJson(Map<String, dynamic> j) => LossCycle(
        key: asString(j['key']),
        date: asString(j['date']),
        driverName: asString(j['driverName']),
        status: asString(j['status']),
        vehicles: _strs(j['vehicles']),
        farms: _strs(j['farms']),
        customers: _strs(j['customers']),
        purchasedBirds: _d(j['purchasedBirds']),
        purchasedKg: _d(j['purchasedKg']),
        soldBirds: _d(j['soldBirds']),
        soldKg: _d(j['soldKg']),
        deadFarm: _d(j['deadFarm']),
        deadTransit: _d(j['deadTransit']),
        deadCustomer: _d(j['deadCustomer']),
        deadCustomerKg: _d(j['deadCustomerKg']),
        totalDead: _d(j['totalDead']),
        mortalityPct: _d(j['mortalityPct']),
        lossKg: _d(j['lossKg']),
        deadEstKg: _d(j['deadEstKg']),
        liveLossKg: _d(j['liveLossKg']),
        lossPct: _d(j['lossPct']),
        shrinkagePct: _d(j['shrinkagePct']),
      );
}

/// One row of "By driver" (complete cycles) or "By farm" (all purchases).
class LossGroup {
  final String name;
  final int count;
  final double birds, dead, mortalityPct, lossKg, shrinkagePct;
  final double deadFarm, deadTransit;

  const LossGroup({
    required this.name,
    this.count = 0,
    this.birds = 0,
    this.dead = 0,
    this.mortalityPct = 0,
    this.lossKg = 0,
    this.shrinkagePct = 0,
    this.deadFarm = 0,
    this.deadTransit = 0,
  });

  factory LossGroup.driver(Map<String, dynamic> j) => LossGroup(
        name: asString(j['name']),
        count: _d(j['cycles']).toInt(),
        birds: _d(j['purchasedBirds']),
        dead: _d(j['totalDead']),
        mortalityPct: _d(j['mortalityPct']),
        lossKg: _d(j['lossKg']),
        shrinkagePct: _d(j['shrinkagePct']),
      );

  factory LossGroup.farm(Map<String, dynamic> j) => LossGroup(
        name: asString(j['name']),
        count: _d(j['purchases']).toInt(),
        birds: _d(j['purchasedBirds']),
        deadFarm: _d(j['deadFarm']),
        deadTransit: _d(j['deadTransit']),
        dead: _d(j['deadFarm']) + _d(j['deadTransit']),
        mortalityPct: _d(j['deadPct']),
      );
}

class LossReport {
  final LossTotals totals;
  final List<LossCycle> cycles;
  final List<LossGroup> byDriver, byFarm;

  const LossReport({
    this.totals = const LossTotals(),
    this.cycles = const [],
    this.byDriver = const [],
    this.byFarm = const [],
  });

  static List<Map<String, dynamic>> _maps(dynamic v) =>
      v is List ? v.whereType<Map<String, dynamic>>().toList() : <Map<String, dynamic>>[];

  factory LossReport.fromJson(dynamic res) {
    final m = res is Map<String, dynamic> ? res : <String, dynamic>{};
    return LossReport(
      totals: LossTotals.fromJson(
          m['totals'] is Map<String, dynamic> ? m['totals'] as Map<String, dynamic> : {}),
      cycles: _maps(m['cycles']).map(LossCycle.fromJson).toList(),
      byDriver: _maps(m['byDriver']).map(LossGroup.driver).toList(),
      byFarm: _maps(m['byFarm']).map(LossGroup.farm).toList(),
    );
  }
}
