import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/auth_service.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _name = TextEditingController();
  bool _register = false;
  bool _busy = false;
  bool _obscure = true;
  bool _remember = true;
  String? _message;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((prefs) {
      if (mounted) {
        setState(() => _remember = prefs.getBool('remember_me') ?? true);
      }
    });
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    final auth = context.read<AuthService>();
    try {
      if (_register) {
        await auth.signUp(
          email: _email.text.trim(),
          password: _password.text,
          displayName: _name.text.trim(),
        );
        if (auth.currentUser == null && mounted) {
          setState(() => _message =
              'Аккаунт создан. Подтвердите e-mail письмом и войдите.');
        }
      } else {
        await auth.signIn(
          email: _email.text.trim(),
          password: _password.text,
        );
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool('remember_me', _remember);
      }
    } on AuthException catch (e) {
      setState(() => _message = _translateAuthError(e.message));
    } catch (e) {
      setState(() => _message = 'Ошибка: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _translateAuthError(String message) {
    if (message.contains('Invalid login credentials')) {
      return 'Неверный e-mail или пароль.';
    }
    if (message.contains('already registered')) {
      return 'Этот e-mail уже зарегистрирован. Войдите в профиль.';
    }
    if (message.contains('Password should be')) {
      return 'Пароль должен быть не короче 6 символов.';
    }
    return message;
  }

  Future<void> _resetPassword() async {
    final changed = await showDialog<bool>(
      context: context,
      builder: (_) => _ResetPasswordDialog(initialEmail: _email.text.trim()),
    );
    if (changed == true && mounted) {
      setState(() => _message =
          'Пароль изменён. Войдите с новым паролем.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Form(
                  key: _formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Icon(Icons.track_changes_rounded,
                          size: 44, color: scheme.primary),
                      const SizedBox(height: 8),
                      Text(
                        'My Track Evo',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _register
                            ? 'Создайте профиль — база создастся автоматически'
                            : 'Войдите в свой профиль с любого устройства',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 20),
                      if (_register) ...[
                        TextFormField(
                          controller: _name,
                          decoration: const InputDecoration(
                              labelText: 'Имя профиля'),
                          textInputAction: TextInputAction.next,
                        ),
                        const SizedBox(height: 12),
                      ],
                      TextFormField(
                        controller: _email,
                        decoration:
                            const InputDecoration(labelText: 'E-mail (логин)'),
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.next,
                        validator: (v) =>
                            (v == null || !v.contains('@') || !v.contains('.'))
                                ? 'Введите корректный e-mail'
                                : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _password,
                        decoration: InputDecoration(
                          labelText: 'Пароль',
                          suffixIcon: IconButton(
                            icon: Icon(_obscure
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined),
                            onPressed: () =>
                                setState(() => _obscure = !_obscure),
                          ),
                        ),
                        obscureText: _obscure,
                        onFieldSubmitted: (_) => _submit(),
                        validator: (v) => (v == null || v.length < 6)
                            ? 'Минимум 6 символов'
                            : null,
                      ),
                      if (!_register) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Checkbox(
                              value: _remember,
                              onChanged: _busy
                                  ? null
                                  : (v) => setState(
                                      () => _remember = v ?? true),
                            ),
                            const Text('Запомнить меня'),
                            const Spacer(),
                            TextButton(
                              onPressed: _busy ? null : _resetPassword,
                              child: const Text('Забыли пароль?'),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 8),
                      if (_message != null) ...[
                        Text(_message!,
                            style: TextStyle(color: scheme.error)),
                        const SizedBox(height: 12),
                      ],
                      FilledButton(
                        onPressed: _busy ? null : _submit,
                        child: _busy
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2))
                            : Text(_register ? 'Создать профиль' : 'Войти'),
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => setState(() {
                                  _register = !_register;
                                  _message = null;
                                }),
                        child: Text(_register
                            ? 'Уже есть профиль? Войти'
                            : 'Нет профиля? Создать'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Сброс пароля в два шага: письмо с кодом (шаблон Supabase «Reset password»
/// должен содержать {{ .Token }}), затем код + новый пароль.
class _ResetPasswordDialog extends StatefulWidget {
  const _ResetPasswordDialog({required this.initialEmail});

  final String initialEmail;

  @override
  State<_ResetPasswordDialog> createState() => _ResetPasswordDialogState();
}

class _ResetPasswordDialogState extends State<_ResetPasswordDialog> {
  late final TextEditingController _email =
      TextEditingController(text: widget.initialEmail);
  final _code = TextEditingController();
  final _password = TextEditingController();
  bool _codeSent = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'Ошибка: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendCode() async {
    final email = _email.text.trim();
    if (!email.contains('@') || !email.contains('.')) {
      setState(() => _error = 'Введите корректный e-mail');
      return;
    }
    final auth = context.read<AuthService>();
    await _run(() async {
      await auth.sendPasswordResetCode(email);
      if (mounted) setState(() => _codeSent = true);
    });
  }

  Future<void> _confirm() async {
    if (_code.text.trim().isEmpty) {
      setState(() => _error = 'Введите код из письма');
      return;
    }
    if (_password.text.length < 6) {
      setState(() => _error = 'Пароль должен быть не короче 6 символов');
      return;
    }
    final auth = context.read<AuthService>();
    await _run(() async {
      await auth.confirmPasswordReset(
        email: _email.text.trim(),
        code: _code.text.trim(),
        newPassword: _password.text,
      );
      if (mounted) Navigator.of(context).pop(true);
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Сброс пароля'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _email,
              enabled: !_codeSent && !_busy,
              decoration:
                  const InputDecoration(labelText: 'E-mail профиля'),
              keyboardType: TextInputType.emailAddress,
            ),
            if (_codeSent) ...[
              const SizedBox(height: 12),
              Text(
                'Код отправлен на почту. Введите его и новый пароль.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _code,
                decoration:
                    const InputDecoration(labelText: 'Код из письма'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _password,
                obscureText: true,
                decoration: const InputDecoration(
                    labelText: 'Новый пароль (минимум 6 символов)'),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!,
                  style: TextStyle(
                      color: Theme.of(context).colorScheme.error)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: _busy ? null : (_codeSent ? _confirm : _sendCode),
          child: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : Text(_codeSent ? 'Сменить пароль' : 'Отправить код'),
        ),
      ],
    );
  }
}
