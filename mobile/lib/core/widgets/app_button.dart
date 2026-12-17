import 'package:flutter/material.dart';

/// Gold main button, or an outlined secondary one. While [loading] it cannot be tapped again,
/// which also stops a form being sent twice.
class AppButton extends StatelessWidget {
  const AppButton({super.key, required this.label, required this.onPressed, this.loading = false}) : _secondary = false;

  const AppButton.secondary({super.key, required this.label, required this.onPressed, this.loading = false})
    : _secondary = true;

  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final bool _secondary;

  @override
  Widget build(BuildContext context) {
    final action = loading ? null : onPressed;
    final child = loading
        ? SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5, semanticsLabel: label))
        : Text(label);
    return _secondary ? OutlinedButton(onPressed: action, child: child) : FilledButton(onPressed: action, child: child);
  }
}
