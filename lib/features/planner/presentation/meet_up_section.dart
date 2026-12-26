import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_components.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../transit/data/place_lookup.dart';
import '../../transit/data/ways_there_repository.dart';
import '../domain/meet_up.dart';

/// People starting from other cities: add each one's city, and pick where to
/// meet from the places worked out for that date, or type one. The first
/// starter is the person planning.
class MeetUpSection extends ConsumerStatefulWidget {
  const MeetUpSection({
    super.key,
    required this.starters,
    required this.meetPlace,
    required this.destination,
    required this.day,
    required this.onChanged,
  });

  /// Everyone, the one planning first; just that one when nobody else
  /// joins. Empty until a starting city is given.
  final List<TripStarter> starters;
  final MeetPlace? meetPlace;
  final MeetPlace? destination;
  final DateTime? day;
  final void Function(List<TripStarter> starters, MeetPlace? meet) onChanged;

  @override
  ConsumerState<MeetUpSection> createState() => _MeetUpSectionState();
}

class _MeetUpSectionState extends ConsumerState<MeetUpSection> {
  final _city = TextEditingController();
  final _name = TextEditingController();
  final _place = TextEditingController();
  final _cityFocus = FocusNode();
  bool _adding = false;
  bool _busy = false;
  String? _problem;

  @override
  void dispose() {
    _city.dispose();
    _name.dispose();
    _place.dispose();
    _cityFocus.dispose();
    super.dispose();
  }

  Future<TownAt?> _find(String name) async {
    setState(() {
      _busy = true;
      _problem = null;
    });
    TownAt? found;
    String? problem;
    try {
      found = await ref.read(townAtProvider(name).future);
      if (found == null) {
        problem = 'Couldn\'t find "$name". Check the spelling.';
      }
    } catch (_) {
      problem = 'Couldn\'t search. Check your internet connection.';
    }
    if (!mounted) return null;
    setState(() {
      _busy = false;
      _problem = problem;
    });
    return found;
  }

  Future<void> _add() async {
    final typed = _city.text.trim();
    if (typed.isEmpty || _busy || widget.starters.isEmpty) return;
    // Else the keyboard jumps back to the field used before.
    FocusManager.instance.primaryFocus?.unfocus();
    final town = await _find(typed);
    if (town == null || !mounted) return;
    final name = _name.text.trim();
    _city.clear();
    _name.clear();
    setState(() => _adding = false);
    widget.onChanged([
      ...widget.starters,
      TripStarter(
        name: name.isEmpty ? null : name,
        city: town.name,
        latitude: town.at.latitude,
        longitude: town.at.longitude,
      ),
    ], widget.meetPlace);
  }

  Future<void> _meetAtTyped() async {
    final typed = _place.text.trim();
    if (typed.isEmpty || _busy) return;
    final town = await _find(typed);
    if (town == null || !mounted) return;
    _place.clear();
    FocusScope.of(context).unfocus();
    widget.onChanged(
      widget.starters,
      MeetPlace(
        name: town.name,
        latitude: town.at.latitude,
        longitude: town.at.longitude,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = text.bodySmall?.copyWith(color: AppTheme.inkMuted);
    final others = widget.starters.skip(1).toList();
    return Column(
      key: const ValueKey('meet-up'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < others.length; i++)
          Row(
            children: [
              const Icon(Icons.person_pin_circle_outlined, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text('${others[i].label} joins', style: text.bodyLarge),
              ),
              AppIconButton(
                icon: Icons.close_rounded,
                tooltip: 'Remove ${others[i].label}',
                onPressed: () {
                  final left = [...widget.starters]..removeAt(i + 1);
                  widget.onChanged(
                    left,
                    left.length < 2 ? null : widget.meetPlace,
                  );
                },
              ),
            ],
          ),
        if (_adding) ...[
          TextField(
            key: const ValueKey('joiner-city'),
            controller: _city,
            focusNode: _cityFocus,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: 'Their city',
              hintText: 'e.g. Mumbai',
              prefixIcon: Icon(Icons.location_city_rounded),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('joiner-name'),
            controller: _name,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _add(),
            decoration: const InputDecoration(
              labelText: 'Name (optional)',
              prefixIcon: Icon(Icons.person_outline_rounded),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              AppButton.secondary(
                key: const ValueKey('joiner-add'),
                label: _busy ? 'Looking…' : 'Add',
                onPressed: _busy ? null : _add,
              ),
              AppButton.tertiary(
                label: 'Cancel',
                onPressed: () {
                  FocusManager.instance.primaryFocus?.unfocus();
                  setState(() {
                    _adding = false;
                    _problem = null;
                  });
                },
              ),
            ],
          ),
        ] else
          AppButton.secondary(
            key: const ValueKey('add-joiner'),
            label: others.isEmpty
                ? 'Someone comes from another city'
                : 'Add another person',
            icon: Icons.person_add_alt_rounded,
            expand: true,
            onPressed: widget.starters.isEmpty
                ? () => setState(
                    () => _problem = 'First fill in the city you start from.',
                  )
                : () {
                    setState(() {
                      _adding = true;
                      _problem = null;
                    });
                    // Take the keyboard from the field above, which autofocus
                    // wouldn't.
                    _cityFocus.requestFocus();
                  },
          ),
        if (_problem case final problem?)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(problem, style: text.bodyMedium),
          ),
        if (others.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('Where to meet?', style: text.titleSmall),
          const SizedBox(height: 4),
          ..._choices(text, muted),
        ],
      ],
    );
  }

  List<Widget> _choices(TextTheme text, TextStyle? muted) {
    final to = widget.destination;
    if (to == null) {
      return [
        Text(
          'Fill in where you\'re going to see the best places to meet.',
          style: muted,
        ),
      ];
    }
    final areas = ref.watch(travelAreasProvider).value;
    final flights = ref.watch(flightNetworkProvider).value;
    if (areas == null || flights == null) return const [];
    final day = widget.day ?? DateTime.now();
    final suggested = suggestMeetPlaces(
      widget.starters,
      to,
      day,
      areas: areas,
      flights: flights,
      anyDay: widget.day == null,
    );
    final chosen = widget.meetPlace;
    bool isChosen(MeetChoice c) => chosen?.name == c.place.name;
    final own = chosen == null || suggested.any(isChosen)
        ? null
        : meetAt(
            chosen,
            widget.starters,
            to,
            day,
            areas: areas,
            flights: flights,
            anyDay: widget.day == null,
          );
    return [
      Text(
        '${widget.day == null ? 'No date yet, so for this month.' : 'For ${DateFormat('EEE d MMM').format(day)}.'} '
        'Quickest first; hours are rough.',
        style: muted,
      ),
      const SizedBox(height: 8),
      if (suggested.isEmpty && own == null)
        Text(
          'The app knows no way for everyone on this date. Try another date, '
          'or type a place.',
          style: text.bodyMedium,
        ),
      for (final c in [?own, ...suggested])
        MeetChoiceTile(
          choice: c,
          destination: to.name,
          chosen: isChosen(c),
          onTap: () =>
              widget.onChanged(widget.starters, isChosen(c) ? null : c.place),
        ),
      TextField(
        key: const ValueKey('meet-typed'),
        controller: _place,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _meetAtTyped(),
        decoration: InputDecoration(
          hintText: 'Or meet somewhere else',
          prefixIcon: const Icon(Icons.handshake_outlined),
          suffixIcon: IconButton(
            icon: const Icon(Icons.check_rounded),
            tooltip: 'Meet here',
            onPressed: _meetAtTyped,
          ),
        ),
      ),
    ];
  }
}

/// One place to meet: how each person gets there, and the way on together.
class MeetChoiceTile extends StatelessWidget {
  const MeetChoiceTile({
    super.key,
    required this.choice,
    required this.destination,
    required this.chosen,
    this.onTap,
  });

  final MeetChoice choice;
  final String destination;
  final bool chosen;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = AppColors.of(context);
    final muted = text.bodyMedium?.copyWith(color: colors.textSecondary);
    final c = choice;
    final fly = c.atDestination ? null : c.onward.flight;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: OptionCard(
        key: ValueKey('meet-${c.place.name}'),
        chosen: chosen,
        onTap: onTap,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              chosen
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_unchecked_rounded,
              size: 22,
              color: chosen
                  ? Theme.of(context).colorScheme.primary
                  : colors.textSecondary,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    c.atDestination
                        ? 'Meet there, in ${c.place.name}'
                        : 'Meet in ${c.place.name}',
                    style: text.titleMedium,
                  ),
                  const SizedBox(height: 2),
                  for (final s in c.starters)
                    Text('${s.who.label}: ${s.text}', style: muted),
                  if (!c.atDestination)
                    Text('Then together: ${c.onwardText}', style: muted),
                  if (fly != null && c.onward.flyFirst)
                    Text(fly.dayText(c.onward.day), style: muted),
                  if (!c.works)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        'Someone can\'t get there on this date.',
                        style: text.bodyMedium?.copyWith(
                          color: colors.warning,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
