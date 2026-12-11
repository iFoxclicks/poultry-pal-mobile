import '../utils/parsing.dart';
import '../models/models.dart';
import 'api_client.dart';
import 'draft_queue.dart';

class StockService {
  static Future<List<StockItem>> getStock({String? type}) async {
    final queryParams = type != null ? {'type': type} : null;
    final res = await ApiClient.get('/stock', queryParams: queryParams);
    return listOf(res, 'stock')
        .whereType<Map<String, dynamic>>()
        .map(StockItem.fromJson)
        .toList();
  }
}

class SalesService {
  static Future<List<RetailSale>> getRetailSales() async {
    final res = await ApiClient.get('/sales/retail');
    return listOf(res, 'sales')
        .whereType<Map<String, dynamic>>()
        .map(RetailSale.fromJson)
        .toList();
  }

  static Future<String> createRetailSale({
    required String billNo,
    required String customer,
    String? phone,
    String paymentMethod = 'Cash',
    required List<SaleItem> items,
  }) async {
    final totalKg = items.fold<double>(0, (sum, i) => sum + i.qty);
    final amount = items.fold<double>(0, (sum, i) => sum + i.total);
    final date = _formatDate(DateTime.now());

    final res = await ApiClient.post('/sales/retail', {
      'date': date,
      'billNo': billNo,
      'customer': customer,
      if (phone != null && phone.isNotEmpty) 'phone': phone,
      'totalKg': totalKg,
      'amount': amount,
      'paymentMethod': paymentMethod,
      'items': items.map((i) => i.toJson()).toList(),
    });
    return res['id'];
  }

  static Future<void> settleWholesaleSale(String id) async {
    await ApiClient.patch('/sales/wholesale', {'id': id});
  }

  // ✅ NEW — Applies a receipt amount to an open wholesale sale and
  // recomputes paid/outstanding/status so it drops off Pending Receipts.
  static Future<void> applyAmountToSale(String id, double amount) async {
    final sales = await getWholesaleSales();
    WholesaleSaleSummary? sale;
    for (final s in sales) {
      if (s.id == id) {
        sale = s;
        break;
      }
    }
    if (sale == null) throw Exception('Sale not found');

    final total = sale.amount;
    final currentPaid = (total - sale.outstanding).clamp(0.0, total);
    final newPaid = (currentPaid + amount).clamp(0.0, total);
    final newOutstanding = (total - newPaid).clamp(0.0, total);
    final status = newPaid >= total - 0.01
        ? 'Paid'
        : (newPaid > 0.01 ? 'Partial' : 'Credit');

    await ApiClient.patch('/sales/wholesale', {
      'id': id,
      'paid': newPaid,
      'outstanding': newOutstanding,
      'status': status,
    });
  }

  static Future<List<WholesaleSaleSummary>> getWholesaleSales() async {
    final res = await ApiClient.get('/sales/wholesale');
    return listOf(res, 'sales')
        .whereType<Map<String, dynamic>>()
        .map(WholesaleSaleSummary.fromJson)
        .toList();
  }

  static String _formatDate(DateTime d) {
    final dd = d.day.toString().padLeft(2, '0');
    final mm = d.month.toString().padLeft(2, '0');
    return '$dd/$mm/${d.year}';
  }
}

class WholesaleSaleSummary {
  final String id;
  final String invoice;
  final String party;
  final String date;
  final double amount;
  final double outstanding;
  final String status;

  WholesaleSaleSummary({
    this.id = '',
    required this.invoice,
    required this.party,
    this.date = '',
    required this.amount,
    required this.outstanding,
    required this.status,
  });

  factory WholesaleSaleSummary.fromJson(Map<String, dynamic> json) {
    final invoice = asString(json['invoice']).isNotEmpty
        ? asString(json['invoice'])
        : asString(json['billNo']);
    return WholesaleSaleSummary(
      id: asString(json['id']),
      invoice: invoice,
      party: asString(json['party']),
      date: asString(json['date']),
      amount: asDouble(json['amount']),
      outstanding: asDouble(json['outstanding']),
      status: asString(json['status']),
    );
  }
}

class PartyService {
  static Future<List<PartyDue>> getParties() async {
    final res = await ApiClient.get('/parties');
    return listOf(res, 'parties')
        .whereType<Map<String, dynamic>>()
        .map(PartyDue.fromJson)
        .toList();
  }

  // Full party master list (for pickers such as Receipts / Payments).
  static Future<List<PartyDue>> getAllParties() async {
    final res = await ApiClient.get('/parties', queryParams: {'all': '1'});
    return listOf(res, 'parties')
        .whereType<Map<String, dynamic>>()
        .map(PartyDue.fromJson)
        .toList();
  }
}

class DashboardService {
  static Future<DashboardData> getDashboard({
    String? scope,             // 'retail' | 'wholesale' | null
    String period = 'daily',   // 'daily' | 'monthly' | 'yearly'
  }) async {
    final params = <String, String>{
      'expensePeriod': period,
      if (scope != null) 'scope': scope,
    };
    final res = await ApiClient.get('/reports/dashboard', queryParams: params);
    return DashboardData.fromJson(res as Map<String, dynamic>);
  }
}

class EmployeeService {
  static Future<List<Employee>> getEmployees({String? type}) async {
    final res = await ApiClient.get('/employees',
        queryParams: type != null ? {'type': type} : null);
    return listOf(res, 'employees')
        .whereType<Map<String, dynamic>>()
        .map(Employee.fromJson)
        .toList();
  }
}

// ──────────────────────────────────────────────────────────────────
// Self-service selfie attendance (role "employee")
// ──────────────────────────────────────────────────────────────────
class SelfAttendanceService {
  /// Today's status: {employee:{id,name,designation}, date, record:{...}|null}
  static Future<Map<String, dynamic>> today() async {
    final res = await ApiClient.get('/attendance/self');
    return Map<String, dynamic>.from(res as Map);
  }

  /// [type] is 'in' or 'out'. [photoBase64] is a JPEG without the data: prefix.
  static Future<void> punch({
    required String type,
    required String photoBase64,
    required double lat,
    required double lng,
    double? accuracy,
    bool mocked = false,
  }) async {
    await ApiClient.post('/attendance/self', {
      'type': type,
      'photo': photoBase64,
      'lat': lat,
      'lng': lng,
      if (accuracy != null) 'accuracy': accuracy,
      'mocked': mocked,
    });
  }

  /// Selfie + location for admin / cashier / accountant review.
  static Future<Map<String, dynamic>> proof(String photoId) async {
    final res = await ApiClient.get('/attendance/photo', queryParams: {'id': photoId});
    return Map<String, dynamic>.from(res as Map);
  }

  /// Logged-in employee's own attendance for a month (calendar).
  static Future<List<AttendanceRecord>> month(int year, int month) async {
    final res = await ApiClient.get('/attendance/self-month',
        queryParams: {'year': '$year', 'month': '$month'});
    return listOf(res, 'attendance')
        .whereType<Map<String, dynamic>>()
        .map(AttendanceRecord.fromJson)
        .toList();
  }
}

// ──────────────────────────────────────────────────────────────────
// Attendance — extended for the mobile attendance screen
// ──────────────────────────────────────────────────────────────────
class AttendanceService {
  /// Today (or a specific ISO date) — pass `date` to load a past/future day.
  static Future<List<AttendanceRecord>> getToday({
    String? type,
    String? date,
  }) async {
    final queryParams = <String, String>{
      if (type != null) 'type': type,
      if (date != null) 'date': date,
    };
    final res = await ApiClient.get(
      '/attendance',
      queryParams: queryParams.isEmpty ? null : queryParams,
    );
    return listOf(res, 'attendance')
        .whereType<Map<String, dynamic>>()
        .map(AttendanceRecord.fromJson)
        .toList();
  }

  /// Month slice for one employee — used by the calendar dialog.
  static Future<List<AttendanceRecord>> getForEmployeeInMonth(
    String employeeId,
    int year,
    int month,
  ) async {
    final mm = month.toString().padLeft(2, '0');
    final res = await ApiClient.get(
      '/attendance',
      queryParams: {
        'employeeId': employeeId,
        'from': '$year-$mm-01',
        'to': '$year-$mm-31',
      },
    );
    return listOf(res, 'attendance')
        .whereType<Map<String, dynamic>>()
        .map(AttendanceRecord.fromJson)
        .toList();
  }

  /// Check in — optional `date` and pre-computed `status` (Present / Late / Half Day).
  static Future<void> checkIn(
    String employeeId, {
    bool isHoliday = false,
    double? customRate,
    String? date,
    String? status,
  }) async {
    await ApiClient.post('/attendance/check-in', {
      'employeeId': employeeId,
      if (date != null) 'date': date,
      if (status != null) 'status': status,
      if (isHoliday) 'isHoliday': isHoliday,
      if (isHoliday && customRate != null) 'customRate': customRate,
    });
  }

  /// Check out — optional `date` for back-fill / historic fix.
  static Future<void> checkOut(
    String employeeId, {
    String? date,
  }) async {
    await ApiClient.post('/attendance/check-out', {
      'employeeId': employeeId,
      if (date != null) 'date': date,
    });
  }

  /// Mark a status (leave, half-day, absent…) without check-in/out.
  static Future<void> markStatus(
    String employeeId, {
    required String date,
    required String status,
  }) async {
    await ApiClient.post('/attendance/mark', {
      'employeeId': employeeId,
      'date': date,
      'status': status,
    });
  }

  /// Upsert — used by the edit sheet and calendar. POSTs when id is empty,
  /// PATCHes when the record already exists.
  static Future<void> upsert(AttendanceRecord record) async {
    final body = record.toJson();
    if (record.id.isEmpty) {
      await ApiClient.post('/attendance', body);
    } else {
      await ApiClient.patch('/attendance/${record.id}', body);
    }
  }
}

// ──────────────────────────────────────────────────────────────────
// Accounts (cash / bank)
// ──────────────────────────────────────────────────────────────────
class AccountService {
  static Future<List<Account>> getAccounts() async {
    final res = await ApiClient.get('/accounts');
    return listOf(res, 'accounts')
        .whereType<Map<String, dynamic>>()
        .map(Account.fromJson)
        .toList();
  }
}

// ──────────────────────────────────────────────────────────────────
// Purchases (supplier bills for outstanding payments)
// ──────────────────────────────────────────────────────────────────
class PurchaseService {
  static Future<List<PurchaseSummary>> getPurchases() async {
    final res = await ApiClient.get('/purchases');
    return listOf(res, 'purchases')
        .whereType<Map<String, dynamic>>()
        .map(PurchaseSummary.fromJson)
        .toList();
  }

  // ✅ NEW — Marks a supplier bill fully paid without creating a voucher.
  static Future<void> settlePurchase(String id) async {
    await ApiClient.patch('/purchases', {'id': id});
  }

  // ✅ NEW — Applies a payment amount to an open supplier bill and
  // recomputes paid/outstanding/status so it drops off Pending Payments.
  static Future<void> applyAmountToPurchase(String id, double amount) async {
    final purchases = await getPurchases();
    PurchaseSummary? purchase;
    for (final p in purchases) {
      if (p.id == id) {
        purchase = p;
        break;
      }
    }
    if (purchase == null) throw Exception('Purchase not found');

    final total = purchase.amount;
    final currentPaid = purchase.paid.clamp(0.0, total);
    final newPaid = (currentPaid + amount).clamp(0.0, total);
    final newOutstanding = (total - newPaid).clamp(0.0, total);
    final status = newPaid >= total - 0.01
        ? 'Paid'
        : (newPaid > 0.01 ? 'Partial' : 'Credit');

    await ApiClient.patch('/purchases', {
      'id': id,
      'paid': newPaid,
      'outstanding': newOutstanding,
      'status': status,
    });
  }
}

// ──────────────────────────────────────────────────────────────────
// Vouchers (receipts & payments)
// ──────────────────────────────────────────────────────────────────
class VoucherService {
  static Future<List<Voucher>> getVouchers({String? scope}) async {
    final res = await ApiClient.get(
      '/vouchers',
      queryParams: scope != null ? {'scope': scope} : null,
    );
    return listOf(res, 'vouchers')
        .whereType<Map<String, dynamic>>()
        .map(Voucher.fromJson)
        .toList();
  }

  /// Returns true when there was no internet and the voucher was kept as a draft.
  static Future<bool> createVoucher({
    required String type,
    required String date,
    required String party,
    String? partyId,
    required double amount,
    required String accountId,
    String? refNo,
    String? narration,
    bool allowDraft = true,
  }) async {
    final r = await DraftQueue.post(
      form: type == 'receipt' ? 'Receipt' : 'Payment',
      summary: '$party · ₹${amount.toStringAsFixed(2)}',
      path: '/vouchers',
      allowDraft: allowDraft,
      body: {
        'type': type,
        'date': date,
        'party': party,
        if (partyId != null && partyId.isNotEmpty) 'partyId': partyId,
        'amount': amount,
        'accountId': accountId,
        if (refNo != null) 'refNo': refNo,
        if (narration != null) 'narration': narration,
      },
    );
    return r.queued;
  }

  static Future<void> updateVoucher({
    required String id,
    String? date,
    String? party,
    double? amount,
    String? refNo,
    String? narration,
  }) async {
    await ApiClient.patch('/vouchers/$id', {
      if (date != null) 'date': date,
      if (party != null) 'party': party,
      if (amount != null) 'amount': amount,
      if (refNo != null) 'refNo': refNo,
      if (narration != null) 'narration': narration,
    });
  }

  static Future<void> deleteVoucher(String id) async {
    await ApiClient.delete('/vouchers/$id');
  }
}

// ──────────────────────────────────────────────────────────────────
// Expenditure
// ──────────────────────────────────────────────────────────────────
class ExpenditureService {
  static Future<ExpenditureBundle> getAll({String? scope}) async {
    final res = await ApiClient.get(
      '/expenditure',
      queryParams: scope != null ? {'scope': scope} : null,
    );
    return ExpenditureBundle(
      expenses: listOf(res, 'expenditure')
          .whereType<Map<String, dynamic>>()
          .map(Expenditure.fromJson)
          .toList(),
      heads: listOf(res, 'heads')
          .map((e) => asString(e))
          .where((e) => e.isNotEmpty)
          .toList(),
      vendors: listOf(res, 'vendors')
          .map((e) => asString(e))
          .where((e) => e.isNotEmpty)
          .toList(),
    );
  }

  /// Returns the bill number; `queued` is true when there was no internet and the
  /// expense was kept as a draft.
  static Future<({String billNo, bool queued})> create({
    required String date,
    required String head,
    required double amount,
    String accountId = '',
    Map<String, dynamic>? newAccount,
    String? vendor,
    String? notes,
    bool isWholesale = false,
  }) async {
    final r = await DraftQueue.post(
      form: 'Expense',
      summary: '$head · ₹${amount.toStringAsFixed(2)}',
      path: '/expenditure',
      body: {
        'date': date,
        'head': head,
        'amount': amount,
        if (accountId.isNotEmpty) 'accountId': accountId,
        if (newAccount != null) 'newAccount': newAccount,
        if (vendor != null && vendor.isNotEmpty) 'vendor': vendor,
        'notes': notes ?? '',
        'isWholesaleExpense': isWholesale,
      },
    );
    if (r.queued) return (billNo: '', queued: true);
    final res = r.data;
    return (billNo: asString(res is Map ? res['billNo'] : ''), queued: false);
  }

  /// Same as [create] but also returns the new entry's id (needed to link a driver expense to it).
  static Future<({String id, String billNo})> createWithId({
    required String date,
    required String head,
    required double amount,
    String accountId = '',
    Map<String, dynamic>? newAccount,
    String? vendor,
    String? notes,
    bool isWholesale = false,
    bool fromDriverAdvance = false,
  }) async {
    final res = await ApiClient.post('/expenditure', {
      if (fromDriverAdvance) 'fromDriverAdvance': true,
      'date': date,
      'head': head,
      'amount': amount,
      if (accountId.isNotEmpty) 'accountId': accountId,
      if (newAccount != null) 'newAccount': newAccount,
      if (vendor != null && vendor.isNotEmpty) 'vendor': vendor,
      'notes': notes ?? '',
      'isWholesaleExpense': isWholesale,
    });
    return (
      id: asString(res is Map ? res['id'] : ''),
      billNo: asString(res is Map ? res['billNo'] : ''),
    );
  }

  static Future<void> update({
    required String id,
    required String date,
    required String head,
    required double amount,
    String? vendor,
    String? notes,
    bool? isWholesale,
  }) async {
    await ApiClient.patch('/expenditure/$id', {
      'date': date,
      'head': head,
      'amount': amount,
      'vendor': vendor ?? '',
      'notes': notes ?? '',
      if (isWholesale != null) 'isWholesaleExpense': isWholesale,
    });
  }

  /// Returns true if the money went back to the account that paid it.
  static Future<bool> delete(String id) async {
    final res = await ApiClient.delete('/expenditure/$id');
    return res is Map && res['refunded'] == true;
  }
}

class OrderService {
  static Future<OrderOptions> getOptions() async {
    final res = await ApiClient.get('/orders/options');
    final types = listOf(res, 'birdTypes').whereType<Map<String, dynamic>>().map((m) {
      final sizes = (m['sizes'] is List ? m['sizes'] as List : const [])
          .map((e) => e.toString())
          .toList();
      return BirdTypeOption(
          name: asString(m['name']),
          sizes: sizes,
          image: asStringOrNull(m['image']));
    }).toList();
    final cuts = listOf(res, 'cuts').map((e) => e.toString()).toList();
    final channel = asString(res['channel']) == 'wholesale' ? 'wholesale' : 'retail';
    return OrderOptions(birdTypes: types, cuts: cuts, channel: channel);
  }

  /// Customer: own orders. Cashier/admin: all orders (optionally by status).
  static Future<List<CustomerOrder>> getOrders({String? status}) async {
    final res = await ApiClient.get('/orders',
        queryParams: status != null ? {'status': status} : null);
    return listOf(res, 'orders')
        .whereType<Map<String, dynamic>>()
        .map(CustomerOrder.fromJson)
        .toList();
  }

  /// `queued` is true when there was no internet: the order is kept on the phone and
  /// placed automatically when the internet is back.
  static Future<({String orderNo, bool queued})> placeOrder(List<OrderItem> items,
      {String? note}) async {
    final r = await DraftQueue.post(
      form: 'Order',
      summary: '${items.length} item${items.length == 1 ? '' : 's'}',
      path: '/orders',
      body: {
        'items': items.map((i) => i.toJson()).toList(),
        if (note != null && note.isNotEmpty) 'note': note,
      },
    );
    if (r.queued) return (orderNo: '', queued: true);
    return (orderNo: asString(r.data['orderNo']), queued: false);
  }

  static Future<void> setStatus(String id, String status, {String? staffNote}) async {
    await ApiClient.patch('/orders/$id', {
      'status': status,
      if (staffNote != null && staffNote.isNotEmpty) 'staffNote': staffNote,
    });
  }
}

/// Staff-managed photos of bird types (shown to customers on the order screen).
class BirdImageService {
  /// { lower-case name : base64 jpeg }
  static Future<Map<String, String>> list() async {
    final res = await ApiClient.get('/bird-images');
    final m = res is Map ? res['images'] : null;
    if (m is! Map) return {};
    return m.map((k, v) => MapEntry(k.toString(), v.toString()));
  }

  /// Expense head names (so staff can put a picture on each head).
  static Future<List<String>> heads() async {
    final res = await ApiClient.get('/bird-images');
    return listOf(res, 'heads').map((e) => e.toString()).toList();
  }

  static Future<void> save(String name, String base64Jpeg) async {
    await ApiClient.put('/bird-images', {'name': name, 'image': base64Jpeg});
  }

  static Future<void> remove(String name) async {
    await ApiClient.delete('/bird-images?name=${Uri.encodeQueryComponent(name)}');
  }
}