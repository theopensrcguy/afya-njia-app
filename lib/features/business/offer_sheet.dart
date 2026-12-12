import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../core/brand.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/money.dart';
import '../../core/session.dart';
import 'business_screen.dart' show askPin;

/// v0.65 A shop offered to my number: what I'd take on (stock, sales, debts),
/// then yes (with my PIN) or no. Opened from the home banner in ANY of my
/// shops (owner or staff) and from Biashara yangu. Returns true when decided.
Future<bool> showOfferSheet(BuildContext context, Session session, Map<String, dynamic> o) async {
  final s = ((o['summary'] as Map?) ?? const {}).cast<String, dynamic>();
  Widget row(String a, String b, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(children: [
          Expanded(child: Text(a, style: const TextStyle(fontSize: 13.5, color: mutedText))),
          Text(b, style: TextStyle(fontSize: 13.5, fontWeight: bold ? FontWeight.w800 : FontWeight.w600)),
        ]),
      );
  final done = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (sheet) {
      var busy = false;
      String? error;
      return StatefulBuilder(builder: (sheet, set) {
        Future<void> act(bool yes) async {
          String? pin;
          if (yes) {
            pin = await askPin(sheet, title: tr('Kubali umiliki wa :shop', {'shop': o['shop']}),
                message: tr('Unakuwa mmiliki: leseni, hisa, mauzo, madeni ya wateja, wafanyakazi na malipo vinakuwa chini yako.'));
            if (pin == null) return;
          }
          set(() => (busy = true, error = null));
          try {
            yes ? await session.api.post('business/offers/${o['id']}/accept', {'pin': pin}) : await session.api.post('business/offers/${o['id']}/decline', {});
            await session.refreshMe();
            if (sheet.mounted) Navigator.of(sheet).pop(true);
          } on ApiException catch (e) {
            set(() => (busy = false, error = e.message));
          }
        }

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                Text(tr('Umekabidhiwa'), style: const TextStyle(fontSize: 12.5, color: mutedText)),
                Text('${o['shop']}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                Text([if ((o['location'] ?? '') != '') '${o['location']}', tr('kutoka kwa :from', {'from': o['from'] ?? ''}), '${o['reason_label'] ?? ''}'].join(' · '),
                    style: const TextStyle(fontSize: 13, color: mutedText)),
                const SizedBox(height: 10),
                row(tr('Thamani ya hisa (bei ya kununua)'), formatTsh(asInt(s['stock_cost'])), bold: true),
                row(tr('Mauzo, miezi 3'), formatTsh(asInt(s['sales_90']))),
                row(tr('Wateja wanadaiwa'), formatTsh(asInt(s['customers_owe']))),
                row(tr('Madeni kwa wasambazaji'), formatTsh(asInt(s['owed_to_suppliers']))),
                row(tr('Zinaisha ndani ya siku 90'), tr('bidhaa :n', {'n': asInt(s['expiring_products'])})),
                row(tr('Wafanyakazi'), '${asInt(s['staff'])}'),
                const SizedBox(height: 6),
                Text(tr('Leseni ya duka haihamishwi na Afya Njia: utaishughulikia na Baraza la Famasi. Saola watawasiliana nawe.'),
                    style: const TextStyle(fontSize: 12, color: mutedText)),
                Text(tr('Siku :n zimebaki', {'n': asInt(o['days_left'])}), style: const TextStyle(fontSize: 12, color: mutedText)),
                if (error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(error!, style: const TextStyle(color: dangerRed))),
                const SizedBox(height: 14),
                Row(children: [
                  Expanded(child: OutlinedButton(onPressed: busy ? null : () => act(false), child: Text(tr('Kataa')))),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                      onPressed: busy ? null : () => act(true),
                      child: Text(tr('Kubali umiliki')),
                    ),
                  ),
                ]),
              ]),
            ),
          ),
        );
      });
    },
  );
  return done == true;
}
