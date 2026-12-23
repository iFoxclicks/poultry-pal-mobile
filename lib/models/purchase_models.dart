import '../utils/parsing.dart';
import 'models.dart';

// Mirrors the web Purchase page data (retail `purchases` and wholesale
// `wholesalePurchases`) as returned by GET /purchases?view=entries.

class PurchaseLine {
  final String itemName;
  final String size;
  final double birds;
  final double kg;
  final double rate;
  final double discount;
  final double amount;
  final Map<String, dynamic> extra;

  const PurchaseLine({
    required this.itemName,
    this.size = '',
    this.birds = 0,
    this.kg = 0,
    this.rate = 0,
    this.discount = 0,
    this.amount = 0,
    this.extra = const {},
  });

  factory PurchaseLine.fromJson(Map<String, dynamic> j, {required bool wholesale}) {
    return PurchaseLine(
      itemName: asString(j['itemName']),
      size: asString(j['size']),
      birds: asDouble(j['noOfBirds']),
      kg: asDouble(wholesale ? j['kgs'] : j['totalKg']),
      rate: asDouble(wholesale ? j['rate'] : j['ratePerKg']),
      // Note: this is the EFFECTIVE total (₹), regardless of mode.
      discount: asDouble(j['discount']),
      amount: asDouble(wholesale ? j['netAmount'] : j['amount']),
      extra: {
        for (final k in const [
          'unit',
          'loadWeight',
          'emptyWeight',
          'noOfTare',
          'discountMode',   // ₹ / ₹-per-kg toggle survives an edit
          'discountRate',   // raw per-kg input (only when mode = perKg)
          'cuttingRate',    // wholesale: overrides the Paper (Rate Master) rate
          'rateMasterRate', // wholesale: the Paper rate when a cutting rate was used
          'weighings',      // wholesale: weighing rows exactly as entered
        ])
          if (j[k] != null) k: j[k],
      },
    );
  }
}

class PurchaseExpenseRow {
  final String expense;
  final String detail;
  final double amount;
  const PurchaseExpenseRow(
      {required this.expense, this.detail = '', required this.amount});
}

class PurchaseEntry {
  final String id;
  final String channel;
  final String date;
  final String dateFrom; // wholesale From / To Date ('date' when not saved)
  final String dateTo;
  final String party;
  final String ref;
  final double totalKg;
  final double amount;
  final double paid;
  final double balance;
  final String status;
  final String? bankAccountId;
  final List<PurchaseLine> lines;

  // Wholesale extras
  final double wagesPerKg;
  final double expensesPerKg;
  final double tcsAmount;
  final String farm;
  final String supervisor;
  final String vehicleNo;
  final String branchName;
  final String driverName;
  final String notes;
  final bool roff;
  final String wagesBasis;
  final String expensesBasis;
  final double fromKm;
  final double toKm;
  final double totalKm;
  final double transportRate;
  final double transportAmount;
  final List<PurchaseExpenseRow> expenses;

  // What the bill took out of the accounts. Additional expenses are paid from their own
  // account (expensesAccountId) and are NOT part of the main Paid amount.
  final double debitAmount;
  final String expensesAccountId;
  final double expensesPaid;
  final bool expensesSeparate;

  bool get isWholesale => channel == 'wholesale';

  const PurchaseEntry({
    required this.id,
    required this.channel,
    required this.date,
    this.dateFrom = '',
    this.dateTo = '',
    required this.party,
    required this.ref,
    required this.totalKg,
    required this.amount,
    required this.paid,
    required this.balance,
    required this.status,
    required this.lines,
    this.bankAccountId,
    this.wagesPerKg = 0,
    this.expensesPerKg = 0,
    this.tcsAmount = 0,
    this.farm = '',
    this.supervisor = '',
    this.vehicleNo = '',
    this.branchName = '',
    this.driverName = '',
    this.notes = '',
    this.roff = false,
    this.wagesBasis = 'kg',
    this.expensesBasis = 'kg',
    this.fromKm = 0,
    this.toKm = 0,
    this.totalKm = 0,
    this.transportRate = 0,
    this.transportAmount = 0,
    this.expenses = const [],
    this.debitAmount = 0,
    this.expensesAccountId = '',
    this.expensesPaid = 0,
    this.expensesSeparate = false,
  });

  factory PurchaseEntry.fromJson(Map<String, dynamic> j) {
    final channel = asString(j['channel'], 'retail');
    final wholesale = channel == 'wholesale';
    final rawItems = j['items'];
    final lines = rawItems is List
        ? rawItems
            .whereType<Map<String, dynamic>>()
            .map((m) => PurchaseLine.fromJson(m, wholesale: wholesale))
            .toList()
        : <PurchaseLine>[];
    final rawExp = j['expenses'];
    final expenses = rawExp is List
        ? rawExp
            .whereType<Map<String, dynamic>>()
            .map((m) => PurchaseExpenseRow(
                expense: asString(m['expense']),
                detail: asString(m['detail']),
                amount: asDouble(m['amount'])))
            .toList()
        : <PurchaseExpenseRow>[];
    final firstItem = (rawItems is List && rawItems.isNotEmpty && rawItems.first is Map)
        ? rawItems.first as Map
        : const {};
    final amount = asDouble(j['amount']);
    final paid = asDouble(j['paid']);
    final status = asString(j['status']).isNotEmpty
        ? asString(j['status'])
        : (amount > 0 && paid >= amount - 0.01
            ? 'Paid'
            : (paid > 0.01 ? 'Partial' : 'Credit'));
    return PurchaseEntry(
      id: asString(j['id']),
      channel: channel,
      date: asString(j['date']),
      dateFrom: asString(j['dateFrom'] ?? j['date']),
      dateTo: asString(j['dateTo'] ?? j['date']),
      party: asString(j['party']),
      ref: asString(j['ref']),
      totalKg: asDouble(j['totalKg']),
      amount: amount,
      paid: paid,
      balance: asDouble(j['balance']),
      status: status,
      bankAccountId: asStringOrNull(j['bankAccountId']),
      lines: lines,
      wagesPerKg: asDouble(j['wagesPerKg']),
      expensesPerKg: asDouble(j['expensesPerKg']),
      tcsAmount: asDouble(j['tcsAmount']),
      farm: asString(j['farm']),
      supervisor: asString(j['supervisor']),
      vehicleNo: asString(j['vehicleNo']),
      branchName: asString(j['branchName']),
      driverName: asString(j['driverName']),
      notes: asString(j['notes']),
      roff: asBool(firstItem['roff']),
      wagesBasis: asString(j['wagesBasis'], 'kg') == 'amount' ? 'amount' : 'kg',
      expensesBasis: asString(j['expensesBasis'], 'kg') == 'amount' ? 'amount' : 'kg',
      fromKm: asDouble(j['fromKm']),
      toKm: asDouble(j['toKm']),
      totalKm: asDouble(j['totalKm']),
      transportRate: asDouble(j['transportRate']),
      transportAmount: asDouble(j['transportAmount']),
      expenses: expenses,
      debitAmount: asDouble(j['debitAmount']),
      expensesAccountId: asString(j['expensesAccountId']),
      expensesPaid: asDouble(j['expensesPaid']),
      expensesSeparate: asBool(j['expensesSeparate']),
    );
  }
}

class PurchaseItemOption {
  final String name;
  final String unit;
  const PurchaseItemOption(this.name, this.unit);
}

/// A single row from the Rate Master. Sent by `/api/mobile/purchases` under
/// `options.rates` so the mobile form can auto-fill the Rate field when an
/// item (and its size) is selected.
class RateOption {
  final String stockId;
  final String stockName;
  final String size;
  final double rate;
  final String unit; // "kg" | "piece"
  final String date; // ISO yyyy-mm-dd

  const RateOption({
    required this.stockId,
    required this.stockName,
    this.size = '',
    required this.rate,
    required this.unit,
    required this.date,
  });

  factory RateOption.fromJson(Map<String, dynamic> j) => RateOption(
        stockId: asString(j['stockId']),
        stockName: asString(j['stockName']),
        size: asString(j['size']),
        rate: asDouble(j['rate']),
        unit: asString(j['unit'], 'kg'),
        date: asString(j['date']),
      );
}

class PurchaseOptions {
  final List<String> suppliers;
  final List<PurchaseItemOption> items;
  final List<Account> accounts;
  final String nextInvoice;
  final List<RateOption> rates;
  final List<String> drivers, vehicles, farms, supervisors, branches;

  const PurchaseOptions({
    this.suppliers = const [],
    this.items = const [],
    this.accounts = const [],
    this.nextInvoice = '',
    this.rates = const [],
    this.drivers = const [],
    this.vehicles = const [],
    this.farms = const [],
    this.supervisors = const [],
    this.branches = const [],
  });

  factory PurchaseOptions.fromJson(Map<String, dynamic> j) => PurchaseOptions(
        suppliers: listOf(j, 'suppliers')
            .whereType<Map<String, dynamic>>()
            .map((m) => asString(m['name']))
            .where((s) => s.isNotEmpty)
            .toList(),
        items: listOf(j, 'items')
            .whereType<Map<String, dynamic>>()
            .map((m) => PurchaseItemOption(asString(m['name']), asString(m['unit'], 'kg')))
            .where((i) => i.name.isNotEmpty)
            .toList(),
        accounts: listOf(j, 'accounts')
            .whereType<Map<String, dynamic>>()
            .map(Account.fromJson)
            .toList(),
        nextInvoice: asString(j['nextInvoice']),
        rates: listOf(j, 'rates')
            .whereType<Map<String, dynamic>>()
            .map(RateOption.fromJson)
            .where((r) => r.stockName.isNotEmpty && r.date.isNotEmpty)
            .toList(),
        drivers: _strs(j['drivers']),
        vehicles: _strs(j['vehicles']),
        farms: _strs(j['farms']),
        supervisors: _strs(j['supervisors']),
        branches: _strs(j['branches']),
      );
}

List<String> _strs(dynamic v) => v is List
    ? v.map((e) => e.toString()).where((s) => s.isNotEmpty).toList()
    : <String>[];

class PurchaseListResult {
  final String channel;
  final bool canDelete;
  final List<PurchaseEntry> entries;
  final PurchaseOptions options;

  const PurchaseListResult({
    required this.channel,
    required this.canDelete,
    required this.entries,
    required this.options,
  });

  factory PurchaseListResult.fromJson(dynamic res) {
    final m = res is Map<String, dynamic> ? res : <String, dynamic>{};
    return PurchaseListResult(
      channel: asString(m['channel'], 'retail'),
      canDelete: asBool(m['canDelete']),
      entries: listOf(m, 'entries')
          .whereType<Map<String, dynamic>>()
          .map(PurchaseEntry.fromJson)
          .toList(),
      options: PurchaseOptions.fromJson(
          m['options'] is Map<String, dynamic> ? m['options'] as Map<String, dynamic> : {}),
    );
  }
}