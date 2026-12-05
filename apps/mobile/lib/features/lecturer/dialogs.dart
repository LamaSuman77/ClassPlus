import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';

void showError(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

void showInfo(BuildContext context, String message) => showError(context, message);

/// Single text field dialog (create / rename). Returns the trimmed text or null.
Future<String?> showTextInputDialog(
  BuildContext context, {
  required String title,
  required String label,
  String? hint,
  String initial = '',
  String confirmLabel = 'Save',
  int maxLength = 150,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _TextInputDialog(
      title: title,
      label: label,
      hint: hint,
      initial: initial,
      confirmLabel: confirmLabel,
      maxLength: maxLength,
    ),
  );
}

/// Owns its TextEditingController so it is disposed only when the dialog has fully left the
/// screen. Disposing it when the dialog's future completes (as soon as it starts closing) crashed
/// the app: the closing animation still draws the TextField, which then used a disposed
/// controller ("A TextEditingController was used after being disposed", then
/// "'_dependents.isEmpty': is not true" when Quick Start opened the new presentation).
class _TextInputDialog extends StatefulWidget {
  const _TextInputDialog({
    required this.title,
    required this.label,
    required this.hint,
    required this.initial,
    required this.confirmLabel,
    required this.maxLength,
  });

  final String title;
  final String label;
  final String? hint;
  final String initial;
  final String confirmLabel;
  final int maxLength;

  @override
  State<_TextInputDialog> createState() => _TextInputDialogState();
}

class _TextInputDialogState extends State<_TextInputDialog> {
  late final TextEditingController _controller = TextEditingController(text: widget.initial);
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final v = _controller.text.trim();
    if (v.isEmpty) {
      setState(() => _error = '${widget.label} is required');
      return;
    }
    Navigator.of(context).pop(v);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title, style: AppText.title),
      content: TextField(
        key: const ValueKey('text-input-dialog-field'),
        controller: _controller,
        autofocus: true,
        maxLength: widget.maxLength,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _submit(),
        decoration: InputDecoration(labelText: widget.label, hintText: widget.hint, errorText: _error, counterText: ''),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const ValueKey('text-input-dialog-confirm'),
          onPressed: _submit,
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

/// Confirmation dialog; [destructive] styles the confirm button red.
Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  bool destructive = false,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title, style: AppText.title),
      content: Text(message, style: AppText.body),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
        FilledButton(
          key: const ValueKey('confirm-dialog-ok'),
          style: destructive ? FilledButton.styleFrom(backgroundColor: AppColors.danger) : null,
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return ok ?? false;
}
