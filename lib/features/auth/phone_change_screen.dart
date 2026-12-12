import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/api_client.dart';
import '../../core/brand.dart';
import '../../core/format.dart';
import '../../core/i18n.dart';
import '../../core/session.dart';
import '../../core/smooth.dart';

/// v0.65 Change my number: a 10-minute code goes to the NEW number (proving the
/// phone), then my PIN (proving it's me). Every shop I'm in moves to it; the old
/// number gets an SMS. The countdown and the resend wait are the server's.
class PhoneChangeScreen extends StatefulWidget {
  const PhoneChangeScreen({super.key, required this.session});

  final Session session;

  @override
  State<PhoneChangeScreen> createState() => _PhoneChangeScreenState();
}

class _PhoneChangeScreenState extends State<PhoneChangeScreen> {
  final _phone = TextEditingController();
  final _code = TextEditingController();
  final _pin = TextEditingController();
  bool _sent = false;
  bool _busy = false;
  String? _error;
  String? _hint;
  int _left = 0;
  int _wait = 0;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    _phone.dispose();
    _code.dispose();
    _pin.dispose();
    super.dispose();
  }

  String _mmss(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

  Future<void> _send() async {
    setState(() => (_busy = true, _error = null));
    try {
      final r = (await widget.session.api.post('me/phone/start', {'phone': _phone.text.trim()}) as Map).cast<String, dynamic>();
      tick();
      _timer?.cancel();
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() {
          if (_left > 0) _left--;
          if (_wait > 0) _wait--;
        });
      });
      setState(() {
        _sent = true;
        _left = asInt(r['seconds_left']);
        _wait = asInt(r['resend_in']);
        _hint = '${r['phone_hint'] ?? ''}';
      });
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirm() async {
    setState(() => (_busy = true, _error = null));
    try {
      await widget.session.api.post('me/phone/confirm', {'code': _code.text.trim(), 'pin': _pin.text.trim()});
      await widget.session.refreshMe();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Namba imebadilishwa. Ingia kwa namba mpya kuanzia sasa.'))));
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final deco = InputDecoration(filled: true, fillColor: Colors.white, border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)));
    return Scaffold(
      backgroundColor: pageBackground,
      appBar: AppBar(backgroundColor: pageBackground, title: Text(tr('Badili namba ya simu'))),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
        Text(tr('Ukibadili, maduka yako yote yanahamia namba mpya. Namba ya zamani inapata SMS ya taarifa.'), style: const TextStyle(color: mutedText, height: 1.4)),
        const SizedBox(height: 14),
        TextField(controller: _phone, enabled: !_sent, keyboardType: TextInputType.phone, decoration: deco.copyWith(labelText: tr('Namba mpya'), hintText: '07…')),
        if (!_sent) ...[
          const SizedBox(height: 14),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: _busy ? null : _send,
            child: Text(tr('Tuma namba ya kuthibitisha')),
          ),
        ] else ...[
          const SizedBox(height: 10),
          Text(tr('Tumetuma namba ya tarakimu 6 kwa :p', {'p': _hint ?? ''}), style: const TextStyle(fontSize: 13, color: mutedText)),
          const SizedBox(height: 10),
          TextField(
            controller: _code,
            keyboardType: TextInputType.number,
            maxLength: 6,
            autofillHints: const [AutofillHints.oneTimeCode],
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            style: const TextStyle(fontSize: 22, letterSpacing: 6, fontWeight: FontWeight.w800),
            decoration: deco.copyWith(labelText: tr('Namba ya kuthibitisha'), counterText: ''),
          ),
          Row(children: [
            Expanded(
              child: Text.rich(
                _left > 0
                    ? TextSpan(children: [TextSpan(text: '${tr('Inaisha baada ya')} '), TextSpan(text: _mmss(_left), style: const TextStyle(fontWeight: FontWeight.w800))])
                    : TextSpan(text: tr('Namba imeisha muda wake'), style: const TextStyle(color: dangerRed, fontWeight: FontWeight.w700)),
                style: const TextStyle(fontSize: 13),
              ),
            ),
            TextButton(onPressed: _wait > 0 || _busy ? null : _send, child: Text(_wait > 0 ? '${tr('Tuma upya baada ya')} ${_mmss(_wait)}' : tr('Tuma namba mpya'))),
          ]),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(value: (_left / 600).clamp(0, 1), minHeight: 4, backgroundColor: const Color(0xFFEEF4F1), color: brandGreen),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _pin,
            obscureText: true,
            keyboardType: TextInputType.number,
            maxLength: 4,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: deco.copyWith(labelText: tr('PIN yako'), counterText: ''),
          ),
          const SizedBox(height: 12),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: _busy ? null : _confirm,
            child: Text(tr('Thibitisha namba mpya')),
          ),
        ],
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error!, style: const TextStyle(color: dangerRed))),
      ]),
    );
  }
}
