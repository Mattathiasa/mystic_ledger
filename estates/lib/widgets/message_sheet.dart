import 'package:flutter/material.dart';

import '../domain/messages.dart';
import '../l10n/l10n.dart';
import '../services/messaging.dart';
import '../theme/estates_theme.dart';
import 'grimoire_widgets.dart';

/// Shows a ready-to-send message with SMS / WhatsApp / Copy buttons.
///
/// [compose] builds the text for a language; pass `bilingual: false` for
/// messages that are fixed (receipts already carry an Amharic line).
Future<void> showMessageSheet(
  BuildContext context, {
  required String title,
  required String phone,
  required String Function(MessageLanguage language) compose,
  bool bilingual = true,
}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Grimoire.parchment,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _MessageSheet(title: title, phone: phone, compose: compose, bilingual: bilingual),
    );

class _MessageSheet extends StatefulWidget {
  const _MessageSheet({required this.title, required this.phone, required this.compose, required this.bilingual});
  final String title;
  final String phone;
  final String Function(MessageLanguage) compose;
  final bool bilingual;

  @override
  State<_MessageSheet> createState() => _MessageSheetState();
}

class _MessageSheetState extends State<_MessageSheet> {
  MessageLanguage _lang = MessageLanguage.amharic;
  late final TextEditingController _text = TextEditingController(text: widget.compose(_lang));
  late final TextEditingController _phone = TextEditingController(text: widget.phone);

  @override
  void dispose() {
    _text.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _send(Future<bool> Function(String, String) via) async {
    final ok = await via(_phone.text, _text.text);
    if (!ok && mounted) showResult(context, 'Could not open the app — check the phone number, or copy the message.');
  }

  @override
  Widget build(BuildContext context) {
    final validPhone = normalizeEthiopianPhone(_phone.text) != null;
    return Padding(
      padding: EdgeInsets.fromLTRB(24, 20, 24, 24 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr(widget.title), style: Grimoire.display(26)),
          const SizedBox(height: 12),
          if (widget.bilingual) ...[
            SegmentedButton<MessageLanguage>(
              segments: const [
                ButtonSegment(value: MessageLanguage.amharic, label: Text('አማርኛ')),
                ButtonSegment(value: MessageLanguage.english, label: Text('English')),
              ],
              selected: {_lang},
              onSelectionChanged: (v) => setState(() {
                _lang = v.first;
                _text.text = widget.compose(_lang);
              }),
            ),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'PHONE',
              helperText: validPhone ? null : 'Add the tenant\'s number (09… or +2519…) to send directly.',
            ),
          ),
          const SizedBox(height: 10),
          TextField(controller: _text, minLines: 4, maxLines: 10, decoration: const InputDecoration(labelText: 'MESSAGE')),
          const SizedBox(height: 14),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(
              onPressed: validPhone ? () => _send(Messaging.sms) : null,
              icon: const Icon(Icons.sms_outlined, size: 18),
              label: const Text('SMS'),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: Grimoire.forest),
              onPressed: validPhone ? () => _send(Messaging.whatsApp) : null,
              icon: const Icon(Icons.chat_outlined, size: 18),
              label: const Text('WHATSAPP'),
            ),
            OutlinedButton.icon(
              onPressed: () async {
                await Messaging.copy(_text.text);
                if (context.mounted) showResult(context, 'Message copied');
              },
              icon: const Icon(Icons.copy, size: 18),
              label: const Text('COPY'),
            ),
          ]),
          const SizedBox(height: 8),
          const Text(
            'Opens your own SMS or WhatsApp with the message written. You press send.',
            style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: Grimoire.inkSoft),
          ),
        ]),
      ),
    );
  }
}
