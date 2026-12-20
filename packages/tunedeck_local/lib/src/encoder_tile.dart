/// Settings: the PC that shrinks downloads for the phone (remote_shrink.py).
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tunedeck_backend/tunedeck_backend.dart';
import 'package:tunedeck_local/src/common.dart';
import 'package:tunedeck_local/src/settings_controller.dart';

/// Address (`http://192.168.1.43:8779`) and token of the PC encoder
/// (`desktop/tunedeck_desktop/encoder.py`; the token is in
/// `~/.local/state/tunedeck/encode_token` there). With an address, the
/// shrink pass sends each file to the PC first and encodes on the phone
/// whenever the PC does not answer; empty = always on the phone.
class EncoderTile extends StatefulWidget {
  /// Creates the tile.
  const new({required this.settings, super.key});

  /// The app settings.
  final SettingsController settings;

  @override
  State<EncoderTile> createState() => _EncoderTileState();
}

class _EncoderTileState extends State<EncoderTile> {
  final _url = TextEditingController();
  final _token = TextEditingController();
  bool _showToken = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _fill();
    widget.settings.addListener(_fill);
  }

  @override
  void dispose() {
    widget.settings.removeListener(_fill);
    _url.dispose();
    _token.dispose();
    super.dispose();
  }

  /// Load the stored values, unless the user is mid-edit.
  void _fill() {
    if (_busy) return;
    final s = widget.settings.value;
    if (_url.text.isEmpty) _url.text = s.encoderUrl;
    if (_token.text.isEmpty) _token.text = s.encoderToken;
    if (mounted) setState(() {});
  }

  Future<void> _save({bool clear = false}) async {
    if (clear) {
      _url.clear();
      _token.clear();
    }
    final url = _url.text.trim();
    if (url.isNotEmpty && !url.startsWith(RegExp('https?://'))) {
      _url.text = 'http://$url';
    }
    setState(() => _busy = true);
    try {
      await widget.settings.update(
        encoderUrl: _url.text.trim(),
        encoderToken: _token.text.trim(),
      );
      if (mounted) showToast(context, 'PC encoder saved');
    } on Object catch (e, s) {
      reportBreak(e, s, where: 'settings: pc encoder');
      if (mounted) showError(context, 'PC encoder: ${errorText(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final on = widget.settings.value.encoderUrl.isNotEmpty;
    return ExpansionTile(
      key: const Key('pc-encoder'),
      // Icon-only (textgate): a computer encodes the downloads; filled in
      // the primary colour once an address is stored.
      leading: Icon(
        Icons.computer,
        color: on ? scheme.primary : scheme.outline,
        semanticLabel: on
            ? 'Shrink downloads on the PC: on'
            : 'Shrink downloads on the PC: off',
      ),
      title: Text(
        on ? widget.settings.value.encoderUrl : '',
        overflow: TextOverflow.ellipsis,
      ),
      childrenPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      children: [
        TextField(
          key: const Key('pc-encoder-url'),
          controller: _url,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            hintText: 'http://192.168.1.43:8779',
            prefixIcon: Icon(Icons.link, semanticLabel: 'PC encoder address'),
          ),
        ),
        TextField(
          key: const Key('pc-encoder-token'),
          controller: _token,
          obscureText: !_showToken,
          keyboardType: TextInputType.text,
          decoration: InputDecoration(
            prefixIcon: const Icon(
              Icons.key,
              semanticLabel: 'PC encoder token',
            ),
            suffixIcon: IconButton(
              tooltip: _showToken ? 'Hide' : 'Show',
              icon: Icon(
                _showToken ? Icons.visibility_off : Icons.visibility,
                semanticLabel: _showToken ? 'Hide token' : 'Show token',
              ),
              onPressed: () => setState(() => _showToken = !_showToken),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Wrap(
          spacing: AppSpacing.sm,
          children: [
            Tooltip(
              message: 'Save',
              child: FilledButton(
                key: const Key('pc-encoder-save'),
                onPressed: _busy ? null : () => unawaited(_save()),
                child: const Icon(Icons.check, semanticLabel: 'Save'),
              ),
            ),
            Tooltip(
              message: 'Forget',
              child: OutlinedButton(
                key: const Key('pc-encoder-clear'),
                onPressed: _busy || !on
                    ? null
                    : () => unawaited(_save(clear: true)),
                child: const Icon(
                  Icons.delete_outline,
                  semanticLabel: 'Forget the PC encoder',
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
      ],
    );
  }
}
