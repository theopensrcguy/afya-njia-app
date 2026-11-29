import 'package:flutter/material.dart';

import 'api_client.dart';
import 'brand.dart';
import 'dialogs.dart';
import 'i18n.dart';
import 'money.dart';
import 'offline_sales.dart';
import 'smooth.dart';

/// v0.56 One line that says what the till is doing without the network:
///   no network        "Hakuna mtandao · unauza kutoka kwenye simu"
///   sales waiting     "Mauzo 3 yanasubiri kutumwa" (tap: the list, "Tuma sasa")
///   can't sell        why (too long offline, too many, no product list yet)
/// Nothing at all when everything is normal.
class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key, required this.api, required this.userId, this.margin = const EdgeInsets.fromLTRB(16, 0, 16, 8)});

  final ApiClient api;
  final int userId;
  final EdgeInsets margin;

  static String? reasonText(String? r) => switch (r) {
        'no_catalogue' => tr('Simu hii bado haina orodha ya bidhaa. Unganisha mtandao mara moja kwanza.'),
        'too_many' => tr('Mauzo :n yanasubiri. Unganisha mtandao yatumwe kabla ya kuuza zaidi.', {'n': OfflineSales.maxQueue}),
        'too_old' => tr('Siku 3 bila mtandao: bei na hisa huenda zimebadilika. Unganisha mtandao kwanza.'),
        _ => null,
      };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([apiOnline, OfflineSales.instance]),
        builder: (context, _) {
          final o = OfflineSales.instance;
          final online = apiOnline.value;
          final waiting = o.pendingFor(userId);
          final blocked = online ? null : reasonText(o.blockedReason);
          if (online && waiting == 0) return const SizedBox.shrink();
          final (bg, fg, icon) = blocked != null
              ? (dangerSoft, dangerRed, Icons.block_rounded)
              : !online
                  ? (warnSoft, warnAmber, Icons.cloud_off_rounded)
                  : (primarySoft, primaryStrong, Icons.cloud_upload_outlined);
          final title = blocked != null
              ? tr('Huwezi kuuza bila mtandao sasa')
              : !online
                  ? tr('Hakuna mtandao · unauza kutoka kwenye simu')
                  : tr('Mauzo :n yanasubiri kutumwa', {'n': waiting});
          final sub = blocked ??
              (!online
                  ? (waiting > 0 ? tr('Mauzo :n yanasubiri. Yatatumwa yenyewe mtandao ukirudi.', {'n': waiting}) : tr('Mauzo yatatumwa yenyewe mtandao ukirudi.'))
                  : (o.sending ? tr('Yanatumwa sasa…') : tr('Gusa kuona au kutuma sasa.')));
          return Padding(
            padding: margin,
            child: Pressable(
              onTap: waiting > 0 ? () => showOfflineQueue(context, api: api, userId: userId) : null,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
                child: Row(children: [
                  o.sending
                      ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: fg))
                      : Icon(icon, color: fg, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(title, style: TextStyle(fontWeight: FontWeight.w700, color: fg, fontSize: 13.5)),
                      Text(sub, style: TextStyle(fontSize: 12, color: fg.withValues(alpha: .85))),
                    ]),
                  ),
                  if (waiting > 0) Icon(Icons.chevron_right_rounded, color: fg),
                ]),
              ),
            ),
          );
        },
      );
}

/// The sales on this phone that haven't reached the server: when, how much,
/// whose. "Tuma sasa" tries at once; a sale the server refused shows why.
Future<void> showOfflineQueue(BuildContext context, {required ApiClient api, required int userId}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    builder: (sheet) => ListenableBuilder(
      listenable: OfflineSales.instance,
      builder: (sheet, _) {
        final o = OfflineSales.instance;
        final all = o.queue.reversed.toList();
        String time(String iso) {
          final t = DateTime.tryParse(iso)?.toLocal();
          if (t == null) return '';
          String two(int n) => n.toString().padLeft(2, '0');
          return '${two(t.day)}/${two(t.month)} ${two(t.hour)}:${two(t.minute)}';
        }

        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(sheet).size.height * .8),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                child: Text(tr('Mauzo :n · :a', {'n': all.length, 'a': formatTsh(o.pendingTotal)}), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: T('Yaliyouzwa bila mtandao. Yanatumwa yenyewe; kila mmoja anatumwa akiwa ameingia kwenye simu hii.', style: const TextStyle(fontSize: 12.5, color: mutedText)),
              ),
              Flexible(
                child: ListView(shrinkWrap: true, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
                  for (final e in all)
                    ListTile(
                      dense: true,
                      title: Text('${e['ref']} · ${formatTsh((e['total'] as num).toInt())}', style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text(
                        [time('${e['sold_at']}'), if (e['user_id'] != userId) tr('inasubiri :name aingie', {'name': e['user_name']}), if (e['status'] == 'refused') '${e['error']}'].join(' · '),
                        style: TextStyle(color: e['status'] == 'refused' ? dangerRed : mutedText),
                      ),
                      trailing: e['status'] == 'refused'
                          ? IconButton(
                              tooltip: tr('Ondoa'),
                              icon: const Icon(Icons.delete_outline_rounded, color: dangerRed),
                              onPressed: () async {
                                final ok = await confirmDialog(sheet,
                                    title: tr('Ondoa :r?', {'r': e['ref']}),
                                    message: tr('Seva imekataa mauzo haya: :e. Yakiondolewa hayatahesabiwa. Mwambie mmiliki kama pesa ilipokelewa.', {'e': e['error']}),
                                    confirm: tr('Ondoa'),
                                    danger: true);
                                if (ok == true) await o.discard('${e['uuid']}');
                              },
                            )
                          : Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(color: warnSoft, borderRadius: BorderRadius.circular(99)),
                              child: T('inasubiri', style: const TextStyle(fontSize: 11.5, color: warnAmber, fontWeight: FontWeight.w700)),
                            ),
                    ),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: FilledButton.icon(
                  onPressed: o.sending || o.pendingFor(userId) == 0
                      ? null
                      : () async {
                          final n = await o.sync(api, userId);
                          if (!sheet.mounted) return;
                          ScaffoldMessenger.of(sheet).showSnackBar(SnackBar(
                              content: Text(n > 0 ? tr('Mauzo :n yametumwa.', {'n': n}) : tr('Bado hakuna mtandao. Yatatumwa yenyewe.'))));
                        },
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                  icon: o.sending
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.cloud_upload_outlined),
                  label: Text(o.sending ? tr('Yanatumwa…') : tr('Tuma sasa')),
                ),
              ),
            ]),
          ),
        );
      },
    ),
  );
}
