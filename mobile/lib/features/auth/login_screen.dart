import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/connection.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/connection_banner.dart';
import 'auth_controller.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  var _submitted = false;
  var _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (ref.read(authProvider) case SignedOut(:final message)) _error = message;
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  static String? _checkEmail(String? value) {
    final email = value?.trim() ?? '';
    if (email.isEmpty) return 'Enter your email';
    return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email) ? null : 'Enter a valid email address';
  }

  static String? _checkPassword(String? value) {
    if (value == null || value.isEmpty) return 'Enter your password';
    return utf8.encode(value).length > 72 ? 'Password is too long' : null;
  }

  Future<void> _signIn() async {
    if (_loading) return;
    setState(() {
      _submitted = true;
      _error = null;
    });
    if (!_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() => _loading = true);
    final error = await ref.read(authProvider.notifier).login(_email.text.trim(), _password.text);
    // On success the router has already left this screen.
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: AppColors.navy,
        bottomNavigationBar: ConnectionBanner(
          status: ref.watch(connectionProvider),
          onRetry: () => ref.read(connectionProvider.notifier).check(),
        ),
        body: SafeArea(
          bottom: false,
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Image.asset('assets/images/rd_homes_logo.jpg', height: 180, semanticLabel: 'RD Homes'),
                ),
              ),
              SliverFillRemaining(
                hasScrollBody: false,
                child: Container(
                  decoration: const BoxDecoration(
                    color: AppColors.gold,
                    borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
                  ),
                  // The gold edge of the sheet.
                  padding: const EdgeInsets.only(top: 2),
                  child: Container(
                    decoration: const BoxDecoration(
                      color: AppColors.background,
                      borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
                    ),
                    padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
                    child: Form(
                      key: _form,
                      autovalidateMode: _submitted ? AutovalidateMode.onUserInteraction : AutovalidateMode.disabled,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text('Admin sign in', style: text.headlineLarge),
                          const SizedBox(height: 8),
                          Text(
                            'Manage your plots, expenses and accounts.',
                            style: text.bodyLarge?.copyWith(color: AppColors.muted),
                          ),
                          const SizedBox(height: 24),
                          AppTextField(
                            label: 'Email',
                            hint: 'Enter email',
                            controller: _email,
                            validator: _checkEmail,
                            keyboardType: TextInputType.emailAddress,
                            textInputAction: TextInputAction.next,
                            enabled: !_loading,
                            suggestions: false,
                          ),
                          const SizedBox(height: 16),
                          AppTextField(
                            label: 'Password',
                            hint: 'Enter password',
                            controller: _password,
                            validator: _checkPassword,
                            isPassword: true,
                            textInputAction: TextInputAction.done,
                            onSubmitted: (_) => _signIn(),
                            enabled: !_loading,
                          ),
                          if (_error != null) ...[
                            const SizedBox(height: 16),
                            Semantics(
                              liveRegion: true,
                              child: Row(
                                children: [
                                  const Icon(Icons.error_outline, color: AppColors.danger, size: 20),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(_error!, style: text.bodyMedium?.copyWith(color: AppColors.danger)),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 24),
                          AppButton(label: 'Sign in', onPressed: _signIn, loading: _loading),
                          const Spacer(),
                          const SizedBox(height: 24),
                          Text(
                            'Private app of RD Construction & Promoters\nSign-in needs an internet connection',
                            textAlign: TextAlign.center,
                            style: text.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
