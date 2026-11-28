import '../utils/parsing.dart';
import 'purchase_models.dart';

// Purchases filled in by a Driver on the phone. They stay "pending" drafts until
// the wholesale accountant verifies them (GET/POST /driver-purchases).

List<String> _slipsWithLabel(Map<String, dynamic> j, String label) {
  final raw = j['slips'];
  if (raw is! List) return const [];
  return raw
      .whereType<Map>()
      .where((m) => (m['label'] ?? 'slip').toString() == label)
      .map((m) => (m['id'] ?? '').toString())
      .where((x) => x.isNotEmpty)
      .toList();
}

/// One "set" of boxes that all hold the same number of birds (e.g. 122 boxes x 9 birds).
class BoxSet {
  final double boxes;
  final double perBox;
  const BoxSet({this.boxes = 0, this.perBox = 0});

  double get birds => boxes * perBox;

  factory BoxSet.fromJson(Map<String, dynamic> j) =>
      BoxSet(boxes: asDouble(j['boxes']), perBox: asDouble(j['perBox']));

  Map<String, dynamic> toJson() => {'boxes': boxes, 'perBox': perBox};
}

class DriverDraftItem {
  final String itemName;
  final String size;
  final double birds;
  final double kg;
  final double loadWeight;
  final double emptyWeight;
  final double noOfTare;
  final List<String> slipIds; // Weight slip IDs for this item
  final List<BoxSet> sets; // boxes x birds-per-box lines
  final String unit; // 'kg' | 'piece' (for piece items `kg` holds the piece count)

  const DriverDraftItem({
    required this.itemName,
    this.size = '',
    this.birds = 0,
    this.kg = 0,
    this.loadWeight = 0,
    this.emptyWeight = 0,
    this.noOfTare = 0,
    this.slipIds = const [],
    this.sets = const [],
    this.unit = 'kg',
  });

  factory DriverDraftItem.fromJson(Map<String, dynamic> j) => DriverDraftItem(
        itemName: asString(j['itemName']),
        size: asString(j['size']),
        unit: asString(j['unit']) == 'piece' ? 'piece' : 'kg',
        birds: asDouble(j['noOfBirds']),
        kg: asDouble(j['kgs']),
        loadWeight: asDouble(j['loadWeight']),
        emptyWeight: asDouble(j['emptyWeight']),
        noOfTare: asDouble(j['noOfTare']),
        sets: j['sets'] is List
            ? (j['sets'] as List)
                .whereType<Map<String, dynamic>>()
                .map(BoxSet.fromJson)
                .toList()
            : const [],
        slipIds: j['slipIds'] is List
            ? (j['slipIds'] as List).map((e) => e.toString()).toList()
            : const [],
      );

  Map<String, dynamic> toJson() => {
        'itemName': itemName,
        if (size.isNotEmpty) 'size': size,
        if (unit == 'piece') 'unit': unit,
        'noOfBirds': birds,
        'kgs': kg,
        if (loadWeight > 0) 'loadWeight': loadWeight,
        if (emptyWeight > 0) 'emptyWeight': emptyWeight,
        if (noOfTare > 0) 'noOfTare': noOfTare,
        if (sets.isNotEmpty) 'sets': sets.map((s) => s.toJson()).toList(),
        if (slipIds.isNotEmpty) 'slipIds': slipIds,
      };
}

/// An additional trip expense the driver reports on the purchase entry (toll, loading ...).
class DriverTripExpense {
  final String head;
  final double amount;
  final String notes;

  const DriverTripExpense({required this.head, this.amount = 0, this.notes = ''});

  factory DriverTripExpense.fromJson(Map<String, dynamic> j) => DriverTripExpense(
        head: asString(j['head']),
        amount: asDouble(j['amount']),
        notes: asString(j['notes']),
      );

  Map<String, dynamic> toJson() => {
        'head': head,
        'amount': amount,
        if (notes.isNotEmpty) 'notes': notes,
      };
}

class DriverDraft {
  final String id;
  final String status; // pending | verified | rejected | cancelled
  final String date;
  final String vendorName;
  final String billNo; // the farm's / vendor's own bill number
  final String farm;
  final String supervisor;
  final String farmTimeIn; // "HH:mm"
  final String farmTimeOut; // "HH:mm"
  final String branchName;
  final String vehicleNo;
  final String driverName;
  final double fromKm;
  final double toKm;
  final double totalKm;
  final List<DriverDraftItem> items;
  final double totalBirds;
  final double totalKg;
  final List<DriverTripExpense> expenses;
  final double totalExpenses;
  final String notes;
  final String resultBillNo;
  final String rejectReason;
  final String createdAt;
  // Retail cashier's check that the load really reached the shop.
  final String receiptStatus; // pending | received
  final double receivedBirds;
  final double receivedKg;
  final String receivedNote;
  final String receivedByName;
  // Mortality + shrinkage (shrinkage is only known once the load is received).
  final double deadAtFarm;
  final double paidToFarm;
  final List<String> slipIds;
  final String odoStartId;
  final String odoEndId;
  final double? geoLat;
  final double? geoLng;
  final double geoAccuracy;
  final bool geoMocked;
  final double deadInTransit;
  final double shrinkageKg;
  final double shrinkagePct;

  const DriverDraft({
    required this.id,
    required this.status,
    required this.date,
    required this.vendorName,
    this.billNo = '',
    this.farm = '',
    this.supervisor = '',
    this.farmTimeIn = '',
    this.farmTimeOut = '',
    this.branchName = '',
    this.vehicleNo = '',
    this.driverName = '',
    this.fromKm = 0,
    this.toKm = 0,
    this.totalKm = 0,
    this.items = const [],
    this.totalBirds = 0,
    this.totalKg = 0,
    this.expenses = const [],
    this.totalExpenses = 0,
    this.notes = '',
    this.resultBillNo = '',
    this.rejectReason = '',
    this.createdAt = '',
    this.receiptStatus = 'pending',
    this.receivedBirds = 0,
    this.receivedKg = 0,
    this.receivedNote = '',
    this.receivedByName = '',
    this.deadAtFarm = 0,
    this.paidToFarm = 0,
    this.slipIds = const [],
    this.odoStartId = '',
    this.odoEndId = '',
    this.geoLat,
    this.geoLng,
    this.geoAccuracy = 0,
    this.geoMocked = false,
    this.deadInTransit = 0,
    this.shrinkageKg = 0,
    this.shrinkagePct = 0,
  });

  bool get isReceived => receiptStatus == 'received';
  bool get isPending => status == 'pending';
  bool get isVerified => status == 'verified';
  bool get isRejected => status == 'rejected';

  factory DriverDraft.fromJson(Map<String, dynamic> j) {
    final raw = j['items'];
    return DriverDraft(
      id: asString(j['id']),
      status: asString(j['status'], 'pending'),
      date: asString(j['date']),
      vendorName: asString(j['vendorName']),
      billNo: asString(j['billNo']),
      farm: asString(j['farm']),
      supervisor: asString(j['supervisor']),
      farmTimeIn: asString(j['farmTimeIn']),
      farmTimeOut: asString(j['farmTimeOut']),
      branchName: asString(j['branchName']),
      vehicleNo: asString(j['vehicleNo']),
      driverName: asString(j['driverName']),
      fromKm: asDouble(j['fromKm']),
      toKm: asDouble(j['toKm']),
      totalKm: asDouble(j['totalKm']),
      items: raw is List
          ? raw.whereType<Map<String, dynamic>>().map(DriverDraftItem.fromJson).toList()
          : <DriverDraftItem>[],
      totalBirds: asDouble(j['totalBirds']),
      totalKg: asDouble(j['totalKg']),
      expenses: j['expenses'] is List
          ? (j['expenses'] as List)
              .whereType<Map<String, dynamic>>()
              .map(DriverTripExpense.fromJson)
              .toList()
          : <DriverTripExpense>[],
      totalExpenses: asDouble(j['totalExpenses']),
      notes: asString(j['notes']),
      resultBillNo: asString(j['resultBillNo']),
      rejectReason: asString(j['rejectReason']),
      createdAt: asString(j['createdAt']),
      receiptStatus: asString(j['receiptStatus'], 'pending'),
      receivedBirds: asDouble(j['receivedBirds']),
      receivedKg: asDouble(j['receivedKg']),
      receivedNote: asString(j['receivedNote']),
      receivedByName: asString(j['receivedByName']),
      deadAtFarm: asDouble(j['deadAtFarm']),
      paidToFarm: asDouble(j['paidToFarm']),
      geoLat: j['geo'] is Map ? asDouble((j['geo'] as Map)['lat']) : null,
      geoLng: j['geo'] is Map ? asDouble((j['geo'] as Map)['lng']) : null,
      geoAccuracy: j['geo'] is Map ? asDouble((j['geo'] as Map)['accuracy']) : 0,
      geoMocked: j['geo'] is Map && (j['geo'] as Map)['mocked'] == true,
      slipIds: _slipsWithLabel(j, 'slip'),
      odoStartId: _slipsWithLabel(j, 'odo_start').firstOrNull ?? '',
      odoEndId: _slipsWithLabel(j, 'odo_end').firstOrNull ?? '',
      deadInTransit: asDouble(j['deadInTransit']),
      shrinkageKg: asDouble(j['shrinkageKg']),
      shrinkagePct: asDouble(j['shrinkagePct']),
    );
  }

  /// Pre-fills the accountant's wholesale Purchase form. Rates, payment and the
  /// bill number are NOT part of a driver entry — the accountant adds them.
  PurchaseEntry toPurchaseEntry() => PurchaseEntry(
        id: '',
        channel: 'wholesale',
        date: date,
        party: vendorName,
        ref: '',
        totalKg: totalKg,
        amount: 0,
        paid: 0,
        balance: 0,
        status: 'Credit',
        lines: [
          for (final it in items)
            PurchaseLine(
              itemName: it.itemName,
              size: it.size,
              birds: it.birds,
              kg: it.kg,
              extra: {
                if (it.loadWeight > 0) 'loadWeight': it.loadWeight,
                if (it.emptyWeight > 0) 'emptyWeight': it.emptyWeight,
                if (it.noOfTare > 0) 'noOfTare': it.noOfTare,
                if (it.unit == 'piece') 'unit': 'piece',
              },
            ),
        ],
        expenses: [
          for (final x in expenses)
            PurchaseExpenseRow(expense: x.head, amount: x.amount),
        ],
        farm: farm,
        supervisor: supervisor,
        vehicleNo: vehicleNo,
        branchName: branchName,
        driverName: driverName,
        notes: notes,
        fromKm: fromKm,
        toKm: toKm,
        totalKm: totalKm,
      );
}

class DriverItemOption {
  final String name;
  final String size;
  final String unit;
  const DriverItemOption(this.name, this.size, this.unit);
}

class FarmKm {
  final double fromKm, toKm;
  const FarmKm(this.fromKm, this.toKm);
}

/// Supervisor + branch last used for a farm (auto-filled when the farm is picked).
class FarmInfo {
  final String supervisor;
  final String branch;
  const FarmInfo(this.supervisor, this.branch);
}

class DriverOptions {
  final List<String> vendors, farms, supervisors, branches, vehicles, expenseHeads;
  final String nextBillNo; // generated like the web (wp-YY-MM-0001)
  final List<DriverItemOption> items;
  // Last "to km" per vehicle, used to pre-fill the next trip's "from km".
  final Map<String, double> lastKmByVehicle;
  // Latest from/to km per farm (key = lower-cased farm name), to pre-fill the km boxes.
  final Map<String, FarmKm> lastKmByFarm;
  final Map<String, FarmInfo> farmInfo; // key = lower-cased farm name
  final Map<String, String> defaults; // this driver's last vendor / item / size / vehicle

  const DriverOptions({
    this.vendors = const [],
    this.farms = const [],
    this.supervisors = const [],
    this.branches = const [],
    this.vehicles = const [],
    this.expenseHeads = const [],
    this.nextBillNo = '',
    this.items = const [],
    this.lastKmByVehicle = const {},
    this.lastKmByFarm = const {},
    this.farmInfo = const {},
    this.defaults = const {},
  });

  static List<String> _strs(dynamic v) =>
      v is List ? v.map((e) => e.toString()).where((s) => s.isNotEmpty).toList() : <String>[];

  factory DriverOptions.fromJson(Map<String, dynamic> j) {
    final rawItems = j['items'];
    // Item names appear once per size in stock; the form picks the size separately.
    final seen = <String>{};
    final items = <DriverItemOption>[];
    if (rawItems is List) {
      for (final m in rawItems.whereType<Map<String, dynamic>>()) {
        final name = asString(m['name']);
        if (name.isEmpty || !seen.add(name.toLowerCase())) continue;
        items.add(DriverItemOption(name, asString(m['size']), asString(m['unit'], 'kg')));
      }
    }
    return DriverOptions(
      vendors: _strs(j['vendors']),
      farms: _strs(j['farms']),
      supervisors: _strs(j['supervisors']),
      branches: _strs(j['branches']),
      vehicles: _strs(j['vehicles']),
      expenseHeads: _strs(j['expenseHeads']),
      nextBillNo: asString(j['nextBillNo']),
      items: items,
      lastKmByVehicle: j['lastKmByVehicle'] is Map
          ? {
              for (final e in (j['lastKmByVehicle'] as Map).entries)
                e.key.toString(): asDouble(e.value),
            }
          : const {},
      lastKmByFarm: j['lastKmByFarm'] is Map
          ? {
              for (final e in (j['lastKmByFarm'] as Map).entries)
                if (e.value is Map)
                  e.key.toString().toLowerCase(): FarmKm(
                    asDouble((e.value as Map)['fromKm']),
                    asDouble((e.value as Map)['toKm']),
                  ),
            }
          : const {},
      farmInfo: j['farmInfo'] is Map
          ? {
              for (final e in (j['farmInfo'] as Map).entries)
                if (e.value is Map)
                  e.key.toString(): FarmInfo(
                    asString((e.value as Map)['supervisor']),
                    asString((e.value as Map)['branch']),
                  ),
            }
          : const {},
      defaults: j['defaults'] is Map
          ? {
              for (final e in (j['defaults'] as Map).entries)
                e.key.toString(): asString(e.value),
            }
          : const {},
    );
  }
}

class DriverPurchaseList {
  final String driverName;
  final List<DriverDraft> drafts;
  final DriverOptions options;

  const DriverPurchaseList({
    this.driverName = '',
    this.drafts = const [],
    this.options = const DriverOptions(),
  });

  factory DriverPurchaseList.fromJson(dynamic res) {
    final m = res is Map<String, dynamic> ? res : <String, dynamic>{};
    return DriverPurchaseList(
      driverName: asString(m['driverName']),
      drafts: listOf(m, 'drafts')
          .whereType<Map<String, dynamic>>()
          .map(DriverDraft.fromJson)
          .toList(),
      options: DriverOptions.fromJson(
          m['options'] is Map<String, dynamic> ? m['options'] as Map<String, dynamic> : {}),
    );
  }
}