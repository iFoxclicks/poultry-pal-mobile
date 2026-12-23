import '../utils/parsing.dart';

// Trip expenses (diesel, toll, loading ...) reported by a Driver on the phone.
// They stay "pending" until the wholesale accountant adds them to a purchase as
// extra expenses (GET/POST /driver-expenses).

class DriverExpenseTrip {
  final String id; // the driver's own purchase entry
  final String vendorName;
  final String date;
  final String vehicleNo;

  const DriverExpenseTrip({
    required this.id,
    required this.vendorName,
    this.date = '',
    this.vehicleNo = '',
  });

  factory DriverExpenseTrip.fromJson(Map<String, dynamic> j) => DriverExpenseTrip(
        id: asString(j['id']),
        vendorName: asString(j['vendorName']),
        date: asString(j['date']),
        vehicleNo: asString(j['vehicleNo']),
      );
}

class DriverExpenseOptions {
  final List<String> heads;
  final List<String> vehicles;
  final List<DriverExpenseTrip> trips;

  const DriverExpenseOptions({
    this.heads = const [],
    this.vehicles = const [],
    this.trips = const [],
  });

  factory DriverExpenseOptions.fromJson(Map<String, dynamic> j) {
    List<String> strs(dynamic v) =>
        v is List ? v.map((e) => asString(e)).where((s) => s.isNotEmpty).toList() : <String>[];
    final t = j['trips'];
    return DriverExpenseOptions(
      heads: strs(j['heads']),
      vehicles: strs(j['vehicles']),
      trips: t is List
          ? t.whereType<Map<String, dynamic>>().map(DriverExpenseTrip.fromJson).toList()
          : <DriverExpenseTrip>[],
    );
  }
}

class DriverExpense {
  final String id;
  final String status; // pending | added | rejected | cancelled
  final String date;
  final String head;
  final double amount;
  final String vehicleNo;
  final String notes;
  final String purchaseDraftId; // the trip this expense belongs to ('' = none)
  final String vendorName; // that trip's vendor
  final List<String> receiptIds; // receipt photos attached (empty = none)
  final String driverName;
  final String resultId; // entry it was added to
  final String resultBillNo; // purchase it was added to
  final String rejectReason;
  final String createdAt;

  const DriverExpense({
    required this.id,
    required this.status,
    required this.date,
    required this.head,
    required this.amount,
    this.vehicleNo = '',
    this.notes = '',
    this.purchaseDraftId = '',
    this.vendorName = '',
    this.receiptIds = const [],
    this.driverName = '',
    this.resultId = '',
    this.resultBillNo = '',
    this.rejectReason = '',
    this.createdAt = '',
  });

  bool get hasReceipt => receiptIds.isNotEmpty;
  int get receiptCount => receiptIds.length;
  bool get isPending => status == 'pending';
  bool get isAdded => status == 'added';
  bool get isRejected => status == 'rejected';

  factory DriverExpense.fromJson(Map<String, dynamic> j) => DriverExpense(
        id: asString(j['id']),
        status: asString(j['status'], 'pending'),
        date: asString(j['date']),
        head: asString(j['head']),
        amount: asDouble(j['amount']),
        vehicleNo: asString(j['vehicleNo']),
        notes: asString(j['notes']),
        purchaseDraftId: asString(j['purchaseDraftId']),
        vendorName: asString(j['vendorName']),
        receiptIds: _receiptIds(j),
        driverName: asString(j['driverName']),
        resultId: asString(j['resultId']),
        resultBillNo: asString(j['resultBillNo']),
        rejectReason: asString(j['rejectReason']),
        createdAt: asString(j['createdAt']),
      );
}

// New entries carry receiptIds; older ones only a single receiptId.
List<String> _receiptIds(Map<String, dynamic> j) {
  final r = j['receiptIds'];
  if (r is List) return r.map((e) => asString(e)).where((s) => s.isNotEmpty).toList();
  final one = asString(j['receiptId']);
  return one.isEmpty ? <String>[] : [one];
}

class DriverExpenseList {
  final String driverName;
  final List<DriverExpense> expenses;
  final DriverExpenseOptions options;

  const DriverExpenseList({
    this.driverName = '',
    this.expenses = const [],
    this.options = const DriverExpenseOptions(),
  });

  factory DriverExpenseList.fromJson(dynamic res) {
    final m = res is Map<String, dynamic> ? res : <String, dynamic>{};
    final o = m['options'];
    return DriverExpenseList(
      driverName: asString(m['driverName']),
      expenses: listOf(m, 'expenses')
          .whereType<Map<String, dynamic>>()
          .map(DriverExpense.fromJson)
          .toList(),
      options: o is Map<String, dynamic>
          ? DriverExpenseOptions.fromJson(o)
          : const DriverExpenseOptions(),
    );
  }
}