import '../utils/parsing.dart';

/// One line of a cross-channel draft (matches web InterChannelDraftItem).
class InterChannelItem {
  final String itemName;
  final String? size;
  final int noOfBirds;
  final double kgs;
  final double rate;
  final double amount;

  InterChannelItem({
    required this.itemName,
    this.size,
    required this.noOfBirds,
    required this.kgs,
    required this.rate,
    required this.amount,
  });

  factory InterChannelItem.fromJson(Map<String, dynamic> j) => InterChannelItem(
        itemName: asString(j['itemName']),
        size: asStringOrNull(j['size']),
        noOfBirds: asDouble(j['noOfBirds']).round(),
        kgs: asDouble(j['kgs']),
        rate: asDouble(j['rate']),
        amount: asDouble(j['amount']),
      );
}

/// Wholesale sale <-> retail purchase entry waiting for the other desk.
///  - wholesale_to_retail: wholesale sale -> retail cashier's purchase
///  - retail_to_wholesale: retail purchase -> wholesale accountant's sale
class InterChannelDraft {
  final String id;
  final String direction;
  final String status; // pending | accepted | rejected | cancelled
  final String date;
  final String sourcePartyName;
  final String sourceRef;
  final List<InterChannelItem> items;
  final int totalBirds;
  final double totalKg;
  final double amount;
  final double paid;
  final String? remarks;
  final String? rejectReason;

  InterChannelDraft({
    required this.id,
    required this.direction,
    required this.status,
    required this.date,
    required this.sourcePartyName,
    required this.sourceRef,
    required this.items,
    required this.totalBirds,
    required this.totalKg,
    required this.amount,
    required this.paid,
    this.remarks,
    this.rejectReason,
  });

  factory InterChannelDraft.fromJson(Map<String, dynamic> j) => InterChannelDraft(
        id: asString(j['id'] ?? j['_id']),
        direction: asString(j['direction']),
        status: asString(j['status'], 'pending'),
        date: asString(j['date']),
        sourcePartyName: asString(j['sourcePartyName']),
        sourceRef: asString(j['sourceRef']),
        items: (j['items'] is List ? j['items'] as List : const [])
            .whereType<Map<String, dynamic>>()
            .map(InterChannelItem.fromJson)
            .toList(),
        totalBirds: asDouble(j['totalBirds']).round(),
        totalKg: asDouble(j['totalKg']),
        amount: asDouble(j['amount']),
        paid: asDouble(j['paid']),
        remarks: asStringOrNull(j['remarks']),
        rejectReason: asStringOrNull(j['rejectReason']),
      );

  bool get isPending => status == 'pending';

  /// True when this draft is a wholesale sale that the retail cashier confirms.
  bool get isWholesaleToRetail => direction == 'wholesale_to_retail';
}
