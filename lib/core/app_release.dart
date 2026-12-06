import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'i18n.dart';

/// v0.58 This app's version, sent with every request (X-App-Version) so the
/// server knows which phones run what (Saola: Afya ya mfumo) and can stop an
/// app that is too old to be safe. Keep it the same as `version:` in pubspec.yaml.
const appVersion = '0.59.0';

/// Set when the server says this version must update (426, or `me.app.required`).
final appUpdate = ValueNotifier<Map<String, dynamic>?>(null);

/// Over every screen: when an update is required, only "Sasisha Afya Njia".
class UpdateGate extends StatelessWidget {
  const UpdateGate({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Map<String, dynamic>?>(
        valueListenable: appUpdate,
        builder: (context, u, _) => u == null || u['required'] != true ? child : _UpdateScreen(url: u['url'] as String?),
      );
}

class _UpdateScreen extends StatelessWidget {
  const _UpdateScreen({this.url});

  final String? url;

  @override
  Widget build(BuildContext context) => Material(
        color: const Color(0xFFF2F6F4),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Container(
                width: 72,
                height: 72,
                alignment: Alignment.center,
                margin: const EdgeInsets.only(bottom: 20),
                decoration: BoxDecoration(color: const Color(0xFF0E3B31), borderRadius: BorderRadius.circular(22)),
                child: const Icon(Icons.system_update_rounded, color: Color(0xFF3DDC97), size: 36),
              ),
              Text(tr('Sasisha Afya Njia'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Color(0xFF14211D))),
              const SizedBox(height: 10),
              Text(
                tr('Toleo hili ni la zamani. Sasisha programu ili kuendelea kuuza na kuona hisa. Mauzo yaliyokaa kwenye simu hayapotei.'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFF5B6F69), height: 1.4),
              ),
              const SizedBox(height: 8),
              Text(tr('Toleo lako: :v', {'v': appVersion}), textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFF5B6F69), fontSize: 12)),
              const SizedBox(height: 24),
              if (url != null && url!.isNotEmpty)
                FilledButton.icon(
                  onPressed: () => launchUrl(Uri.parse(url!), mode: LaunchMode.externalApplication),
                  icon: const Icon(Icons.download_rounded),
                  label: Text(tr('Sasisha sasa')),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), shape: const StadiumBorder()),
                )
              else
                Text(tr('Wasiliana na Saola upate toleo jipya.'), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700)),
            ]),
          ),
        ),
      );
}
