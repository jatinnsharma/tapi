import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_components.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../../core/theme/scenery.dart';
import '../application/emergency_service.dart';
import '../domain/emergency_contact.dart';
import '../domain/emergency_helplines.dart';
import 'sos_button.dart';
import '../../../core/ui/confirm_destructive.dart';

/// `/safety`: the SOS button, the user's emergency contacts and India's
/// helplines.
class SafetyScreen extends ConsumerWidget {
  const SafetyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final contactsAsync = ref.watch(emergencyContactsProvider);
    final contacts = contactsAsync.value ?? const <EmergencyContact>[];

    return Scaffold(
      appBar: AppBar(title: const Text('Safety & SOS')),
      body: ListView(
        padding: AppSpacing.page,
        children: [
          SoftCard(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
            child: Column(
              children: [
                const Center(child: SosHoldButton()),
                const SizedBox(height: 16),
                Text(
                  contacts.isEmpty
                      ? 'Hold SOS to send your location. Add a contact below '
                            'so it goes straight to them.'
                      : 'Hold SOS to text your location to '
                            '${contacts.length == 1 ? contacts.single.name : '${contacts.length} contacts'}.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          SectionHeader(
            title: 'Emergency contacts',
            subtitle: 'The people SOS writes to',
            actionLabel: contacts.length < maxEmergencyContacts ? 'Add' : null,
            onAction: contacts.length < maxEmergencyContacts
                ? () => _editContact(context, ref)
                : null,
          ),
          if (contactsAsync.isLoading && contactsAsync.value == null)
            const LinearProgressIndicator()
          else if (contacts.isEmpty)
            EmptyStateCard(
              icon: Icons.contact_phone_outlined,
              feature: FeatureTint.safety,
              title: 'No contacts yet',
              message:
                  'Add up to $maxEmergencyContacts people. They are kept on '
                  'this phone only.',
              actionLabel: 'Add contact',
              onAction: () => _editContact(context, ref),
            )
          else
            AppListGroup(
              children: [
                for (var i = 0; i < contacts.length; i++)
                  AppListTile(
                    leading: AppAvatar(initial: contacts[i].name, size: 44),
                    title: contacts[i].name,
                    subtitle: [
                      contacts[i].phone,
                      if (contacts[i].relationship.isNotEmpty)
                        contacts[i].relationship,
                    ].join(' · '),
                    onTap: () => _editContact(
                      context,
                      ref,
                      contact: contacts[i],
                      index: i,
                    ),
                    trailing: AppIconButton(
                      icon: Icons.delete_outline,
                      tooltip: 'Remove ${contacts[i].name}',
                      onPressed: () {
                        final removed = contacts[i];
                        final notifier = ref.read(
                          emergencyContactsProvider.notifier,
                        );
                        notifier.remove(i);
                        showUndoSnackBar(
                          context,
                          message: '${removed.name} removed',
                          onUndo: () => notifier.restore(i, removed),
                        );
                      },
                    ),
                  ),
              ],
            ),
          const SizedBox(height: 24),
          const SectionHeader(
            title: 'Helplines in India',
            subtitle: 'Tap a number to call it',
          ),
          AppListGroup(
            children: [
              for (final helpline in indiaHelplines)
                AppListTile(
                  leading: FeatureIcon(
                    icon: _helplineIcons[helpline.number] ?? Icons.call_rounded,
                    feature: FeatureTint.safety,
                    size: 44,
                  ),
                  title: helpline.name,
                  subtitle: helpline.description,
                  subtitleLines: 3,
                  trailing: FilledButton.tonalIcon(
                    onPressed: () => launchUrl(dialUri(helpline.number)),
                    icon: const Icon(Icons.call, size: 18),
                    label: Text(helpline.number),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _editContact(
    BuildContext context,
    WidgetRef ref, {
    EmergencyContact? contact,
    int? index,
  }) async {
    final saved = await showDialog<EmergencyContact>(
      context: context,
      builder: (_) => _ContactDialog(initial: contact),
    );
    if (saved == null) return;
    await ref
        .read(emergencyContactsProvider.notifier)
        .save(saved, index: index);
  }
}

const _helplineIcons = {
  '112': Icons.sos_rounded,
  '100': Icons.local_police_outlined,
  '108': Icons.medical_services_outlined,
  '101': Icons.local_fire_department_outlined,
  '1091': Icons.woman_rounded,
  '181': Icons.support_agent_rounded,
  '1098': Icons.child_care_rounded,
  '1363': Icons.tour_outlined,
  '1078': Icons.flood_outlined,
};

class _ContactDialog extends StatefulWidget {
  const _ContactDialog({this.initial});

  final EmergencyContact? initial;

  @override
  State<_ContactDialog> createState() => _ContactDialogState();
}

class _ContactDialogState extends State<_ContactDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.initial?.name);
  late final _phone = TextEditingController(text: widget.initial?.phone);
  late final _relationship = TextEditingController(
    text: widget.initial?.relationship,
  );

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _relationship.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.of(context).pop(
      EmergencyContact(
        name: _name.text.trim(),
        phone: normalizePhone(_phone.text)!,
        relationship: _relationship.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.initial == null ? 'Add contact' : 'Edit contact'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Name'),
              validator: (v) =>
                  (v ?? '').trim().isEmpty ? 'Enter a name' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Phone',
                hintText: '+91 98765 43210',
              ),
              validator: (v) => normalizePhone(v ?? '') == null
                  ? 'Enter a phone number'
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _relationship,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Relationship (optional)',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Save')),
      ],
    );
  }
}
