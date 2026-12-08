import 'package:flutter/material.dart';

import 'api_client.dart';
import 'brand.dart';
import 'i18n.dart';

/// v0.59.6: asking Saola to delete my account (App Store rule 5.1.1(v), and the
/// data protection law). Saola calls to confirm, then erases within 30 days.
Future<void> askAccountDeletion(BuildContext context, ApiClient api) async {
  final reason = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const T('Futa akaunti yangu'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const T('Ombi litakwenda kwa Saola. Watakupigia kuthibitisha ni wewe, kisha ndani ya siku 30 watafunga uwezo wa kuingia na kufuta taarifa zako binafsi. Jina lako linaweza kubaki kwenye mauzo uliyofanya, kwa sababu ni rekodi ya duka.',
            style: TextStyle(fontSize: 13.5)),
        const SizedBox(height: 12),
        TextField(controller: reason, maxLength: 500, maxLines: 2, decoration: InputDecoration(labelText: tr('Sababu (si lazima)'))),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const T('Hapana')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: dangerRed),
          onPressed: () => Navigator.pop(c, true),
          child: const T('Tuma ombi'),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  try {
    final r = await api.post('me/delete-request', {'reason': reason.text.trim()}) as Map<String, dynamic>;
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${r['message']}')));
  } on ApiException catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
  }
}