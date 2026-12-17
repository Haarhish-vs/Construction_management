import 'package:flutter/material.dart';

import '../errors/api_exception.dart';
import '../theme/app_colors.dart';
import 'app_button.dart';

/// Shows what went wrong. Only [ApiException] messages reach the screen; anything else gets a plain one.
class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.error, this.onRetry});

  final Object error;
  final VoidCallback? onRetry;

  static String messageFor(Object error) => error is ApiException ? error.message : 'Something went wrong.';

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.error_outline, color: AppColors.danger, size: 40),
          const SizedBox(height: 12),
          Text(messageFor(error), textAlign: TextAlign.center),
          if (onRetry != null) ...[
            const SizedBox(height: 16),
            AppButton.secondary(label: 'Try again', onPressed: onRetry),
          ],
        ],
      ),
    );
  }
}
