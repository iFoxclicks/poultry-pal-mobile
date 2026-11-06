import '../utils/parsing.dart';

class DriverTrip {
  final String key, date, driverName;
  final List<String> vehicles, farms, customers;
  final int purchaseCount, saleCount, pendingPurchases, unbilledSales;
  final double purchasedBirds, purchasedKg, purchaseCost;
  final double soldBirds, soldKg, saleAmount, driverExpenses, km;
  final double deadAtFarm, deadInTransit, deadAtCustomer, shrinkageKg, shrinkagePct;
  final double profit, profitPerKg, profitPerBird;
  final bool complete;

  const DriverTrip({
    required this.key,
    required this.date,
    required this.driverName,
    this.vehicles = const [],
    this.farms = const [],
    this.customers = const [],
    this.purchaseCount = 0,
    this.saleCount = 0,
    this.pendingPurchases = 0,
    this.unbilledSales = 0,
    this.purchasedBirds = 0,
    this.purchasedKg = 0,
    this.purchaseCost = 0,
    this.soldBirds = 0,
    this.soldKg = 0,
    this.saleAmount = 0,
    this.driverExpenses = 0,
    this.km = 0,
    this.deadAtFarm = 0,
    this.deadInTransit = 0,
    this.deadAtCustomer = 0,
    this.shrinkageKg = 0,
    this.shrinkagePct = 0,
    this.profit = 0,
    this.profitPerKg = 0,
    this.profitPerBird = 0,
    this.complete = false,
  });

  static List<String> _strs(dynamic v) =>
      v is List ? v.map((e) => e.toString()).where((s) => s.isNotEmpty).toList() : <String>[];

  factory DriverTrip.fromJson(Map<String, dynamic> j) => DriverTrip(
        key: asString(j['key']),
        date: asString(j['date']),
        driverName: asString(j['driverName']),
        vehicles: _strs(j['vehicles']),
        farms: _strs(j['farms']),
        customers: _strs(j['customers']),
        purchaseCount: asDouble(j['purchaseCount']).round(),
        saleCount: asDouble(j['saleCount']).round(),
        pendingPurchases: asDouble(j['pendingPurchases']).round(),
        unbilledSales: asDouble(j['unbilledSales']).round(),
        purchasedBirds: asDouble(j['purchasedBirds']),
        purchasedKg: asDouble(j['purchasedKg']),
        purchaseCost: asDouble(j['purchaseCost']),
        soldBirds: asDouble(j['soldBirds']),
        soldKg: asDouble(j['soldKg']),
        saleAmount: asDouble(j['saleAmount']),
        driverExpenses: asDouble(j['driverExpenses']),
        km: asDouble(j['km']),
        deadAtFarm: asDouble(j['deadAtFarm']),
        deadInTransit: asDouble(j['deadInTransit']),
        deadAtCustomer: asDouble(j['deadAtCustomer']),
        shrinkageKg: asDouble(j['shrinkageKg']),
        shrinkagePct: asDouble(j['shrinkagePct']),
        profit: asDouble(j['profit']),
        profitPerKg: asDouble(j['profitPerKg']),
        profitPerBird: asDouble(j['profitPerBird']),
        complete: j['complete'] == true,
      );
}

class TripTotals {
  final int trips, completeTrips;
  final double saleAmount, purchaseCost, driverExpenses, profit, soldKg, soldBirds;
  const TripTotals({
    this.trips = 0,
    this.completeTrips = 0,
    this.saleAmount = 0,
    this.purchaseCost = 0,
    this.driverExpenses = 0,
    this.profit = 0,
    this.soldKg = 0,
    this.soldBirds = 0,
  });

  factory TripTotals.fromJson(Map<String, dynamic> j) => TripTotals(
        trips: asDouble(j['trips']).round(),
        completeTrips: asDouble(j['completeTrips']).round(),
        saleAmount: asDouble(j['saleAmount']),
        purchaseCost: asDouble(j['purchaseCost']),
        driverExpenses: asDouble(j['driverExpenses']),
        profit: asDouble(j['profit']),
        soldKg: asDouble(j['soldKg']),
        soldBirds: asDouble(j['soldBirds']),
      );
}
