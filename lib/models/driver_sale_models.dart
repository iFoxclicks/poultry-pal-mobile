import '../utils/parsing.dart';

// Wholesale deliveries filled in by a Driver on the phone. They stay "pending"
// until the wholesale accountant bills them and marks them entered
// (GET/POST/PATCH /driver-sales). Nothing here touches stock or accounts.

/// One line of the weighing table on the delivery bill: [boxes] boxes weighing [kg] together.
class SaleWeigh {
  final double boxes;
  final double kg;
  const SaleWeigh({this.boxes = 0, this.kg = 0});

  factory SaleWeigh.fromJson(Map<String, dynamic> j) =>
      SaleWeigh(boxes: asDouble(j['boxes']), kg: asDouble(j['kg']));

  Map<String, dynamic> toJson() => {'boxes': boxes, 'kg': kg};
}

class DriverSaleItem {
  final String itemName;
  final String size;
  final double birds;
  final double kg;
  final double loadWeight;
  final double emptyWeight;
  final double noOfTare; // No. of Box
  final List<String> slipIds; // Weight slip IDs for this item
  final List<SaleWeigh> weighs; // bill lines: boxes + weight
  final double boxWeight; // empty weight of ONE box (kg)

  const DriverSaleItem({
    required this.itemName,
    this.size = '',
    this.birds = 0,
    this.kg = 0,
    this.loadWeight = 0,
    this.emptyWeight = 0,
    this.noOfTare = 0,
    this.slipIds = const [],
    this.weighs = const [],
    this.boxWeight = 0,
  });

  factory DriverSaleItem.fromJson(Map<String, dynamic> j) => DriverSaleItem(
        itemName: asString(j['itemName']),
        size: asString(j['size']),
        birds: asDouble(j['noOfBirds']),
        kg: asDouble(j['kgs']),
        loadWeight: asDouble(j['loadWeight']),
        emptyWeight: asDouble(j['emptyWeight']),
        noOfTare: asDouble(j['noOfTare']),
        boxWeight: asDouble(j['boxWeight']),
        weighs: j['weighs'] is List
            ? (j['weighs'] as List)
                .whereType<Map<String, dynamic>>()
                .map(SaleWeigh.fromJson)
                .toList()
            : const [],
        slipIds: j['slipIds'] is List
            ? (j['slipIds'] as List).map((e) => e.toString()).toList()
            : const [],
      );

  Map<String, dynamic> toJson() => {
        'itemName': itemName,
        if (size.isNotEmpty) 'size': size,
        'noOfBirds': birds,
        'kgs': kg,
        if (loadWeight > 0) 'loadWeight': loadWeight,
        if (emptyWeight > 0) 'emptyWeight': emptyWeight,
        if (noOfTare > 0) 'noOfTare': noOfTare,
        if (boxWeight > 0) 'boxWeight': boxWeight,
        if (weighs.isNotEmpty) 'weighs': weighs.map((w) => w.toJson()).toList(),
        if (slipIds.isNotEmpty) 'slipIds': slipIds,
      };
}

class DriverSaleDraft {
  final String id;
  final String status; // pending | entered | rejected | cancelled
  final String entryType; // sale | payment (payment = money collected, nothing sold)
  final String date;
  final String customerName;
  final String billNo; // bill no the driver wrote on the delivery
  final String dcNo;
  final String vehicleNo;
  final String driverName;
  final String startTime; // "HH:mm"
  final String closeTime; // "HH:mm"
  final List<DriverSaleItem> items;
  final double totalBirds;
  final double totalKg;
  final double deadAtCustomer;
  final double mortality; // dead birds reported from the Dashboard
  final double mortalityWeight; // their weight in kg
  final List<String> slipIds;
  final double? geoLat;
  final double? geoLng;
  final double geoAccuracy;
  final bool geoMocked;
  final double advanceAmount; // advance the driver collected on this delivery
  final String advanceMode; // Cash | UPI
  final String notes;
  final String resultBillNo; // wholesale bill no the accountant created
  final String rejectReason;
  final String createdAt;

  const DriverSaleDraft({
    required this.id,
    required this.status,
    this.entryType = 'sale',
    required this.date,
    required this.customerName,
    this.billNo = '',
    this.dcNo = '',
    this.vehicleNo = '',
    this.driverName = '',
    this.startTime = '',
    this.closeTime = '',
    this.items = const [],
    this.totalBirds = 0,
    this.totalKg = 0,
    this.deadAtCustomer = 0,
    this.mortality = 0,
    this.mortalityWeight = 0,
    this.slipIds = const [],
    this.geoLat,
    this.geoLng,
    this.geoAccuracy = 0,
    this.geoMocked = false,
    this.advanceAmount = 0,
    this.advanceMode = '',
    this.notes = '',
    this.resultBillNo = '',
    this.rejectReason = '',
    this.createdAt = '',
  });

  bool get isPayment => entryType == 'payment';
  bool get isPending => status == 'pending';
  bool get isEntered => status == 'entered';
  bool get isRejected => status == 'rejected';
  bool get hasMortality => mortality > 0 || mortalityWeight > 0;

  /// Bill no to show: the accountant's bill once billed, else the driver's own.
  String get displayBillNo => resultBillNo.isNotEmpty ? resultBillNo : billNo;

  factory DriverSaleDraft.fromJson(Map<String, dynamic> j) {
    final raw = j['items'];
    return DriverSaleDraft(
      id: asString(j['id']),
      status: asString(j['status'], 'pending'),
      entryType: asString(j['entryType'], 'sale'),
      date: asString(j['date']),
      customerName: asString(j['customerName']),
      billNo: asString(j['billNo']),
      dcNo: asString(j['dcNo']),
      vehicleNo: asString(j['vehicleNo']),
      driverName: asString(j['driverName']),
      startTime: asString(j['startTime']),
      closeTime: asString(j['closeTime']),
      items: raw is List
          ? raw.whereType<Map<String, dynamic>>().map(DriverSaleItem.fromJson).toList()
          : <DriverSaleItem>[],
      totalBirds: asDouble(j['totalBirds']),
      totalKg: asDouble(j['totalKg']),
      deadAtCustomer: asDouble(j['deadAtCustomer']),
      mortality: asDouble(j['mortality']),
      mortalityWeight: asDouble(j['mortalityWeight']),
      geoLat: j['geo'] is Map ? asDouble((j['geo'] as Map)['lat']) : null,
      geoLng: j['geo'] is Map ? asDouble((j['geo'] as Map)['lng']) : null,
      geoAccuracy: j['geo'] is Map ? asDouble((j['geo'] as Map)['accuracy']) : 0,
      geoMocked: j['geo'] is Map && (j['geo'] as Map)['mocked'] == true,
      slipIds: j['slips'] is List
          ? (j['slips'] as List)
              .whereType<Map>()
              .where((m) => (m['label'] ?? 'slip').toString() == 'slip')
              .map((m) => (m['id'] ?? '').toString())
              .where((x) => x.isNotEmpty)
              .toList()
          : const [],
      advanceAmount: asDouble(j['advanceAmount']),
      advanceMode: asString(j['advanceMode']),
      notes: asString(j['notes']),
      resultBillNo: asString(j['resultBillNo']),
      rejectReason: asString(j['rejectReason']),
      createdAt: asString(j['createdAt']),
    );
  }
}

class DriverSaleItemOption {
  final String name;
  final String size;
  const DriverSaleItemOption(this.name, this.size);
}

class DriverSaleOptions {
  final List<String> customers, vehicles;
  final String nextBillNo; // generated like the web (highest bill no + 1)
  final List<DriverSaleItemOption> items;

  const DriverSaleOptions({
    this.customers = const [],
    this.vehicles = const [],
    this.nextBillNo = '',
    this.items = const [],
  });

  static List<String> _strs(dynamic v) =>
      v is List ? v.map((e) => e.toString()).where((s) => s.isNotEmpty).toList() : <String>[];

  factory DriverSaleOptions.fromJson(Map<String, dynamic> j) {
    final rawItems = j['items'];
    // Item names appear once per size in stock; the form picks the size separately.
    final seen = <String>{};
    final items = <DriverSaleItemOption>[];
    if (rawItems is List) {
      for (final m in rawItems.whereType<Map<String, dynamic>>()) {
        final name = asString(m['name']);
        if (name.isEmpty || !seen.add(name.toLowerCase())) continue;
        items.add(DriverSaleItemOption(name, asString(m['size'])));
      }
    }
    return DriverSaleOptions(
      customers: _strs(j['customers']),
      vehicles: _strs(j['vehicles']),
      nextBillNo: asString(j['nextBillNo']),
      items: items,
    );
  }
}

class DriverSaleList {
  final String driverName;
  final List<DriverSaleDraft> drafts;
  final DriverSaleOptions options;

  const DriverSaleList({
    this.driverName = '',
    this.drafts = const [],
    this.options = const DriverSaleOptions(),
  });

  factory DriverSaleList.fromJson(dynamic res) {
    final m = res is Map<String, dynamic> ? res : <String, dynamic>{};
    return DriverSaleList(
      driverName: asString(m['driverName']),
      drafts: listOf(m, 'drafts')
          .whereType<Map<String, dynamic>>()
          .map(DriverSaleDraft.fromJson)
          .toList(),
      options: DriverSaleOptions.fromJson(
          m['options'] is Map<String, dynamic> ? m['options'] as Map<String, dynamic> : {}),
    );
  }
}