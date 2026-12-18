import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';

/// Shown while the stored session is read. The router leaves it when that is done.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.navy,
      body: SafeArea(
        child: Column(
          children: [
            // Takes the space that is left, so the logo shrinks on short or landscape screens.
            Expanded(
              child: Center(child: Image.asset('assets/images/rd_homes_logo.jpg', semanticLabel: 'RD Homes')),
            ),
            const SizedBox(width: 120, child: LinearProgressIndicator(minHeight: 3)),
            const SizedBox(height: 20),
            Text(
              'CONSTRUCTION MANAGEMENT',
              style: AppFonts.style(
                AppFonts.body,
                12,
                FontWeight.w500,
                AppColors.mutedOnNavy,
              ).copyWith(letterSpacing: 3),
            ),
            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }
}
