/// Money the group has actually spent on a trip: who paid for what, how
/// it's shared, and who owes whom at the end. Amounts are whole rupees.
library;

/// One payment: "Rahul paid ₹2,400 for the hotel, shared by everyone".
class TripExpense {
  const TripExpense({
    required this.id,
    required this.label,
    required this.amountInr,
    required this.paidBy,
    this.sharedBy = const [],
    required this.createdAt,
  });

  final String id;
  final String label;
  final int amountInr;

  /// The name of the person who paid, as the group calls them.
  final String paidBy;

  /// Who it's shared between; empty means everyone in the group.
  final List<String> sharedBy;
  final DateTime createdAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'amount': amountInr,
    'paidBy': paidBy,
    if (sharedBy.isNotEmpty) 'sharedBy': sharedBy,
    'createdAt': createdAt.toIso8601String(),
  };

  static TripExpense? fromJson(Object? json) {
    if (json is! Map) return null;
    final j = json.cast<String, dynamic>();
    final amount = (j['amount'] as num?)?.toInt();
    final paidBy = j['paidBy'] as String?;
    if (amount == null || paidBy == null) return null;
    return TripExpense(
      id: j['id'] as String? ?? '${paidBy}_$amount',
      label: j['label'] as String? ?? '',
      amountInr: amount,
      paidBy: paidBy,
      sharedBy: [
        for (final n in j['sharedBy'] as List<dynamic>? ?? const [])
          n.toString(),
      ],
      createdAt:
          DateTime.tryParse(j['createdAt'] as String? ?? '') ?? DateTime(2026),
    );
  }

  static List<TripExpense> listFromJson(Object? json) => [
    if (json is List)
      for (final e in json)
        if (fromJson(e) case final x?) x,
  ];
}

/// "Amit pays Rahul ₹1,200".
class Settlement {
  const Settlement(this.from, this.to, this.amountInr);
  final String from;
  final String to;
  final int amountInr;

  @override
  bool operator ==(Object other) =>
      other is Settlement &&
      other.from == from &&
      other.to == to &&
      other.amountInr == amountInr;

  @override
  int get hashCode => Object.hash(from, to, amountInr);

  @override
  String toString() => '$from → $to ₹$amountInr';
}

/// Everyone named in [people] or in an expense, in the order first seen.
List<String> groupPeople(List<String> people, List<TripExpense> expenses) {
  final seen = <String>[];
  void add(String n) {
    final name = n.trim();
    if (name.isNotEmpty && !seen.contains(name)) seen.add(name);
  }

  people.forEach(add);
  for (final e in expenses) {
    add(e.paidBy);
    e.sharedBy.forEach(add);
  }
  return seen;
}

/// How much each person is up (+) or down (−): what they paid minus their
/// share of everything. Shares are split evenly; the rupee left over from
/// an uneven split goes to the first people in the list, so the balances
/// always add up to zero.
Map<String, int> balances(List<String> people, List<TripExpense> expenses) {
  final everyone = groupPeople(people, expenses);
  final out = {for (final p in everyone) p: 0};
  for (final e in expenses) {
    final among = e.sharedBy.isEmpty ? everyone : groupPeople(e.sharedBy, []);
    if (among.isEmpty) continue;
    out[e.paidBy.trim()] = (out[e.paidBy.trim()] ?? 0) + e.amountInr;
    final each = e.amountInr ~/ among.length;
    var extra = e.amountInr - each * among.length;
    for (final p in among) {
      final share = each + (extra > 0 ? 1 : 0);
      if (extra > 0) extra--;
      out[p] = (out[p] ?? 0) - share;
    }
  }
  return out;
}

/// The fewest payments that square everyone up: the person owed the most is
/// paid by the person who owes the most, and so on.
List<Settlement> settleUp(List<String> people, List<TripExpense> expenses) {
  final b = balances(people, expenses);
  final owed = [
    for (final e in b.entries)
      if (e.value > 0) [e.key, e.value],
  ];
  final owing = [
    for (final e in b.entries)
      if (e.value < 0) [e.key, -e.value],
  ];
  int byAmount(List<Object> a, List<Object> b) =>
      (b[1] as int).compareTo(a[1] as int);
  final result = <Settlement>[];
  while (owed.isNotEmpty && owing.isNotEmpty) {
    owed.sort(byAmount);
    owing.sort(byAmount);
    final to = owed.first;
    final from = owing.first;
    final amount = (to[1] as int) < (from[1] as int)
        ? to[1] as int
        : from[1] as int;
    result.add(Settlement(from[0] as String, to[0] as String, amount));
    to[1] = (to[1] as int) - amount;
    from[1] = (from[1] as int) - amount;
    if (to[1] == 0) owed.removeAt(0);
    if (from[1] == 0) owing.removeAt(0);
  }
  return result;
}

/// Total the group has paid so far.
int totalSpent(List<TripExpense> expenses) =>
    expenses.fold(0, (sum, e) => sum + e.amountInr);
