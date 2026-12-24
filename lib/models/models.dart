import '../utils/parsing.dart';

// ──────────────────────────────────────────────────────────────────
// Auth
// ──────────────────────────────────────────────────────────────────
class AppUser {
  final String id;
  final String name;
  final String username;
  final String role; // admin | retail_cashier | wholesale_accountant | customer | employee
  final String? phone;
  // Only sent for "employee" logins: the employee's designation (e.g. "Driver").
  final String designation;
  // Only for "customer" logins: 'retail' (orders go to the retail cashier) or
  // 'wholesale' (orders go to the wholesale accountant).
  final String channel;

  AppUser({
    required this.id,
    required this.name,
    required this.username,
    required this.role,
    this.phone,
    this.designation = '',
    this.channel = 'retail',
  });

  factory AppUser.fromJson(Map<String, dynamic> json) {
    return AppUser(
      id: asString(json['id']),
      name: asString(json['name']),
      username: asString(json['username']),
      role: asString(json['role']),
      phone: asStringOrNull(json['phone']),
      designation: asString(json['designation']),
      channel: asString(json['channel']) == 'wholesale' ? 'wholesale' : 'retail',
    );
  }

  bool get isAdmin => role == 'admin';
  bool get isCashier => role == 'retail_cashier';
  bool get isAccountant => role == 'wholesale_accountant';
  bool get isCustomer => role == 'customer';
  bool get isWholesaleCustomer => isCustomer && channel == 'wholesale';
  bool get isEmployee => role == 'employee';
  // An employee whose designation is "Driver" also gets the Purchase entry tab.
  bool get isDriver => isEmployee && designation.trim().toLowerCase() == 'driver';
}

// ──────────────────────────────────────────────────────────────────
// Stock
// ──────────────────────────────────────────────────────────────────
class StockItem {
  final String id;
  final String name;
  final double value;
  final String unit;
  final double max;
  final String status; // good | medium | low
  final String? type;  // 'retail' or 'wholesale'
  final String? size;  // BIG / SMALL
  final double? birdQty;
  final double? kgQty;
  final double? rate;

  StockItem({
    required this.id,
    required this.name,
    required this.value,
    required this.unit,
    required this.max,
    required this.status,
    this.type,
    this.size,
    this.birdQty,
    this.kgQty,
    this.rate,
  });

  String get displayName =>
      (size != null && size!.trim().isNotEmpty)
          ? '$name · ${size!.trim().toUpperCase()}'
          : name;

  String get sellUnit {
    final u = unit.toLowerCase();
    const weight = [
      'kg',
      'kgs',
      'kilogram',
      'kilograms',
      'bird',
      'birds',
      'gram',
      'grams',
      'g',
    ];
    return weight.contains(u) ? 'Kg' : unit;
  }

  factory StockItem.fromJson(Map<String, dynamic> json) {
    return StockItem(
      id: asString(json['id']),
      name: asString(json['name']),
      value: asDouble(json['value']),
      unit: asString(json['unit']),
      max: asDouble(json['max']),
      status: asString(json['status'], 'good'),
      type: asStringOrNull(json['type']),
      size: asStringOrNull(json['size']),
      birdQty: asDoubleOrNull(json['birdQty']),
      kgQty: asDoubleOrNull(json['kgQty']),
      rate: asDoubleOrNull(json['rate']),
    );
  }

  double get percentage => max > 0 ? (value / max * 100).clamp(0, 100) : 0;
}

// ──────────────────────────────────────────────────────────────────
// Sales
// ──────────────────────────────────────────────────────────────────
class SaleItem {
  final String name;
  final double qty;
  final double rate;
  final String? stockId;
  final String? unit;
  final String? size;
  final String unitLabel;

  SaleItem({
    required this.name,
    required this.qty,
    required this.rate,
    this.stockId,
    this.unit,
    this.size,
    this.unitLabel = 'Kg',
  });

  double get total => qty * rate;

  Map<String, dynamic> toJson() => {
        'name': name,
        'qty': qty,
        'rate': rate,
        if (stockId != null) 'stockId': stockId,
        if (unit != null && unit!.isNotEmpty) 'unit': unit,
        if (size != null && size!.isNotEmpty) 'size': size,
      };
}

class RetailSale {
  final String id;
  final String date;
  final String billNo;
  final String customer;
  final String? phone;
  final double totalKg;
  final double amount;
  final String cashier;
  final List<SaleItem> items;
  final String paymentMethod; // Cash | UPI | Card (older bills default to Cash)

  RetailSale({
    required this.id,
    required this.date,
    required this.billNo,
    required this.customer,
    this.phone,
    required this.totalKg,
    required this.amount,
    required this.cashier,
    required this.items,
    this.paymentMethod = 'Cash',
  });

  factory RetailSale.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'];
    return RetailSale(
      id: asString(json['id']),
      date: asString(json['date']),
      billNo: asString(json['billNo']),
      customer: asString(json['customer']).trim().isEmpty
          ? 'Walk-in'
          : asString(json['customer']),
      phone: asStringOrNull(json['phone']),
      totalKg: asDouble(json['totalKg']),
      amount: asDouble(json['amount']),
      cashier: asString(json['cashier']),
      paymentMethod: asString(json['paymentMethod']).trim().isEmpty
          ? 'Cash'
          : asString(json['paymentMethod']).trim(),
      items: (rawItems is List ? rawItems : const [])
          .whereType<Map>()
          .map((i) => SaleItem(
                name: asString(i['name']),
                qty: asDouble(i['qty']),
                rate: asDouble(i['rate']),
              ))
          .toList(),
    );
  }
}

// ──────────────────────────────────────────────────────────────────
// Employees & attendance
// ──────────────────────────────────────────────────────────────────
class Employee {
  final String id;
  final String name;
  final String phone;
  final String designation;
  final String status;
  final double salary;
  /// Own shift timing; null = the business shift.
  final Map<String, dynamic>? shift;

  Employee({
    required this.id,
    required this.name,
    required this.phone,
    required this.designation,
    required this.status,
    this.salary = 0,
    this.shift,
  });

  factory Employee.fromJson(Map<String, dynamic> json) {
    return Employee(
      id: asString(json['id']),
      name: asString(json['name']),
      phone: asString(json['phone']),
      designation: asString(json['designation']),
      status: asString(json['status'], 'Active'),
      salary: asDouble(json['salary']),
      shift: json['shift'] is Map
          ? Map<String, dynamic>.from(json['shift'] as Map)
          : null,
    );
  }
}

class AttendanceRecord {
  final String id;
  final String employeeId;
  final String employeeName;
  final String date;
  final String checkIn;
  final String? checkOut;
  final String status;
  final bool isHoliday;
  final double? customRate;

  // ADDED — needed by the mobile attendance screen (edit sheet + calendar).
  final double workingHours;
  final String notes;

  // Selfie attendance proof (set when the employee punched on their own phone).
  final String source; // 'self' when punched by the employee, '' otherwise
  final String? inPhotoId;
  final String? outPhotoId;
  final double? inLat;
  final double? inLng;
  final double? outLat;
  final double? outLng;
  final bool locationMocked;

  AttendanceRecord({
    required this.id,
    required this.employeeId,
    required this.employeeName,
    required this.date,
    required this.checkIn,
    this.checkOut,
    required this.status,
    this.isHoliday = false,
    this.customRate,
    this.workingHours = 0,     // ADDED
    this.notes = '',           // ADDED
    this.source = '',
    this.inPhotoId,
    this.outPhotoId,
    this.inLat,
    this.inLng,
    this.outLat,
    this.outLng,
    this.locationMocked = false,
  });

  factory AttendanceRecord.fromJson(Map<String, dynamic> json) {
    return AttendanceRecord(
      id: asString(json['id']),
      employeeId: asString(json['employeeId']),
      employeeName: asString(json['employeeName']),
      date: asString(json['date']).split('T').first,          // ADDED: normalize
      checkIn: asString(json['checkIn']),
      checkOut: asStringOrNull(json['checkOut']),
      status: asString(json['status'], 'Present'),
      isHoliday: asBool(json['isHoliday']),
      customRate: asDoubleOrNull(json['customRate']),
      workingHours: asDoubleOrNull(json['workingHours']) ?? 0, // ADDED
      notes: asString(json['notes']),                          // ADDED
      source: asString(json['source']),
      inPhotoId: asStringOrNull(json['checkInPhotoId']),
      outPhotoId: asStringOrNull(json['checkOutPhotoId']),
      inLat: asDoubleOrNull((json['checkInLocation'] as Map?)?['lat']),
      inLng: asDoubleOrNull((json['checkInLocation'] as Map?)?['lng']),
      outLat: asDoubleOrNull((json['checkOutLocation'] as Map?)?['lat']),
      outLng: asDoubleOrNull((json['checkOutLocation'] as Map?)?['lng']),
      locationMocked: asBool((json['checkInLocation'] as Map?)?['mocked']) ||
          asBool((json['checkOutLocation'] as Map?)?['mocked']),
    );
  }

  // ADDED — used by AttendanceService.upsert.
  Map<String, dynamic> toJson() => {
        'employeeId': employeeId,
        'employeeName': employeeName,
        'date': date,
        'checkIn': checkIn,
        'checkOut': checkOut ?? '',
        'status': status,
        'isHoliday': isHoliday,
        'customRate': customRate,
        'workingHours': workingHours,
        'notes': notes,
      };

  // ADDED — handy for the edit sheet.
  AttendanceRecord copyWith({
    String? id,
    String? checkIn,
    String? checkOut,
    String? status,
    bool? isHoliday,
    double? customRate,
    double? workingHours,
    String? notes,
  }) =>
      AttendanceRecord(
        id: id ?? this.id,
        employeeId: employeeId,
        employeeName: employeeName,
        date: date,
        checkIn: checkIn ?? this.checkIn,
        checkOut: checkOut ?? this.checkOut,
        status: status ?? this.status,
        isHoliday: isHoliday ?? this.isHoliday,
        customRate: customRate ?? this.customRate,
        workingHours: workingHours ?? this.workingHours,
        notes: notes ?? this.notes,
        source: source,
        inPhotoId: inPhotoId,
        outPhotoId: outPhotoId,
        inLat: inLat,
        inLng: inLng,
        outLat: outLat,
        outLng: outLng,
        locationMocked: locationMocked,
      );
}

// ──────────────────────────────────────────────────────────────────
// Dashboard
// ──────────────────────────────────────────────────────────────────
class DashboardData {
  final double purchaseValue;
  final double salesValue;
  final double retailSales;
  final double wholesaleSales;
  final double cashBalance;
  final double bankBalance;
  final List<StockItem> stock;

  final double expenseValue;
  final int expenseEntries;
  final String? expenseNote;

  final double? purchaseKg;
  final int? purchaseEntries;
  final double? salesTrend;

  DashboardData({
    required this.purchaseValue,
    required this.salesValue,
    required this.retailSales,
    required this.wholesaleSales,
    required this.cashBalance,
    required this.bankBalance,
    required this.stock,
    required this.expenseValue,
    required this.expenseEntries,
    this.expenseNote,
    this.purchaseKg,
    this.purchaseEntries,
    this.salesTrend,
  });

  factory DashboardData.fromJson(Map<String, dynamic> json) {
    Map<dynamic, dynamic> asMap(dynamic v) =>
        v is Map ? v.cast<dynamic, dynamic>() : const <dynamic, dynamic>{};

    final expMap = asMap(json['expenditure']);
    final salesMap = asMap(json['sales']);
    final purchaseMap = asMap(json['purchase']);
    final cashMap = asMap(json['cash']);
    final bankMap = asMap(json['bank']);

    String? note;
    final byHead = expMap['byHead'];
    if (byHead is Map && byHead.isNotEmpty) {
      final first = byHead.entries.first;
      final amt = asDouble(first.value);
      note = '${first.key}: ₹${amt.toStringAsFixed(0)}';
    }

    final rawEntries = purchaseMap['entries'] ?? purchaseMap['count'];

    return DashboardData(
      purchaseValue: asDouble(purchaseMap['value']),
      salesValue: asDouble(salesMap['value']),
      retailSales: asDouble(salesMap['retail']),
      wholesaleSales: asDouble(salesMap['wholesale']),
      cashBalance: asDouble(cashMap['value']),
      bankBalance: asDouble(bankMap['value']),
      stock: (json['stock'] is List ? json['stock'] as List : const [])
          .whereType<Map<String, dynamic>>()
          .map((s) => StockItem.fromJson(s))
          .toList(),
      expenseValue: asDouble(expMap['total']),
      expenseEntries: asDouble(expMap['entries']).toInt(),
      expenseNote: note,
      purchaseKg: asDoubleOrNull(purchaseMap['kg'] ?? purchaseMap['totalKg']),
      purchaseEntries: rawEntries == null
          ? null
          : asDoubleOrNull(rawEntries)?.toInt(),
      salesTrend: asDoubleOrNull(salesMap['trend'] ?? salesMap['trendPct']),
    );
  }
}

// ──────────────────────────────────────────────────────────────────
// Parties (Dues)
// ──────────────────────────────────────────────────────────────────
class PartyDue {
  final String id;
  final String name;
  final String type;
  final String phone;
  final double balance;

  PartyDue({
    required this.id,
    required this.name,
    required this.type,
    required this.phone,
    required this.balance,
  });

  factory PartyDue.fromJson(Map<String, dynamic> json) {
    return PartyDue(
      id: asString(json['id']),
      name: asString(json['name']),
      type: asString(json['type']),
      phone: asString(json['phone']),
      balance: asDouble(json['balance']),
    );
  }
}

// ──────────────────────────────────────────────────────────────────
// Accounts (cash / bank)
// ──────────────────────────────────────────────────────────────────
class Account {
  final String id;
  final String name;
  final String type; // 'cash' | 'bank'
  final double balance;
  final String? role;

  Account({
    required this.id,
    required this.name,
    required this.type,
    required this.balance,
    this.role,
  });

  factory Account.fromJson(Map<String, dynamic> json) => Account(
        id: asString(json['id']),
        name: asString(json['name']),
        type: asString(json['type'], 'cash'),
        balance: asDouble(json['balance']),
        role: asStringOrNull(json['role']),
      );

  bool get isBank => type == 'bank';
  String get displayLabel => '$name (${isBank ? 'Bank' : 'Cash'})';
}

// ──────────────────────────────────────────────────────────────────
// Vouchers (receipts & payments)
// ──────────────────────────────────────────────────────────────────
class Voucher {
  final String id;
  final String type; // 'receipt' | 'payment'
  final String date;
  final String party;
  final String? partyId;
  final double amount;
  final String mode;
  final String? accountId;
  final String? refNo;
  final String? narration;

  Voucher({
    required this.id,
    required this.type,
    required this.date,
    required this.party,
    this.partyId,
    required this.amount,
    required this.mode,
    this.accountId,
    this.refNo,
    this.narration,
  });

  bool get isReceipt => type == 'receipt';

  factory Voucher.fromJson(Map<String, dynamic> json) => Voucher(
        id: asString(json['id']),
        type: asString(json['type']),
        date: asString(json['date']),
        party: asString(json['party']),
        partyId: asStringOrNull(json['partyId']),
        amount: asDouble(json['amount']),
        mode: asString(json['mode'], 'Cash'),
        accountId: asStringOrNull(json['accountId']),
        refNo: asStringOrNull(json['refNo']),
        narration: asStringOrNull(json['narration']),
      );
}

// ──────────────────────────────────────────────────────────────────
// Purchases (outstanding bills we owe suppliers)
// ──────────────────────────────────────────────────────────────────
class PurchaseSummary {
  final String id;
  final String supplier;
  final String billNo;
  final String date;
  final String? dueDate;
  final double amount;
  final double paid;
  final double outstanding;

  PurchaseSummary({
    required this.id,
    required this.supplier,
    required this.billNo,
    required this.date,
    this.dueDate,
    required this.amount,
    required this.paid,
    required this.outstanding,
  });

  factory PurchaseSummary.fromJson(Map<String, dynamic> json) =>
      PurchaseSummary(
        id: asString(json['id']),
        supplier: asString(json['supplier']).isNotEmpty
            ? asString(json['supplier'])
            : asString(json['vendorName']),
        billNo: asString(json['billNo']).isNotEmpty
            ? asString(json['billNo'])
            : asString(json['invoice']),
        date: asString(json['date']),
        dueDate: asStringOrNull(json['dueDate']),
        amount: asDouble(json['amount']),
        paid: asDouble(json['paid']),
        // Retail purchase bills keep their pending amount in `balance`.
        outstanding: asDouble(json['outstanding'] ?? json['balance']),
      );
}

// ──────────────────────────────────────────────────────────────────
// Expenditure (mirrors the web Expenditure page)
// ──────────────────────────────────────────────────────────────────
class Expenditure {
  final String id;
  final String date;
  final String head;
  final double amount;
  final String mode; // 'Cash' | 'Bank'
  final String notes;
  final String vendor;
  final String billNo;
  final bool isWholesale;
  final String accountId; // '' = not charged to an account (older / driver advance)
  final String accountName; // name saved on the row
  final bool fromDriverAdvance;

  Expenditure({
    required this.id,
    required this.date,
    required this.head,
    required this.amount,
    required this.mode,
    this.notes = '',
    this.vendor = '',
    this.billNo = '',
    this.isWholesale = false,
    this.accountId = '',
    this.accountName = '',
    this.fromDriverAdvance = false,
  });

  factory Expenditure.fromJson(Map<String, dynamic> json) => Expenditure(
        id: asString(json['id']),
        date: asString(json['date']),
        head: asString(json['head']),
        amount: asDouble(json['amount']),
        mode: asString(json['mode'], 'Cash'),
        notes: asString(json['notes']),
        vendor: asString(json['vendor']),
        billNo: asString(json['billNo']),
        isWholesale: asBool(json['isWholesaleExpense']),
        accountId: asString(json['accountId']),
        accountName: asString(json['accountName']),
        fromDriverAdvance: asBool(json['fromDriverAdvance']),
      );

  String get dayKey => date.length >= 10 ? date.substring(0, 10) : date;
}

class ExpenditureBundle {
  final List<Expenditure> expenses;
  final List<String> heads;
  final List<String> vendors;
  const ExpenditureBundle({
    this.expenses = const [],
    this.heads = const [],
    this.vendors = const [],
  });
}

// ──────────────────────────────────────────────────────────────────
// Customer orders
// ──────────────────────────────────────────────────────────────────
class OrderItem {
  final String? itemName;
  final String birdType;
  final String? size;
  final String cut; // retail only; empty for wholesale (live birds)
  final int birds;
  final double kg;
  final int boxes; // wholesale only: No. of Box

  OrderItem({
    this.itemName,
    required this.birdType,
    this.size,
    required this.cut,
    required this.birds,
    required this.kg,
    this.boxes = 0,
  });

  /// "2 boxes · 40 birds · 60 kg" style quantity text (only the parts that are set).
  String get qtyText {
    String kgText(double v) =>
        v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
    return [
      if (birds > 0) '$birds birds',
      if (kg > 0) '${kgText(kg)} kg',
      if (boxes > 0) '$boxes box',
    ].join(' · ');
  }

  factory OrderItem.fromJson(Map<String, dynamic> json) => OrderItem(
        itemName: asStringOrNull(json['itemName']),
        birdType: asString(json['birdType']),
        size: asStringOrNull(json['size']),
        cut: asString(json['cut']),
        birds: asDouble(json['birds']).round(),
        kg: asDouble(json['kg']),
        boxes: asDouble(json['boxes']).round(),
      );

  Map<String, dynamic> toJson() => {
        if (itemName != null) 'itemName': itemName,
        'birdType': birdType,
        if (size != null) 'size': size,
        'cut': cut,
        'birds': birds,
        'kg': kg,
        if (boxes > 0) 'boxes': boxes,
      };
}

class CustomerOrder {
  final String id;
  final String orderNo;
  final String customerName;
  final String? customerPhone;
  final List<OrderItem> items;
  final int totalBirds;
  final double totalKg;
  final int totalBoxes;
  final String channel; // retail | wholesale
  final String? note;
  final String? staffNote;
  final String status; // pending | accepted | rejected | ready | completed | cancelled
  final DateTime? createdAt;

  CustomerOrder({
    required this.id,
    required this.orderNo,
    required this.customerName,
    this.customerPhone,
    required this.items,
    required this.totalBirds,
    required this.totalKg,
    this.totalBoxes = 0,
    this.channel = 'retail',
    this.note,
    this.staffNote,
    required this.status,
    this.createdAt,
  });

  factory CustomerOrder.fromJson(Map<String, dynamic> json) => CustomerOrder(
        id: asString(json['id']),
        orderNo: asString(json['orderNo']),
        customerName: asString(json['customerName']),
        customerPhone: asStringOrNull(json['customerPhone']),
        items: (json['items'] is List ? json['items'] as List : const [])
            .whereType<Map<String, dynamic>>()
            .map(OrderItem.fromJson)
            .toList(),
        totalBirds: asDouble(json['totalBirds']).round(),
        totalKg: asDouble(json['totalKg']),
        totalBoxes: asDouble(json['totalBoxes']).round(),
        channel: asString(json['channel']) == 'wholesale' ? 'wholesale' : 'retail',
        note: asStringOrNull(json['note']),
        staffNote: asStringOrNull(json['staffNote']),
        status: asString(json['status'], 'pending'),
        createdAt: DateTime.tryParse(asString(json['createdAt']))?.toLocal(),
      );
}

class BirdTypeOption {
  final String name;
  final List<String> sizes;
  /// Base64 JPEG photo set by staff (null → the default bird icon is shown).
  final String? image;
  BirdTypeOption({required this.name, required this.sizes, this.image});
}

class OrderOptions {
  final List<BirdTypeOption> birdTypes;
  final List<String> cuts;
  final String channel; // retail | wholesale
  OrderOptions({required this.birdTypes, required this.cuts, this.channel = 'retail'});
  bool get isWholesale => channel == 'wholesale';
}