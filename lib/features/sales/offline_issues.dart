import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../core/brand.dart';
import '../../core/dialogs.dart';
import '../../core/i18n.dart';
import '../../core/smooth.dart';

/// v0.56 For the owner: sales made with no network that didn't add up when
/// they arrived. The sales are already counted; each item says what to check:
///   stock      sold more than the system had: count it, or record the delivery that was forgotten
///   price      sold at the price the phone knew
///   discount   more than the seller may give
/// GET offline-issues, POST offline-issues/{id}/resolve.
class OfflineIssuesCard extends StatefulWidget {
  const OfflineIssuesCard({super.key, required this.api, required this.refreshTick});

  final ApiClient api;
  final int refreshTick;

  @override
  State<OfflineIssuesCard> createState() => _OfflineIssuesCardState();
}

class _OfflineIssuesCardState extends State<OfflineIssuesCard> {
  int _open = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(OfflineIssuesCard old) {
    super.didUpdateWidget(old);
    if (old.refreshTick != widget.refreshTick) _load();
  }

  Future<void> _load() async {
    try {
      final r = (await widget.api.get('offline-issues') as Map).cast<String, dynamic>();
      if (mounted) setState(() => _open = (r['open'] as num?)?.toInt() ?? 0);
    } on ApiException {
      // an older server, or no network: nothing to show
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_open == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Pressable(
        onTap: () async {
          await Navigator.of(context).push(MaterialPageRoute(builder: (_) => OfflineIssuesScreen(api: widget.api)));
          _load();
        },
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: dangerSoft, borderRadius: BorderRadius.circular(18)),
          child: Row(children: [
            const Icon(Icons.cloud_sync_outlined, color: dangerRed),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr('Mauzo ya bila mtandao: mambo :n ya kuangalia', {'n': _open}), style: const TextStyle(fontWeight: FontWeight.w800, color: dangerRed)),
                T('Mauzo yamehesabiwa. Angalia hisa au bei iliyotofautiana.', style: const TextStyle(fontSize: 12.5, color: dangerRed)),
              ]),
            ),
            const Icon(Icons.chevron_right_rounded, color: dangerRed),
          ]),
        ),
      ),
    );
  }
}

class OfflineIssuesScreen extends StatefulWidget {
  const OfflineIssuesScreen({super.key, required this.api});

  final ApiClient api;

  @override
  State<OfflineIssuesScreen> createState() => _OfflineIssuesScreenState();
}

class _OfflineIssuesScreenState extends State<OfflineIssuesScreen> {
  List<Map<String, dynamic>>? _items;
  bool _all = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = (await widget.api.get('offline-issues', query: {if (_all) 'status': 'all'}) as Map).cast<String, dynamic>();
      if (mounted) {
        setState(() {
          _items = ((r['items'] as List?) ?? const []).cast<Map<String, dynamic>>();
          _error = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _resolve(Map<String, dynamic> i) async {
    final note = await askText(context,
        title: tr('Umeshughulikia?'),
        message: tr('Andika ulichofanya (si lazima), mfano "nimehesabu hisa" au "mzigo wa jana uliingizwa".'),
        label: tr('Maelezo'),
        confirm: tr('Nimeshughulikia'));
    if (note == null || !mounted) return;
    try {
      await widget.api.post('offline-issues/${i['id']}/resolve', {if (note.trim().isNotEmpty) 'note': note.trim()});
      tick();
      await _load();
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message), backgroundColor: dangerRed));
    }
  }

  static IconData _icon(String t) => switch (t) {
        'stock' => Icons.inventory_2_outlined,
        'price' => Icons.sell_outlined,
        _ => Icons.percent_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return Scaffold(
      appBar: AppBar(
        title: const T('Mauzo ya bila mtandao'),
        actions: [
          TextButton(
            onPressed: () {
              setState(() => _all = !_all);
              _load();
            },
            child: T(_all ? 'Yaliyobaki tu' : 'Yote'),
          ),
        ],
      ),
      body: _error != null
          ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
          : items == null
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
                    T('Mauzo haya yalifanyika simu ikiwa bila mtandao. Yamehesabiwa kama yalivyouzwa; hapa ni yale yasiyolingana na mfumo.',
                        style: const TextStyle(color: mutedText, fontSize: 13)),
                    const SizedBox(height: 12),
                    if (items.isEmpty)
                      Padding(padding: const EdgeInsets.only(top: 40), child: Center(child: T('Hakuna la kuangalia.', style: const TextStyle(color: mutedText)))),
                    for (final i in items)
                      Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            Icon(_icon('${i['type']}'), size: 20, color: i['resolved'] == true ? mutedText : dangerRed),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                [
                                  if ((i['sale'] as Map?)?['receipt_number'] != null) '${(i['sale'] as Map)['receipt_number']}',
                                  if ((i['sale'] as Map?)?['offline_ref'] != null) '${(i['sale'] as Map)['offline_ref']}',
                                  if ((i['sale'] as Map?)?['seller'] != null) '${(i['sale'] as Map)['seller']}',
                                ].join(' · '),
                                style: const TextStyle(fontSize: 12, color: mutedText),
                              ),
                            ),
                          ]),
                          const SizedBox(height: 6),
                          Text('${i['message']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                          if (i['resolved'] == true)
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                [tr('Imeshughulikiwa na :name', {'name': i['resolved_by'] ?? ''}), if (i['note'] != null) '${i['note']}'].join(' · '),
                                style: const TextStyle(fontSize: 12, color: brandGreen),
                              ),
                            )
                          else
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton.icon(
                                onPressed: () => _resolve(i),
                                icon: const Icon(Icons.check_rounded, size: 18),
                                label: const T('Nimeshughulikia'),
                              ),
                            ),
                        ]),
                      ),
                  ]),
                ),
    );
  }
}
