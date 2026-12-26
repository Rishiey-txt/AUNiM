import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/profile_validation.dart';
import '../../core/api.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/common.dart';
import '../onboarding/landing_page.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  bool _register = false;
  bool _busy = false;
  bool _hide = true;
  String? _error;
  bool _verifyPending = false;
  String? _notice;
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _name = TextEditingController();
  final _phone = TextEditingController();

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final body = {
        'email': _email.text.trim(),
        'password': _password.text,
        if (_register) 'display_name': _name.text.trim(),
        if (_register && _phone.text.trim().isNotEmpty)
          'phone': _phone.text.trim(),
      };
      final res = await Api.instance.post(
        _register ? '/v1/auth/register' : '/v1/auth/login',
        body,
      ) as Json;
      if (!mounted) return;
      if (res['verification_required'] == true) {
        setState(() => _verifyPending = true);
        return;
      }
      await ref.read(sessionProvider.notifier).caregiverSignedIn(res);
    } on ApiError catch (e) {
      if (mounted) {
        setState(() {
        if (e.code == 'email_unverified') {
          _verifyPending = true;
        } else {
          _error = e.code == 'validation_error' ? 'Please check the details you entered.' : e.message;
        }
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resend() async {
    setState(() { _busy = true; _error = null; _notice = null; });
    try {
      await Api.instance.post('/v1/auth/resend-verification', {'email': _email.text.trim()});
      if (mounted) setState(() => _notice = 'If this address is awaiting verification, a new link will be sent. Check your inbox and spam folder.');
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go('/role'),
        ),
        title: const Wordmark(size: 18),
        actions: [
          IconButton(
            icon: const Icon(Icons.dns_outlined),
            onPressed: () => showServerSheet(context),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: MaxWidth(
          max: 460,
          child: AppCard(
            padding: const EdgeInsets.all(24),
            child: _verifyPending ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Verify your email', style: context.text.headlineSmall),
                const SizedBox(height: 12),
                Text('Open the verification link sent to ${_email.text.trim()}, set your password, then return here to sign in.'),
                if (_notice != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_notice!)),
                if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!)),
                const SizedBox(height: 16),
                FilledButton(onPressed: _busy ? null : _resend, child: const Text('Resend link')),
                TextButton(onPressed: () => setState(() {
                  _verifyPending = false; _register = false; _error = null; _notice = null;
                }), child: const Text('Back to sign in')),
              ],
            ) : Form(
              key: _form,
              child: AutofillGroup(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _register
                          ? 'Create caregiver account'
                          : 'Caregiver sign in',
                      style: context.text.headlineSmall,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _register
                          ? 'You\'ll add the person you care for next.'
                          : 'Welcome back.',
                      style: context.text.bodyMedium?.copyWith(
                        color: context.inkSoft,
                      ),
                    ),
                    const SizedBox(height: 20),
                    if (_register) ...[
                      TextFormField(
                        controller: _name,
                        decoration: const InputDecoration(
                          labelText: 'Your name',
                          prefixIcon: Icon(Icons.person_outline),
                        ),
                        textCapitalization: TextCapitalization.words,
                        validator: (v) =>
                            (v ?? '').trim().isEmpty ? 'Enter your name' : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _phone,
                        decoration: const InputDecoration(
                          labelText: 'Phone (optional)',
                          prefixIcon: Icon(Icons.phone_outlined),
                        ),
                        keyboardType: TextInputType.phone,
                        validator: validateOptionalPhone,
                      ),
                      const SizedBox(height: 12),
                    ],
                    TextFormField(
                      controller: _email,
                      autofillHints: const [AutofillHints.email],
                      decoration: const InputDecoration(
                        labelText: 'Email',
                        prefixIcon: Icon(Icons.mail_outline),
                      ),
                      keyboardType: TextInputType.emailAddress,
                      validator: (v) => (v ?? '').contains('@')
                          ? null
                          : 'Enter a valid email',
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _password,
                      obscureText: _hide,
                      autofillHints: [
                        _register
                            ? AutofillHints.newPassword
                            : AutofillHints.password,
                      ],
                      decoration: InputDecoration(
                        labelText: 'Password',
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          icon: Icon(
                            _hide
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                          onPressed: () => setState(() => _hide = !_hide),
                        ),
                      ),
                      validator: (v) =>
                          (v ?? '').length < 8 ? 'At least 8 characters' : null,
                      onFieldSubmitted: (_) => _submit(),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _error!,
                        style: const TextStyle(
                          color: AppColors.red,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: _busy ? null : _submit,
                      child: _busy
                          ? const SizedBox.square(
                              dimension: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text(_register ? 'Create account' : 'Sign in'),
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: () => setState(() {
                        _register = !_register;
                        _error = null;
                      }),
                      child: Text(
                        _register
                            ? 'I already have an account'
                            : 'New to AUNiM? Create an account',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
