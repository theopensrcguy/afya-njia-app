import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/api_client.dart';
import '../../core/brand.dart';
import '../../core/form_style.dart';
import '../../core/i18n.dart';

/// v0.58 The shop's licence: take a photo or choose a photo / PDF. The server
/// keeps it and reads the number into [number] (the person checks it).
/// Without a file, the number is simply typed. [token] is sent with the form.
class LicencePicker extends StatefulWidget {
  const LicencePicker({super.key, required this.api, required this.number, required this.onToken});

  final ApiClient api;
  final TextEditingController number;
  final ValueChanged<String?> onToken;

  @override
  State<LicencePicker> createState() => _LicencePickerState();
}

class _LicencePickerState extends State<LicencePicker> {
  String? _file;
  String? _status;
  Color _color = mutedText;
  List<String> _others = const [];
  String? _fromFile;
  bool _busy = false;

  Future<void> _pick(bool camera) async {
    Uint8List? bytes;
    String? name;
    try {
      if (camera) {
        final f = await ImagePicker().pickImage(source: ImageSource.camera, imageQuality: 85, maxWidth: 2200);
        if (f == null) return;
        bytes = await f.readAsBytes();
        name = f.name;
      } else {
        final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: const ['jpg', 'jpeg', 'png', 'webp', 'pdf']);
        if (f == null) return;
        bytes = await f.readAsBytes();
        name = f.name;
      }
    } catch (_) {
      return;
    }
    final data = bytes, fileName = name;
    if (!mounted) return;
    if (data.length > 8 * 1024 * 1024) {
      setState(() => (_status = tr('Faili ni kubwa mno (zaidi ya MB 8).'), _color = dangerRed));
      return;
    }
    setState(() => (_busy = true, _file = fileName, _status = tr('Inasoma leseni…'), _color = mutedText));
    try {
      final r = await widget.api.upload('licence/read', 'file', data, fileName) as Map<String, dynamic>;
      widget.onToken(r['token'] as String?);
      final number = r['number'] as String?;
      final all = ((r['candidates'] as List?) ?? const []).map((e) => '$e').toList();
      if (!mounted) return;
      setState(() {
        if (number != null) {
          final typed = widget.number.text.trim();
          if (typed.isEmpty || typed == _fromFile) {
            widget.number.text = number;
            _fromFile = number;
          }
          _status = tr('Namba imesomwa kwenye leseni: :n. Hakikisha ni sahihi.', {'n': number});
          _color = brandGreen;
          _others = all.where((c) => c != number).toList();
        } else {
          _status = tr('Leseni imeambatishwa, lakini hatukuweza kusoma namba. Iandike hapo juu.');
          _color = warnAmber;
          _others = const [];
        }
      });
    } on ApiException catch (e) {
      widget.onToken(null);
      if (mounted) setState(() => (_status = e.message, _color = dangerRed));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      formLabel(tr('Namba ya leseni ya duka (Baraza la Famasia / TMDA)')),
      TextField(controller: widget.number, decoration: formBox(tr('mfano PC/RP/0457/2025'))),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 6, children: [
        OutlinedButton.icon(
          onPressed: _busy || kIsWeb ? null : () => _pick(true),
          icon: const Icon(Icons.photo_camera_outlined, size: 18),
          label: Text(tr('Piga picha ya leseni')),
        ),
        OutlinedButton.icon(
          onPressed: _busy ? null : () => _pick(false),
          icon: const Icon(Icons.attach_file_rounded, size: 18),
          label: Text(_file == null ? tr('Picha au PDF') : _file!, overflow: TextOverflow.ellipsis),
        ),
      ]),
      if (_busy) const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator(minHeight: 3)),
      if (_status != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_status!, style: TextStyle(fontSize: 12.5, color: _color))),
      if (_others.isNotEmpty)
        Wrap(spacing: 6, children: [
          for (final c in _others)
            ActionChip(
              label: Text(c),
              onPressed: () => setState(() {
                widget.number.text = c;
                _fromFile = c;
              }),
            ),
        ]),
      Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(tr('Andika namba, au ambatisha leseni. Saola wataihakiki kabla ya kufungua duka.'), style: const TextStyle(fontSize: 11.5, color: mutedText)),
      ),
    ]);
  }
}
