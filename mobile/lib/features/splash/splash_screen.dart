import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  static const duration = Duration(milliseconds: 1200);

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    // The login module will decide here between the sign-in screen and home.
    _timer = Timer(SplashScreen.duration, () => context.go('/home'));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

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
