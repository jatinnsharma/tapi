import 'planner_input.dart';

/// What a traveller typed into "Where to?", read the way they meant it.
///
/// People type whole requests there, often in Hinglish:
/// "kal se 3 din Kasol, 4 log, budget 8k per head". This pulls out the
/// days, start date, people, ₹ budget, food and starting point, and keeps
/// only the place as the destination. It's plain rules (no AI), so it works
/// offline and always gives the same answer.
class TripRequest {
  const TripRequest({
    required this.destination,
    this.days,
    this.startDate,
    this.travellers,
    this.budgetPerPersonInr,
    this.budgetTotalInr,
    this.food,
    this.from,
    this.companion,
  });

  /// The place, with everything else taken out. Empty when no place was
  /// left.
  final String destination;
  final int? days;
  final DateTime? startDate;
  final int? travellers;
  final int? budgetPerPersonInr;

  /// A budget given for everyone together ("budget 20k total", or a ₹
  /// figure without "per head").
  final int? budgetTotalInr;
  final FoodPreference? food;
  final String? from;
  final TripCompanion? companion;

  /// The ₹ budget for one person, from a per-head figure or the total
  /// split between the people going.
  int? get perPersonInr =>
      budgetPerPersonInr ??
      (budgetTotalInr != null && (travellers ?? 0) > 0
          ? (budgetTotalInr! / travellers!).round()
          : null);

  /// True when the text held more than a place name.
  bool get foundDetails =>
      days != null ||
      startDate != null ||
      travellers != null ||
      budgetPerPersonInr != null ||
      budgetTotalInr != null ||
      food != null ||
      from != null ||
      companion != null;

  /// One short phrase per thing understood, for an "Understood: …" line.
  List<String> get summary => [
    if (destination.isNotEmpty) destination,
    if (days != null) days == 1 ? '1 day' : '$days days',
    if (startDate != null) 'from ${shortDate(startDate!)}',
    if (travellers != null)
      travellers == 1 ? 'just you' : '$travellers people'
    else if (companion != null)
      companion!.label.toLowerCase(),
    if (budgetPerPersonInr != null)
      '${formatInr(budgetPerPersonInr!)} each'
    else if (budgetTotalInr != null)
      '${formatInr(budgetTotalInr!)} in total',
    if (food != null) food!.label.toLowerCase(),
    if (from != null) 'leaving from $from',
  ];
}

/// Reads [text] as a trip request. [today] decides "kal", "parso" and
/// weekdays.
TripRequest parseTripRequest(String text, {required DateTime today}) {
  final day0 = DateTime(today.year, today.month, today.day);
  var rest = ' $text ';

  // Takes the first match of [pattern] that [accept] keeps out of [rest].
  RegExpMatch? take(String pattern, {bool Function(RegExpMatch m)? accept}) {
    final re = RegExp(pattern, caseSensitive: false);
    for (final m in re.allMatches(rest)) {
      if (accept != null && !accept(m)) continue;
      rest = '${rest.substring(0, m.start)} , ${rest.substring(m.end)}';
      return m;
    }
    return null;
  }

  // Start date. "se"/"from"/"onwards" after it only says "starting".
  const lead = r'(?:\b(?:from|on|starting|starting\s+on)\s+)?';
  const tail = r'(?:\s+(?:se|from|onwards|ko))?\b';
  DateTime? start;
  int? weekendDays;

  if (take('$lead\\b(?:aaj|today)\\b$tail') != null) {
    start = day0;
  } else if (take(
        '$lead\\b(?:parso|parson|parsoon|day\\s+after\\s+tomorrow)\\b$tail',
      ) !=
      null) {
    start = day0.add(const Duration(days: 2));
  } else if (take('$lead\\b(?:kal|tomorrow|tmrw|tmr)\\b$tail') != null) {
    start = day0.add(const Duration(days: 1));
  } else if (take(
        '$lead\\b(?:next|agle|agla)\\s+(?:week|hafte|hafta)\\b$tail',
      ) !=
      null) {
    start = _next(day0, DateTime.monday);
  } else if (take(
        '$lead\\b(?:this|is|next|agle|agla|coming)?\\s*weekend\\b$tail',
      ) !=
      null) {
    start = _next(day0, DateTime.saturday, allowToday: true);
    weekendDays = 2;
  }

  if (start == null) {
    final weekday = take('$lead\\b(?:this|next|is|agle|coming\\s+)?\\s*'
        '(${_weekdays.keys.join('|')})\\b$tail');
    if (weekday != null) {
      start = _next(day0, _weekdays[weekday.group(1)!.toLowerCase()]!);
    }
  }

  if (start == null) {
    const months = r'(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|'
        r'june?|july?|aug(?:ust)?|sep(?:t(?:ember)?)?|oct(?:ober)?|'
        r'nov(?:ember)?|dec(?:ember)?)';
    final dayMonth = take(
      '$lead\\b(\\d{1,2})(?:st|nd|rd|th)?\\s*(?:of\\s+)?$months\\b'
      '(?:,?\\s+(\\d{4}))?$tail',
    );
    final monthDay = dayMonth == null
        ? take(
            '$lead\\b$months\\s+(\\d{1,2})(?:st|nd|rd|th)?\\b'
            '(?:,?\\s+(\\d{4}))?$tail',
          )
        : null;
    if (dayMonth != null) {
      start = _date(
        day0,
        int.parse(dayMonth.group(1)!),
        _month(dayMonth.group(2)!),
        dayMonth.group(3),
      );
    } else if (monthDay != null) {
      start = _date(
        day0,
        int.parse(monthDay.group(2)!),
        _month(monthDay.group(1)!),
        monthDay.group(3),
      );
    } else {
      final numeric = take(
        '$lead\\b(\\d{1,2})[/.-](\\d{1,2})(?:[/.-](\\d{2,4}))?\\b'
        // "3-4 din" is a number of days, "8.5k" is money.
        '(?!\\s*(?:din|days?|log|people|raat|nights?|k|hazaar|hazar|lakhs?|'
        'lacs?)\\b)$tail',
        // Day first, as India writes it.
        accept: (m) {
          final d = int.parse(m.group(1)!);
          final mo = int.parse(m.group(2)!);
          return d >= 1 && d <= 31 && mo >= 1 && mo <= 12;
        },
      );
      if (numeric != null) {
        start = _date(
          day0,
          int.parse(numeric.group(1)!),
          int.parse(numeric.group(2)!),
          numeric.group(3),
        );
      }
    }
  }
  // A month on its own ("in December") gives no date; it just isn't the
  // place.
  take(
    r'\b(?:in\s+)?(?:january|february|march|april|june|july|august|'
    r'september|october|november|december)\b',
  );

  // ₹ budget: needs "budget", ₹/Rs, or k/hazaar/lakh, so "3 din" and
  // "4 log" aren't read as money.
  int? perPerson;
  int? total;
  final money = take(
    r'(\bbudget\s*(?:of|hai|ka|is|around|about|:|-)?\s*(?:₹|rs\.?|inr)?\s*|'
    r'₹\s*|\brs\.?\s*|\binr\s*)?'
    r'(\d{1,3}(?:,\d{2,3})+|\d+(?:\.\d+)?)\s*'
    r'(k|hazaar|hazar|thousand|lakhs?|lacs?)?\b\s*(?:rs\.?|rupees?|/-)?\s*'
    r'(per\s*head|per\s*person|per\s*pax|per\s*bande|a\s*head|each|pp|'
    r'har\s*ek\s*ka|ek\s*ka|prati\s*vyakti|total|in\s*total|overall|'
    r'sab\s*ka|milake|all\s*together)?\b',
    accept: (m) {
      if (m.group(1) == null && m.group(3) == null) return false;
      return _rupees(m.group(2)!, m.group(3)) >= 500;
    },
  );
  if (money != null) {
    final amount = _rupees(money.group(2)!, money.group(3));
    final how = (money.group(4) ?? '').toLowerCase().replaceAll(' ', '');
    const together = {
      'total',
      'intotal',
      'overall',
      'sabka',
      'milake',
      'alltogether',
    };
    if (how.isNotEmpty && !together.contains(how)) {
      perPerson = amount;
    } else {
      total = amount;
    }
  }

  // Days and nights.
  final number = '(\\d+|${_numberWords.keys.join('|')})';
  int? days;
  final compact = take(r'\b(\d+)\s*d\s*/?\s*(\d+)\s*n\b');
  if (compact != null) days = int.parse(compact.group(1)!);
  final dayMatch = days == null
      ? take('\\b$number\\s*-?\\s*(?:din|dino|dinon|dinn|days?)\\b'
          '(?:\\s+(?:ka|ki|ke\\s+liye|ke|for)\\b)?')
      : null;
  if (dayMatch != null) days = _count(dayMatch.group(1)!);
  final nightMatch = take(
    '\\b$number\\s*-?\\s*(?:raat|raatein|raaton|nights?)\\b',
  );
  if (days == null && nightMatch != null) {
    days = _count(nightMatch.group(1)!) + 1;
  }
  if (days == null &&
      take(r'\b(?:ek|one|a|1)\s+(?:hafta|hafte|week)\b') != null) {
    days = 7;
  }
  days ??= weekendDays;

  // People and who's going.
  int? travellers;
  TripCompanion? companion;
  final people = take(
    '\\b(?:hum|we\\s+are|we\\s+r)?\\s*$number\\s*'
    '(log|logon|logo|people|persons?|pax|members|adults|jane|bande|'
    'friends|dost|dosto|doston|guys|girls|ladke|ladkiyan)\\b',
  );
  if (people != null) {
    travellers = _count(people.group(1)!);
    final who = people.group(2)!.toLowerCase();
    if (const {
      'friends',
      'dost',
      'dosto',
      'doston',
      'guys',
      'girls',
      'ladke',
      'ladkiyan',
      'bande',
    }.contains(who)) {
      companion = TripCompanion.friends;
    }
  }
  if (travellers == null) {
    final hum = take('\\b(?:hum|we\\s+are)\\s+$number\\b');
    if (hum != null) travellers = _count(hum.group(1)!);
  }
  if (take(r'\b(?:solo|akela|akele|akeli|alone|by\s+myself|sirf\s+main)\b') !=
      null) {
    companion = TripCompanion.solo;
    travellers ??= 1;
  } else if (take(
        r'\b(?:family|parents|mummy|papa|mom|dad|maa|kids|bachche|bachon|'
        r'bacchon|gharwale|ghar\s+wale)\b(?:\s+(?:ke\s+saath|ke\s+sath|with)\b)?',
      ) !=
      null) {
    companion = TripCompanion.family;
  } else if (take(
        r'\b(?:couple|hum\s+dono|wife|husband|biwi|pati|gf|girlfriend|'
        r'bf|boyfriend|partner|honeymoon)\b'
        r'(?:\s+(?:ke\s+saath|ke\s+sath|with)\b)?',
      ) !=
      null) {
    companion = TripCompanion.couple;
    travellers ??= 2;
  } else if (take(
        r'\b(?:friends|dosto|doston|dost|yaar|gang)\b'
        r'(?:\s+(?:ke\s+saath|ke\s+sath|with)\b)?',
      ) !=
      null) {
    companion = TripCompanion.friends;
  }
  if (companion == null && travellers != null) {
    if (travellers == 1) companion = TripCompanion.solo;
    if (travellers >= 3) companion = TripCompanion.friends;
  }

  // Food. Non-veg first so "non veg" isn't read as veg.
  FoodPreference? food;
  if (take(r'\bnon[\s-]?veg(?:etarian)?\b') != null) {
    food = FoodPreference.nonVeg;
  } else if (take(r'\bjain\b(?:\s+food\b|\s+khana\b)?') != null) {
    food = FoodPreference.jain;
  } else if (take(
        r'\b(?:pure\s+|only\s+|sirf\s+)?(?:veg|vegetarian|shakahari)\b'
        r'(?:\s+(?:only|food|khana)\b)?',
      ) !=
      null) {
    food = FoodPreference.veg;
  }

  // Starting point: "from Delhi", "Delhi se".
  String? from;
  final fromEn = take(
    r'\bfrom\s+([a-z][a-z .]*?)(?=\s+(?:to|tak)\b|\s*,|$)',
    accept: (m) => _clean(m.group(1)!).isNotEmpty,
  );
  if (fromEn != null) from = _clean(fromEn.group(1)!);
  if (from == null) {
    final fromHi = take(
      r'([a-z][a-z .]*?)\s+se\b',
      accept: (m) => _clean(m.group(1)!).isNotEmpty,
    );
    if (fromHi != null) from = _clean(fromHi.group(1)!);
  }

  // What's left is the place. "Delhi to Manali" names both.
  final piece = rest
      .split(RegExp(r'[,;|\n]+'))
      .firstWhere((p) => _clean(p).isNotEmpty, orElse: () => '');
  var destination = _clean(piece);
  final to = RegExp(
    r'^(.*\S)\s+to\s+(\S.*)$',
    caseSensitive: false,
  ).firstMatch(piece.trim());
  if (to != null && _clean(to.group(2)!).isNotEmpty) {
    final left = _clean(to.group(1)!);
    if (left.isNotEmpty) from ??= left;
    destination = _clean(to.group(2)!);
  }
  if (from != null && from.toLowerCase() == destination.toLowerCase()) {
    from = null;
  }

  if (days != null && days < 1) days = 1;
  if (days != null && days > maxTripDays) days = maxTripDays;
  if (travellers != null && (travellers < 1 || travellers > 60)) {
    travellers = null;
  }

  return TripRequest(
    destination: destination,
    days: days,
    startDate: start,
    travellers: travellers,
    budgetPerPersonInr: perPerson,
    budgetTotalInr: total,
    food: food,
    from: from == null || from.isEmpty ? null : from,
    companion: companion,
  );
}

/// [input] with what its destination text says filled in. A city picked
/// from the list is left as it is.
PlannerInput applyTripRequest(PlannerInput input, {DateTime? today}) {
  if (input.cityId != null || input.destinationCoordinates != null) {
    return input;
  }
  final r = parseTripRequest(input.destination, today: today ?? DateTime.now());
  if (!r.foundDetails || r.destination.isEmpty) return input;
  final days = r.days ?? input.daysCount;
  final perPerson = r.perPersonInr;
  return input.copyWith(
    destination: r.destination,
    daysCount: days,
    startDate: r.startDate,
    travelingFrom: r.from,
    companion: r.companion,
    travellers: r.travellers,
    budgetPerPersonInr: perPerson,
    budget: perPerson == null ? null : budgetTierFor(perPerson, days),
    food: r.food,
  );
}

/// A rough comfort level for a ₹ budget per person for the whole trip,
/// travel included. Approximate: it only steers the kind of stays and food
/// suggested.
TripBudget budgetTierFor(int perPersonInr, int days) {
  final perDay = perPersonInr / (days < 1 ? 1 : days);
  if (perDay < 3000) return TripBudget.budget;
  if (perDay > 8000) return TripBudget.luxury;
  return TripBudget.moderate;
}

/// ₹ with Indian digit grouping: ₹8,000, ₹1,20,000.
String formatInr(int rupees) {
  final digits = rupees.abs().toString();
  if (digits.length <= 3) return '₹$digits';
  final last3 = digits.substring(digits.length - 3);
  var head = digits.substring(0, digits.length - 3);
  final groups = <String>[];
  while (head.length > 2) {
    groups.insert(0, head.substring(head.length - 2));
    head = head.substring(0, head.length - 2);
  }
  if (head.isNotEmpty) groups.insert(0, head);
  return '₹${groups.join(',')},$last3';
}

/// "Fri 11 Dec".
String shortDate(DateTime d) =>
    '${_dayNames[d.weekday - 1]} ${d.day} ${_monthNames[d.month - 1]}';

const _dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _monthNames = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

const _numberWords = {
  'ek': 1,
  'one': 1,
  'do': 2,
  'two': 2,
  'teen': 3,
  'three': 3,
  'chaar': 4,
  'char': 4,
  'four': 4,
  'paanch': 5,
  'panch': 5,
  'five': 5,
  'chhe': 6,
  'chhah': 6,
  'six': 6,
  'saat': 7,
  'seven': 7,
  'aath': 8,
  'eight': 8,
  'nau': 9,
  'nine': 9,
  'das': 10,
  'ten': 10,
};

const _weekdays = {
  'monday': DateTime.monday,
  'somvar': DateTime.monday,
  'tuesday': DateTime.tuesday,
  'mangalvar': DateTime.tuesday,
  'wednesday': DateTime.wednesday,
  'budhvar': DateTime.wednesday,
  'thursday': DateTime.thursday,
  'guruvar': DateTime.thursday,
  'friday': DateTime.friday,
  'shukravar': DateTime.friday,
  'saturday': DateTime.saturday,
  'shanivar': DateTime.saturday,
  'sunday': DateTime.sunday,
  'ravivar': DateTime.sunday,
  'itvaar': DateTime.sunday,
  'itwar': DateTime.sunday,
};

/// Words that say how, not where: taken out of the place.
const _fillers = {
  'trip', 'plan', 'planning', 'tour', 'travel', 'travelling', 'traveling',
  'vacation', 'holiday', 'holidays', 'visit', 'visiting', 'ghoomna',
  'ghumna', 'ghoomne', 'ghumne', 'ghoomenge', 'jaana', 'jana', 'jaane',
  'jane', 'jaa', 'ja', 'jayenge', 'jaenge', 'rahe', 'raha', 'rahi', 'hain',
  'hai', 'hu', 'hoon', 'chalna', 'chalo', 'chalte', 'chahiye', 'banao',
  'bana', 'karo', 'kar', 'do', 'de', 'dena', 'please', 'pls', 'plz',
  'mujhe', 'mujhko', 'humein', 'hume', 'hamein', 'hum', 'ko', 'ka', 'ki',
  'ke', 'liye', 'for', 'a', 'an', 'the', 'in', 'me', 'mein', 'main', 'to',
  'tak', 'with', 'saath', 'sath', 'only', 'sirf', 'around', 'about',
  'approx', 'lagbhag', 'near', 'wala', 'wali', 'budget', 'per', 'head',
  'total', 'i', 'we', 'want', 'wanna', 'go', 'going', 'lets', "let's",
  'need', 'make', 'my', 'our', 'ek', 'koi', 'accha', 'achha', 'badhiya',
  'and', 'aur', 'or', 'from', 'se', 'starting', 'onwards', 'next', 'this',
  'winter', 'winters', 'summer', 'summers', 'monsoon', 'sardi', 'sardiyon',
  'garmi', 'garmiyon', 'chhutti', 'chhuttiyon', 'days', 'day',
};

/// [raw] without filler words, numbers and stray punctuation, in Title
/// Case when it was typed all lower case.
String _clean(String raw) {
  final words = raw
      .replaceAll(RegExp(r'[^\p{L}\p{M}\s&().\x27-]', unicode: true), ' ')
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  // Fillers go only from the ends ("trip to Rann of Kutch" keeps "of";
  // "Kalpa and Chitkul" keeps "and").
  bool filler(String w) =>
      _fillers.contains(w.toLowerCase().replaceAll(RegExp(r'[.()]'), ''));
  while (words.isNotEmpty && filler(words.first)) {
    words.removeAt(0);
  }
  while (words.isNotEmpty && filler(words.last)) {
    words.removeLast();
  }
  // Hinglish glue in the middle ("Kasol ka trip") goes too, except the
  // joiners place names use.
  const keep = {'and', 'of', 'the', '&'};
  final kept = [
    for (final w in words)
      if (!filler(w) || keep.contains(w.toLowerCase())) w,
  ];
  final text = kept.join(' ').replaceAll(RegExp(r'^[\s.\-]+|[\s.\-]+$'), '');
  if (text != text.toLowerCase()) return text;
  return text
      .split(' ')
      .map(
        (w) => w.isEmpty || keep.contains(w)
            ? w
            : '${w[0].toUpperCase()}${w.substring(1)}',
      )
      .join(' ');
}

int _count(String word) =>
    int.tryParse(word) ?? _numberWords[word.toLowerCase()] ?? 0;

int _rupees(String number, String? unit) {
  final value = double.tryParse(number.replaceAll(',', '')) ?? 0;
  final u = (unit ?? '').toLowerCase();
  final times = u == 'k' || u.startsWith('haz') || u == 'thousand'
      ? 1000
      : u.startsWith('lakh') || u.startsWith('lac')
      ? 100000
      : 1;
  return (value * times).round();
}

/// The next [weekday] after [day] (a week on when it's today, unless
/// [allowToday]).
DateTime _next(DateTime day, int weekday, {bool allowToday = false}) {
  var ahead = (weekday - day.weekday) % 7;
  if (ahead == 0 && !allowToday) ahead = 7;
  return day.add(Duration(days: ahead));
}

int _month(String name) {
  const starts = [
    'jan',
    'feb',
    'mar',
    'apr',
    'may',
    'jun',
    'jul',
    'aug',
    'sep',
    'oct',
    'nov',
    'dec',
  ];
  return starts.indexOf(name.toLowerCase().substring(0, 3)) + 1;
}

/// A date the traveller named. Without a year it's the next time that date
/// comes round.
DateTime? _date(DateTime today, int day, int month, String? year) {
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  var y = year == null ? today.year : int.parse(year);
  if (y < 100) y += 2000;
  var date = DateTime(y, month, day);
  if (date.month != month) return null; // 31 Feb.
  if (year == null && date.isBefore(today)) date = DateTime(y + 1, month, day);
  return date;
}
