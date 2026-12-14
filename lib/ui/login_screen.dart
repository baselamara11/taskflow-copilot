import 'package:flutter/material.dart';

import '../services/auth_service.dart';

/// Simple, local email check before calling the server.
String? validateEmail(String? v) {
  final value = v?.trim() ?? '';
  if (value.isEmpty) return 'יש להזין מייל';
  if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value)) return 'כתובת המייל לא תקינה';
  return null;
}

String? validatePassword(String? v) {
  if ((v ?? '').isEmpty) return 'יש להזין סיסמה';
  if (v!.length < 6) return 'לפחות 6 תווים';
  return null;
}

/// S1 — sign in, sign up, password reset and "try without an account" (FR-1, FR-25).
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.auth, required this.onTryDemo});

  /// Null when Firebase is not configured; only demo mode is available then.
  final AuthService? auth;
  final Future<void> Function() onTryDemo;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _registerMode = false;
  bool _busy = false;
  bool _hidePassword = true;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    await _guard(() => _registerMode
        ? widget.auth!.register(_email.text, _password.text)
        : widget.auth!.signIn(_email.text, _password.text));
  }

  Future<void> _resetPassword() async {
    final emailError = validateEmail(_email.text);
    if (emailError != null) {
      setState(() => _error = 'הזינו את המייל שלכם בשדה המייל, ואז לחצו שוב על "שכחתי סיסמה"');
      return;
    }
    final ok = await _guard(() => widget.auth!.sendPasswordReset(_email.text));
    if (ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('שלחנו קישור לאיפוס סיסמה אל ${_email.text.trim()}')),
      );
    }
  }

  Future<bool> _guard(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      return true;
    } on AuthFailure catch (e) {
      setState(() => _error = e.message);
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cloudReady = widget.auth != null;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    CircleAvatar(
                      radius: 34,
                      backgroundColor: theme.colorScheme.primaryContainer,
                      child: Text('TF', style: theme.textTheme.titleLarge),
                    ),
                    const SizedBox(height: 12),
                    Text('TaskFlow Co-Pilot',
                        textAlign: TextAlign.center, style: theme.textTheme.headlineSmall),
                    Text('כל המשימות שלך במקום אחד',
                        textAlign: TextAlign.center, style: theme.textTheme.bodyMedium),
                    const SizedBox(height: 28),
                    if (!cloudReady)
                      Card(
                        color: theme.colorScheme.secondaryContainer,
                        child: const Padding(
                          padding: EdgeInsets.all(12),
                          child: Text(
                            'ההתחברות לחשבון עוד לא הופעלה בגרסה הזו. אפשר להשתמש באפליקציה במצב הדגמה — הנתונים נשמרים במכשיר.',
                          ),
                        ),
                      ),
                    if (cloudReady) ...[
                      TextFormField(
                        controller: _email,
                        enabled: !_busy,
                        keyboardType: TextInputType.emailAddress,
                        textDirection: TextDirection.ltr,
                        autofillHints: const [AutofillHints.email],
                        decoration: const InputDecoration(labelText: 'מייל'),
                        validator: validateEmail,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _password,
                        enabled: !_busy,
                        obscureText: _hidePassword,
                        textDirection: TextDirection.ltr,
                        decoration: InputDecoration(
                          labelText: 'סיסמה',
                          suffixIcon: IconButton(
                            tooltip: _hidePassword ? 'הצגת סיסמה' : 'הסתרת סיסמה',
                            icon: Icon(_hidePassword ? Icons.visibility : Icons.visibility_off),
                            onPressed: () => setState(() => _hidePassword = !_hidePassword),
                          ),
                        ),
                        validator: validatePassword,
                        onFieldSubmitted: (_) => _submit(),
                      ),
                      if (!_registerMode)
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TextButton(
                            onPressed: _busy ? null : _resetPassword,
                            child: const Text('שכחתי סיסמה'),
                          ),
                        ),
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
                        ),
                      const SizedBox(height: 8),
                      FilledButton(
                        key: const Key('submitAuth'),
                        onPressed: _busy ? null : _submit,
                        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                        child: _busy
                            ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2))
                            : Text(_registerMode ? 'הרשמה' : 'התחברות'),
                      ),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => setState(() {
                                  _registerMode = !_registerMode;
                                  _error = null;
                                }),
                        child: Text(_registerMode ? 'כבר יש לך חשבון? התחברות' : 'אין לך חשבון? הרשמה'),
                      ),
                      const Divider(height: 32),
                    ],
                    const SizedBox(height: 8),
                    OutlinedButton(
                      key: const Key('tryDemo'),
                      onPressed: _busy ? null : widget.onTryDemo,
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                      child: const Text('נסו בלי חשבון (מצב הדגמה)'),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'האפליקציה קוראת בלבד מהמקורות שתחברו, ולא מגישה או שולחת דבר בשמכם.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall,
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
