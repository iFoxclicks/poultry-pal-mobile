import '../utils/parsing.dart';

// Response of GET /reports/daily — the same figures the web Daily Reports page
// shows, worked out by the server for any date range.

class ChannelTotals {
  final double amount;
  final double kg;
  final int count;
  const ChannelTotals({this.amount = 0, this.kg = 0, this.count = 0});

  factory ChannelTotals.fromJson(dynamic j) {
    final m = j is Map ? j : const {};
    return ChannelTotals(
      amount: asDouble(m['amount']),
      kg: asDouble(m['kg']),
      count: asDouble(m['count']).round(),
    );
  }
}

class NamedAmount {
  final String name;
  final double amount;
  const NamedAmount(this.name, this.amount);
}

class ExpenseRow {
  final String date, head, vendor, mode, notes;
  final double amount;
  const ExpenseRow({
    required this.date,
    required this.head,
    required this.vendor,
    required this.mode,
    required this.notes,
    required this.amount,
  });
}

class VoucherRow {
  final String date, type, party, mode;
  final double amount;
  const VoucherRow({
    required this.date,
    required this.type,
    required this.party,
    required this.mode,
    required this.amount,
  });
  bool get isReceipt => type == 'receipt';
}

class PayRow {
  final String date, name, kind, mode;
  final double amount;
  const PayRow({
    required this.date,
    required this.name,
    required this.kind,
    required this.mode,
    required this.amount,
  });
}

class StockMove {
  final String item;
  final double opening, inward, outward, adjustment, closing;
  const StockMove({
    required this.item,
    required this.opening,
    required this.inward,
    required this.outward,
    required this.adjustment,
    required this.closing,
  });
}

class DailyReport {
  final String from;
  final String to;
  final String scope;

  final ChannelTotals retailSales;
  final ChannelTotals wholesaleSales;
  final ChannelTotals retailPurchases;
  final ChannelTotals wholesalePurchases;

  final double payablesTotal; // all time, not limited to the period
  final List<NamedAmount> payablesTop;

  final double expenseTotal;
  final int expenseCount;
  final List<NamedAmount> expenseByHead;
  final List<ExpenseRow> expenseRows;

  final double voucherReceived;
  final double voucherPaid;
  final int voucherCount;
  final List<VoucherRow> voucherRows;

  final double payTotal;
  final int payCount;
  final List<PayRow> payRows;

  final double openingCash, cashReceipts, cashPayments, closingCash;
  final double bankBalance, bankReceipts, bankPayments;

  final List<StockMove> stock;

  const DailyReport({
    required this.from,
    required this.to,
    required this.scope,
    required this.retailSales,
    required this.wholesaleSales,
    required this.retailPurchases,
    required this.wholesalePurchases,
    required this.payablesTotal,
    required this.payablesTop,
    required this.expenseTotal,
    required this.expenseCount,
    required this.expenseByHead,
    required this.expenseRows,
    required this.voucherReceived,
    required this.voucherPaid,
    required this.voucherCount,
    required this.voucherRows,
    required this.payTotal,
    required this.payCount,
    required this.payRows,
    required this.openingCash,
    required this.cashReceipts,
    required this.cashPayments,
    required this.closingCash,
    required this.bankBalance,
    required this.bankReceipts,
    required this.bankPayments,
    required this.stock,
  });

  double get salesTotal => retailSales.amount + wholesaleSales.amount;
  double get purchaseTotal => retailPurchases.amount + wholesalePurchases.amount;
  double get salesKg => retailSales.kg + wholesaleSales.kg;
  int get salesCount => retailSales.count + wholesaleSales.count;

  /// Sales minus everything paid out for the period.
  double get net => salesTotal - purchaseTotal - expenseTotal - payTotal;

  factory DailyReport.fromJson(Map<String, dynamic> j) {
    Map m(dynamic v) => v is Map ? v : const {};
    List l(dynamic v) => v is List ? v : const [];

    final sales = m(j['sales']);
    final purchases = m(j['purchases']);
    final payables = m(j['payables']);
    final expenses = m(j['expenses']);
    final vouchers = m(j['vouchers']);
    final pay = m(j['pay']);
    final cash = m(j['cash']);

    return DailyReport(
      from: asString(j['from']),
      to: asString(j['to']),
      scope: asString(j['scope'], 'all'),
      retailSales: ChannelTotals.fromJson(sales['retail']),
      wholesaleSales: ChannelTotals.fromJson(sales['wholesale']),
      retailPurchases: ChannelTotals.fromJson(purchases['retail']),
      wholesalePurchases: ChannelTotals.fromJson(purchases['wholesale']),
      payablesTotal: asDouble(payables['total']),
      payablesTop: l(payables['top'])
          .whereType<Map>()
          .map((e) => NamedAmount(asString(e['name'], 'Unknown'), asDouble(e['amount'])))
          .toList(),
      expenseTotal: asDouble(expenses['total']),
      expenseCount: asDouble(expenses['count']).round(),
      expenseByHead: l(expenses['byHead'])
          .whereType<Map>()
          .map((e) => NamedAmount(asString(e['head'], 'Other'), asDouble(e['amount'])))
          .toList(),
      expenseRows: l(expenses['rows'])
          .whereType<Map>()
          .map((e) => ExpenseRow(
                date: asString(e['date']),
                head: asString(e['head']),
                vendor: asString(e['vendor']),
                mode: asString(e['mode']),
                notes: asString(e['notes']),
                amount: asDouble(e['amount']),
              ))
          .toList(),
      voucherReceived: asDouble(vouchers['received']),
      voucherPaid: asDouble(vouchers['paid']),
      voucherCount: asDouble(vouchers['count']).round(),
      voucherRows: l(vouchers['rows'])
          .whereType<Map>()
          .map((e) => VoucherRow(
                date: asString(e['date']),
                type: asString(e['type']),
                party: asString(e['party']),
                mode: asString(e['mode']),
                amount: asDouble(e['amount']),
              ))
          .toList(),
      payTotal: asDouble(pay['total']),
      payCount: asDouble(pay['count']).round(),
      payRows: l(pay['rows'])
          .whereType<Map>()
          .map((e) => PayRow(
                date: asString(e['date']),
                name: asString(e['name']),
                kind: asString(e['kind']),
                mode: asString(e['mode']),
                amount: asDouble(e['amount']),
              ))
          .toList(),
      openingCash: asDouble(cash['openingCash']),
      cashReceipts: asDouble(cash['receipts']),
      cashPayments: asDouble(cash['payments']),
      closingCash: asDouble(cash['closingCash']),
      bankBalance: asDouble(cash['bankBalance']),
      bankReceipts: asDouble(cash['bankReceipts']),
      bankPayments: asDouble(cash['bankPayments']),
      stock: l(j['stock'])
          .whereType<Map>()
          .map((e) => StockMove(
                item: asString(e['item'], 'Unknown'),
                opening: asDouble(e['opening']),
                inward: asDouble(e['inward']),
                outward: asDouble(e['outward']),
                adjustment: asDouble(e['adjustment']),
                closing: asDouble(e['closing']),
              ))
          .toList(),
    );
  }
}