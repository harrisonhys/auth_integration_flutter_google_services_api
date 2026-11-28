import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../auth/auth_controller.dart';
import '../widgets/google_button.dart';

class LoginScreen extends StatelessWidget {
  const LoginScreen({super.key, required this.auth});

  final AuthController auth;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(Icons.lock_outline,
                      size: 64, color: theme.colorScheme.primary),
                  const SizedBox(height: 16),
                  Text('Selamat datang',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineMedium),
                  const SizedBox(height: 8),
                  Text('Masuk dengan akun Google untuk melanjutkan.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium),
                  const SizedBox(height: 32),
                  if (auth.message != null) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.errorContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        auth.message!,
                        style: TextStyle(
                            color: theme.colorScheme.onErrorContainer),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (kIsWeb)
                    _WebGoogleButton(auth: auth)
                  else
                    // Dinonaktifkan saat loading untuk mencegah tap ganda.
                    FilledButton.icon(
                      onPressed: auth.busy ? null : auth.signInWithGoogle,
                      icon: auth.busy
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child:
                                  CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.account_circle),
                      label: Text(
                          auth.busy ? 'Memproses...' : 'Masuk dengan Google'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Web: tombol resmi Google (GIS). Hasil login diterima lewat stream di
/// [AuthController]. Tombol disembunyikan saat request ke backend berjalan.
class _WebGoogleButton extends StatelessWidget {
  const _WebGoogleButton({required this.auth});

  final AuthController auth;

  @override
  Widget build(BuildContext context) {
    if (auth.busy) {
      return const Center(child: CircularProgressIndicator());
    }
    return FutureBuilder<void>(
      future: auth.prepareGoogle(),
      builder: (context, snap) {
        if (snap.hasError) {
          return Text('Gagal menyiapkan Google Sign-In: ${snap.error}');
        }
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        return Center(child: buildWebGoogleButton());
      },
    );
  }
}
