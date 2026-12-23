import '../utils/parsing.dart';

// Mirrors the web wholesale-sales page data as returned by
// GET /wholesale-entries (see src/routes/api/mobile/wholesale-entries.ts).
//
//   mode 'cashier'    -> retail cashier's wholesale page (Group Master items)
//   mode 'accountant' -> wholesale accountant's page (bill + bird type lines)

class WsCustomer {
  final String id;
  final String name;
  final String phone;
  final String weightType; // Live | Meat
  final double rateAdjustment;
  final double rateAdjustmentBig;
  final double rateAdjustmentSmall;
  final String type;

  const WsCustomer({
    this.type = '',
    required this.id,
    required this.name,
    this.phone = '',
    this.weightType = 'Live',
    this.rateAdjustment = 0,
    this.rateAdjustmentBig = 0,
    this.rateAdjustmentSmall = 0,
  });

  factory WsCustomer.fromJson(Map<String, dynamic> j) => WsCustomer(
        type: asString(j['type']),
        id: asString(j['id']),
        name: asString(j['name']),
        phone: asString(j['phone']),
        weightType: asString(j['weightType']) == 'Meat' ? 'Meat' : 'Live',
        rateAdjustment: asDouble(j['rateAdjustment']),
        rateAdjustmentBig: asDouble(j['rateAdjustmentBig']),
        rateAdjustmentSmall: asDouble(j['rateAdjustmentSmall']),
      );

  /// Rate +/- for stock of this size (Big / Small), else the "Both" value.
  /// Same rule as the web wholesale page.
  double adjustmentFor(String? size) {
    final s = (size ?? '').trim().toLowerCase();
    final specific =
        s == 'big' ? rateAdjustmentBig : (s == 'small' ? rateAdjustmentSmall : 0.0);
    return specific != 0 ? specific : rateAdjustment;
  }
}

class WsStock {
  final String id;
  final String name;
  final String size;
  final String unit;
  final double? birdQty;
  final double? kgQty;
  final double value;
  final double averageWeight;

  const WsStock({
    required this.id,
    required this.name,
    this.size = '',
    this.unit = 'kg',
    this.birdQty,
    this.kgQty,
    this.value = 0,
    this.averageWeight = 0,
  });

  factory WsStock.fromJson(Map<String, dynamic> j) => WsStock(
        id: asString(j['id']),
        name: asString(j['name']),
        size: asString(j['size']),
        unit: asString(j['unit'], 'kg'),
        birdQty: asDoubleOrNull(j['birdQty']),
        kgQty: asDoubleOrNull(j['kgQty']),
        value: asDouble(j['value']),
        averageWeight: asDouble(j['averageWeight']),
      );

  String get label => size.isEmpty ? name : '$name ($size)';
  double get availableKg => kgQty ?? value;

  /// Stock counted in birds / pieces: its kg is reduced by birds x its own average, so a sale's
  /// live kg must not be compared with the stock kg (only the birds are checked).
  bool get trackedInBirds => const [
        'pcs', 'pieces', 'piece', 'bird', 'birds', 'no', 'nos', 'units', 'unit'
      ].contains(unit.trim().toLowerCase());

  /// Same idea as the web "describeStock": what is left, in words.
  String get availability {
    final u = unit.toLowerCase();
    if (u == 'bird' || u == 'birds') {
      return '${_n(birdQty ?? 0)} birds / ${_n(kgQty ?? 0)} kg';
    }
    if (u == 'kg' || u == 'g') return '${_n(availableKg)} $unit';
    return '${_n(value)} $unit'.trim();
  }

  static String _n(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
}

class WsRate {
  final String stockId;
  final String stockName;
  final double rate;
  final String date;
  const WsRate({
    required this.stockId,
    required this.stockName,
    required this.rate,
    required this.date,
  });

  factory WsRate.fromJson(Map<String, dynamic> j) => WsRate(
        stockId: asString(j['stockId']),
        stockName: asString(j['stockName']),
        rate: asDouble(j['rate']),
        date: asString(j['date']),
      );
}

class WsAccount {
  final String id;
  final String name;
  final String type; // cash | bank
  final double balance;
  const WsAccount({
    required this.id,
    required this.name,
    this.type = '',
    this.balance = 0,
  });

  factory WsAccount.fromJson(Map<String, dynamic> j) => WsAccount(
        id: asString(j['id']),
        name: asString(j['name']),
        type: asString(j['type']),
        balance: asDouble(j['balance']),
      );
}

/// One Group Master row: an item sold to a customer in a slot.
class WsGroup {
  final String party;
  final String slot;
  final String itemCode;
  final String itemName;
  final String unit; // kg | piece
  final String stockType;
  final double conversionPercent;
  final double rate; // group rate added on top of the Rate Master rate

  const WsGroup({
    required this.party,
    required this.slot,
    this.itemCode = '',
    required this.itemName,
    this.unit = 'kg',
    this.stockType = '',
    this.conversionPercent = 0,
    this.rate = 0,
  });

  factory WsGroup.fromJson(Map<String, dynamic> j) => WsGroup(
        party: asString(j['party']),
        slot: asString(j['slot'], 'slot1'),
        itemCode: asString(j['itemCode']),
        itemName: asString(j['itemName']),
        unit: asString(j['unit'], 'kg') == 'piece' ? 'piece' : 'kg',
        stockType: asString(j['stockType']),
        conversionPercent: asDouble(j['conversionPercent']),
        rate: asDouble(j['rate']),
      );
}

class WsPurchaseBill {
  final String billNo;
  final double birds;
  final double kg;
  final String stockItemId;
  final String vendor;
  final String date;
  final bool entered;
  final List<({String size, double birds, double kg})> sizes;
  final List<({String name, String size, double paper, double kg})> rates;
  const WsPurchaseBill({
    required this.billNo,
    this.vendor = '',
    this.date = '',
    this.entered = false,
    this.sizes = const [],
    this.rates = const [],
    this.birds = 0,
    this.kg = 0,
    this.stockItemId = '',
  });

  factory WsPurchaseBill.fromJson(Map<String, dynamic> j) => WsPurchaseBill(
        billNo: asString(j['billNo']),
        birds: asDouble(j['birds']),
        kg: asDouble(j['kg']),
        stockItemId: asString(j['stockItemId']),
        vendor: asString(j['vendor']),
        // The web lists a bill under its To Date.
        date: asString(j['dateTo'] ?? j['date']),
        entered: j['entered'] == true,
        rates: [
          for (final r in (j['rates'] as List? ?? const []))
            (
              name: asString(r['name']),
              size: asString(r['size']),
              paper: asDouble(r['paper']),
              kg: asDouble(r['kg']),
            ),
        ],
        sizes: [
          for (final z in (j['sizes'] as List? ?? const []))
            (
              size: asString(z['size']),
              birds: asDouble(z['birds']),
              kg: asDouble(z['kg']),
            ),
        ],
      );
}

class WholesaleOptions {
  final List<WsCustomer> customers;
  final List<WsStock> stock;
  final List<WsRate> rates;
  final List<WsAccount> accounts;
  final List<WsGroup> groups;
  final String nextInvoice;
  final String nextBillNo;
  final String latestBillNo;
  final List<WsPurchaseBill> purchaseBills;

  const WholesaleOptions({
    this.customers = const [],
    this.stock = const [],
    this.rates = const [],
    this.accounts = const [],
    this.groups = const [],
    this.nextInvoice = '',
    this.nextBillNo = '',
    this.latestBillNo = '',
    this.purchaseBills = const [],
  });

  factory WholesaleOptions.fromJson(Map<String, dynamic> j) {
    List<T> list<T>(String k, T Function(Map<String, dynamic>) f) =>
        listOf(j, k).whereType<Map>().map((e) => f(e.cast<String, dynamic>())).toList();
    return WholesaleOptions(
      customers: list('customers', WsCustomer.fromJson),
      stock: list('stock', WsStock.fromJson),
      rates: list('rates', WsRate.fromJson),
      accounts: list('accounts', WsAccount.fromJson),
      groups: list('groups', WsGroup.fromJson),
      nextInvoice: asString(j['nextInvoice']),
      nextBillNo: asString(j['nextBillNo']),
      latestBillNo: asString(j['latestBillNo']),
      purchaseBills: list('purchaseBills', WsPurchaseBill.fromJson),
    );
  }

  WsCustomer? customerByName(String name) {
    final n = name.trim().toLowerCase();
    for (final c in customers) {
      if (c.name.trim().toLowerCase() == n) return c;
    }
    return null;
  }

  WsStock? stockById(String id) {
    for (final s in stock) {
      if (s.id == id) return s;
    }
    return null;
  }

  /// Rate Master rate for a Group Master item: its stock type's rate on the bill
  /// date, else the latest earlier one, else the newest (same as the web page).
  double rateForGroup(WsGroup g, String date) {
    final needle = g.stockType.trim().toLowerCase();
    if (needle.isEmpty) return 0;
    String? stockId;
    for (final s in stock) {
      if (s.name.trim().toLowerCase() == needle) {
        stockId = s.id;
        break;
      }
    }
    final matches = rates
        .where((r) =>
            (stockId != null && r.stockId == stockId) ||
            r.stockName.trim().toLowerCase() == needle)
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    if (matches.isEmpty) return 0;
    for (final r in matches) {
      if (r.date == date) return r.rate;
    }
    for (final r in matches) {
      if (r.date.compareTo(date) <= 0) return r.rate;
    }
    return matches.first.rate;
  }

  /// Rate Master rate for a stock item (accountant bird types).
  double rateForStock(String stockId, String date) {
    if (stockId.isEmpty) return 0;
    var matches = rates.where((r) => r.stockId == stockId).toList();
    if (matches.isEmpty) {
      final st = stockById(stockId);
      final needle = (st?.name ?? '').trim().toLowerCase();
      if (needle.isNotEmpty) {
        matches =
            rates.where((r) => r.stockName.trim().toLowerCase() == needle).toList();
      }
    }
    if (matches.isEmpty) return 0;
    matches.sort((a, b) => b.date.compareTo(a.date));
    WsRate pick = matches.first;
    for (final r in matches) {
      if (r.date.compareTo(date) <= 0) {
        pick = r;
        break;
      }
    }
    return pick.rate > 0 ? pick.rate : 0;
  }
}

/// One bird type on an accountant bill.
class WsTypeLine {
  final String stockItemId;
  final String name;
  final String size;
  final String unit;
  final double birds;
  final double emptyWeight;
  final double loadWeight;
  final double noOfTare; // No. of Box (from the Weights popup)
  final double netWeight;
  final double rate;
  final double amount;

  const WsTypeLine({
    required this.stockItemId,
    this.name = '',
    this.size = '',
    this.unit = '',
    this.birds = 0,
    this.emptyWeight = 0,
    this.loadWeight = 0,
    this.noOfTare = 0,
    this.netWeight = 0,
    this.rate = 0,
    this.amount = 0,
  });

  factory WsTypeLine.fromJson(Map<String, dynamic> j) => WsTypeLine(
        stockItemId: asString(j['stockItemId']),
        name: asString(j['name']),
        size: asString(j['size']),
        unit: asString(j['unit']),
        birds: asDouble(j['birds']),
        emptyWeight: asDouble(j['emptyWeight']),
        loadWeight: asDouble(j['loadWeight']),
        noOfTare: asDouble(j['noOfTare']),
        netWeight: asDouble(j['netWeight']),
        rate: asDouble(j['rate']),
        amount: asDouble(j['amount']),
      );

  String get label => size.isEmpty ? name : '$name ($size)';

  Map<String, dynamic> toJson() => {
        'stockItemId': stockItemId,
        'birds': birds,
        'emptyWeight': emptyWeight,
        'loadWeight': loadWeight,
        if (noOfTare > 0) 'noOfTare': noOfTare,
        'netWeight': netWeight,
        'rate': rate,
      };
}

/// One Group Master item sold on a cashier bill.
class WsGroupItem {
  final String itemName;
  final double qty;
  final double rate; // 0 = use the computed (Rate Master based) rate
  const WsGroupItem({required this.itemName, this.qty = 0, this.rate = 0});

  factory WsGroupItem.fromJson(Map<String, dynamic> j) => WsGroupItem(
        itemName: asString(j['itemName']),
        qty: asDouble(j['qty']),
        rate: asDouble(j['rate']),
      );
}

class WholesaleEntry {
  final String id;
  final String date;
  final String invoice;
  final String party;
  final String phone;
  final String billNo;
  final String dcNo;
  final String slot;
  final String stockType; // retail (cashier) | wholesale (accountant)
  final double totalKg;
  final double amount;
  final double paid;
  final double outstanding;
  final String status;
  final String dueDate;
  final bool overdue;
  final String remarks;
  final String paymentMethod;
  final String accountId;
  final double rateAdjust;
  final double birds;
  final double netWeight;
  final double loadWeight;
  final double emptyWeight;
  final double rate;
  final double originalBirds;
  final double originalLoadWeight;
  final double mortality;
  final double mortalityWeight;
  final double balanceQty;
  final double balanceKg;
  final double beforeLossPct;
  final double afterLossPct;
  final double meatWeight;
  final List<WsTypeLine> typeLines;
  final List<WsGroupItem> groupItems;
  final Map<String, dynamic> raw;

  const WholesaleEntry({
    required this.id,
    required this.date,
    required this.invoice,
    required this.party,
    this.phone = '',
    this.billNo = '',
    this.dcNo = '',
    this.slot = 'slot1',
    this.stockType = '',
    this.totalKg = 0,
    this.amount = 0,
    this.paid = 0,
    this.outstanding = 0,
    this.status = '',
    this.dueDate = '',
    this.overdue = false,
    this.remarks = '',
    this.paymentMethod = '',
    this.accountId = '',
    this.rateAdjust = 0,
    this.birds = 0,
    this.netWeight = 0,
    this.loadWeight = 0,
    this.emptyWeight = 0,
    this.rate = 0,
    this.originalBirds = 0,
    this.originalLoadWeight = 0,
    this.mortality = 0,
    this.mortalityWeight = 0,
    this.balanceQty = 0,
    this.balanceKg = 0,
    this.beforeLossPct = 0,
    this.afterLossPct = 0,
    this.meatWeight = 0,
    this.typeLines = const [],
    this.groupItems = const [],
    this.raw = const {},
  });

  factory WholesaleEntry.fromJson(Map<String, dynamic> j) {
    final party = asString(j['party']).isNotEmpty
        ? asString(j['party'])
        : asString(j['companyName']);
    final amount = asDouble(j['amount']);
    final paid = asDouble(j['paid']);
    return WholesaleEntry(
      id: asString(j['id']),
      date: asString(j['date']),
      invoice: asString(j['invoice']),
      party: party,
      phone: asString(j['phone']),
      billNo: asString(j['billNo']),
      dcNo: asString(j['dcNo']),
      slot: asString(j['slot'], 'slot1'),
      stockType: asString(j['stockType']),
      totalKg: asDouble(j['totalKg']),
      amount: amount,
      paid: paid,
      outstanding: j['outstanding'] == null
          ? (amount - paid > 0 ? amount - paid : 0)
          : asDouble(j['outstanding']),
      status: asString(j['status'], 'Credit'),
      dueDate: asString(j['dueDate']),
      overdue: asBool(j['overdue']),
      remarks: asString(j['remarks']),
      paymentMethod: asString(j['paymentMethod']),
      accountId: asString(j['accountId']),
      rateAdjust: asDouble(j['rateAdjust']),
      birds: asDouble(j['birds']),
      netWeight: asDouble(j['netWeight']),
      loadWeight: asDouble(j['loadWeight']),
      emptyWeight: asDouble(j['emptyWeight']),
      rate: asDouble(j['rate']),
      originalBirds: asDouble(j['originalBirds']),
      originalLoadWeight: asDouble(j['originalLoadWeight']),
      mortality: asDouble(j['mortality']),
      mortalityWeight: asDouble(j['mortalityWeight']),
      balanceQty: asDouble(j['balanceQty']),
      balanceKg: asDouble(j['balanceKg']),
      beforeLossPct: asDouble(j['beforeMortalityLossPct']),
      afterLossPct: asDouble(j['afterMortalityLossPct']),
      meatWeight: asDouble(j['meatWeight']),
      typeLines: listOf(j, 'typeLines')
          .whereType<Map>()
          .map((e) => WsTypeLine.fromJson(e.cast<String, dynamic>()))
          .toList(),
      groupItems: listOf(j, 'groupLineItems')
          .whereType<Map>()
          .map((e) => WsGroupItem.fromJson(e.cast<String, dynamic>()))
          .toList(),
      raw: j,
    );
  }

  bool get isCashierBill => stockType == 'retail';
  String get ref => isCashierBill || billNo.isEmpty ? invoice : '$invoice · Bill $billNo';
  double get kg => netWeight > 0 ? netWeight : totalKg;
}

class WholesaleListResult {
  final String mode;
  final bool canDelete;
  final List<WholesaleEntry> entries;
  final WholesaleOptions options;

  const WholesaleListResult({
    required this.mode,
    required this.canDelete,
    required this.entries,
    required this.options,
  });

  factory WholesaleListResult.fromJson(Map<String, dynamic> j) {
    final entries = listOf(j, 'entries')
        .whereType<Map>()
        .map((e) => WholesaleEntry.fromJson(e.cast<String, dynamic>()))
        .toList();
    // Newest bill first. Dates are yyyy-MM-dd; the server already sorts by insertion.
    entries.sort((a, b) {
      final c = b.date.compareTo(a.date);
      return c != 0 ? c : b.id.compareTo(a.id);
    });
    return WholesaleListResult(
      mode: asString(j['mode'], 'accountant'),
      canDelete: asBool(j['canDelete']),
      entries: entries,
      options: WholesaleOptions.fromJson(
          j['options'] is Map ? (j['options'] as Map).cast<String, dynamic>() : {}),
    );
  }
}

// ──────────────────────────────────────────────────────────────────
// Reprice (after a day's Rate Master rate was corrected)
// ──────────────────────────────────────────────────────────────────
class RateChange {
  final String stockId;
  final String stockName;
  final double oldRate;
  final double newRate;
  const RateChange({
    required this.stockId,
    required this.stockName,
    required this.oldRate,
    required this.newRate,
  });

  factory RateChange.fromJson(Map<String, dynamic> j) => RateChange(
        stockId: asString(j['stockId']),
        stockName: asString(j['stockName']),
        oldRate: asDouble(j['oldRate']),
        newRate: asDouble(j['newRate']),
      );

  Map<String, dynamic> toJson() => {
        'stockId': stockId,
        'stockName': stockName,
        'oldRate': oldRate,
        'newRate': newRate,
      };
}

class RepriceCandidate {
  final String key;
  final String kind; // purchase | wholesalePurchase | wholesaleSale
  final String kindLabel;
  final String billId;
  final String ref;
  final String party;
  final String stockNames;
  final double delta;
  final double oldAmount;
  final double newAmount;
  final bool autoSelect;
  final String note;

  const RepriceCandidate({
    required this.key,
    required this.kind,
    required this.kindLabel,
    required this.billId,
    required this.ref,
    required this.party,
    required this.stockNames,
    required this.delta,
    required this.oldAmount,
    required this.newAmount,
    required this.autoSelect,
    this.note = '',
  });

  factory RepriceCandidate.fromJson(Map<String, dynamic> j) => RepriceCandidate(
        key: asString(j['key']),
        kind: asString(j['kind']),
        kindLabel: asString(j['kindLabel']),
        billId: asString(j['billId']),
        ref: asString(j['ref']),
        party: asString(j['party']),
        stockNames: asString(j['stockNames']),
        delta: asDouble(j['delta']),
        oldAmount: asDouble(j['oldAmount']),
        newAmount: asDouble(j['newAmount']),
        autoSelect: asBool(j['autoSelect']),
        note: asString(j['note']),
      );

  double get diff => newAmount - oldAmount;
}

class RepriceResult {
  final int updated;
  final List<String> failed;
  const RepriceResult({required this.updated, required this.failed});
}

class RateSaveResult {
  final String date;
  final List<RateChange> changes;

  /// True when there was no internet and the rates were kept as a draft.
  final bool queued;
  const RateSaveResult({required this.date, required this.changes, this.queued = false});
}