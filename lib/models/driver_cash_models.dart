import '../utils/parsing.dart';

class CashHandover {
  final String status; // submitted | confirmed
  final double countedCash;
  final double expectedAtSubmit;
  final double difference;
  final String note;
  final String confirmedByName;

  const CashHandover({
    required this.status,
    this.countedCash = 0,
    this.expectedAtSubmit = 0,
    this.difference = 0,
    this.note = '',
    this.confirmedByName = '',
  });

  bool get isConfirmed => status == 'confirmed';

  factory CashHandover.fromJson(Map<String, dynamic> j) => CashHandover(
        status: asString(j['status'], 'submitted'),
        countedCash: asDouble(j['countedCash']),
        expectedAtSubmit: asDouble(j['expectedAtSubmit']),
        difference: asDouble(j['difference']),
        note: asString(j['note']),
        confirmedByName: asString(j['confirmedByName']),
      );
}

class CashGiven {
  final double amount;
  final String note;
  final String givenByName;
  const CashGiven({this.amount = 0, this.note = '', this.givenByName = ''});

  factory CashGiven.fromJson(Map<String, dynamic> j) => CashGiven(
        amount: asDouble(j['amount']),
        note: asString(j['note']),
        givenByName: asString(j['givenByName']),
      );
}

/// One driver's cash position for one day.
class DriverCashSummary {
  final String employeeId;
  final String driverName;
  final String date;
  final double cashGiven;
  final double cashCollected;
  final double paidToFarm;
  final double tripExpenses;
  final double expected;
  final List<CashGiven> given;
  final CashHandover? handover;

  const DriverCashSummary({
    required this.employeeId,
    required this.driverName,
    required this.date,
    this.cashGiven = 0,
    this.cashCollected = 0,
    this.paidToFarm = 0,
    this.tripExpenses = 0,
    this.expected = 0,
    this.given = const [],
    this.handover,
  });

  factory DriverCashSummary.fromJson(Map<String, dynamic> j) => DriverCashSummary(
        employeeId: asString(j['employeeId']),
        driverName: asString(j['driverName']),
        date: asString(j['date']),
        cashGiven: asDouble(j['cashGiven']),
        cashCollected: asDouble(j['cashCollected']),
        paidToFarm: asDouble(j['paidToFarm']),
        tripExpenses: asDouble(j['tripExpenses']),
        expected: asDouble(j['expected']),
        given: j['given'] is List
            ? (j['given'] as List).whereType<Map<String, dynamic>>().map(CashGiven.fromJson).toList()
            : const [],
        handover: j['handover'] is Map<String, dynamic>
            ? CashHandover.fromJson(j['handover'] as Map<String, dynamic>)
            : null,
      );
}

class DriverRef {
  final String id;
  final String name;
  const DriverRef(this.id, this.name);
}
