import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../config.dart';
import 'api_client.dart';
import 'models.dart';
import 'token_store.dart';

enum AuthStatus { restoring, signedOut, signedIn, restoreFailed }

class AuthController extends ChangeNotifier {
  AuthController({TokenStore? tokenStore})
      : tokens = tokenStore ?? TokenStore() {
    api = ApiClient(tokenStore: tokens);
  }

  final TokenStore tokens;
  late final ApiClient api;

  AuthStatus status = AuthStatus.restoring;
  AppUser? user;
  bool busy = false;

  /// Pesan untuk ditampilkan di UI (null bila tidak ada).
  String? message;

  Future<void>? _googleInit;
  StreamSubscription<GoogleSignInAuthenticationEvent>? _events;

  /// Inisialisasi Google Sign-In sekali. Web memakai `clientId` (tidak
  /// mendukung serverClientId); Android memakai `serverClientId`. Keduanya
  /// berisi Web Client ID yang sama dengan audience di backend.
  Future<void> prepareGoogle() => _googleInit ??= _initGoogle();

  Future<void> _initGoogle() async {
    final g = GoogleSignIn.instance;
    if (kIsWeb) {
      await g.initialize(clientId: googleWebClientId);
      // Di web login berasal dari tombol resmi Google; hasilnya lewat stream.
      _events = g.authenticationEvents.listen(
        (e) {
          if (e is GoogleSignInAuthenticationEventSignIn) {
            _loginWithIdToken(e.user.authentication.idToken);
          }
        },
        onError: (Object e) {
          debugPrint('Google web error: $e');
          if (e is GoogleSignInException &&
              e.code == GoogleSignInExceptionCode.canceled) {
            return;
          }
          message = 'Login Google gagal: $e';
          notifyListeners();
        },
      );
    } else {
      await g.initialize(serverClientId: googleWebClientId);
    }
  }

  @override
  void dispose() {
    _events?.cancel();
    super.dispose();
  }

  void _set(AuthStatus s, {AppUser? u, String? msg}) {
    status = s;
    user = u;
    message = msg;
    notifyListeners();
  }

  /// Dipanggil saat app dibuka. Ada refresh token: tukar langsung lalu ambil profil.
  Future<void> restore() async {
    _set(AuthStatus.restoring);
    if (await tokens.refreshToken() == null) {
      _set(AuthStatus.signedOut);
      return;
    }
    try {
      await api.refreshOnce();
      _set(AuthStatus.signedIn, u: await api.me());
    } on ApiException catch (e) {
      _handleSessionError(e);
    }
  }

  void _handleSessionError(ApiException e) {
    if (e.isTransient) {
      // Token tidak dihapus; tawarkan coba lagi.
      _set(AuthStatus.restoreFailed, msg: _text(e));
    } else {
      if (e.code == 'ACCOUNT_DISABLED') {
        _set(AuthStatus.signedOut, msg: 'Akun ini tidak dapat digunakan.');
      } else {
        // Sesi tidak valid: hapus sesi lokal.
        tokens.clear();
        _set(AuthStatus.signedOut, msg: 'Sesi berakhir. Silakan login kembali.');
      }
    }
  }

  /// Android/iOS. Di web login dipicu tombol Google (lihat [prepareGoogle]).
  Future<void> signInWithGoogle() async {
    if (busy) return;
    busy = true;
    message = null;
    notifyListeners();
    try {
      await prepareGoogle();
      final account = await GoogleSignIn.instance.authenticate();
      await _exchange(account.authentication.idToken);
    } on GoogleSignInException catch (e) {
      debugPrint('GoogleSignInException: code=${e.code}, '
          'description=${e.description}, details=${e.details}');
      if (e.code == GoogleSignInExceptionCode.canceled) {
        // Android sering melaporkan konfigurasi OAuth yang salah sebagai
        // "canceled", jadi jangan diam-diam diabaikan.
        message = 'Login dibatalkan atau tidak ada akun yang bisa dipakai. '
            'Jika Anda tidak membatalkan, periksa package name dan SHA-1 '
            'OAuth client Android di Google Cloud.\n'
            '(${e.description ?? 'tanpa detail'})';
      } else {
        message = 'Login Google gagal (${e.code.name}): ${e.description}';
      }
    } catch (e, st) {
      _handleLoginError(e, st);
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> _loginWithIdToken(String? idToken) async {
    if (busy) return;
    busy = true;
    message = null;
    notifyListeners();
    try {
      await _exchange(idToken);
    } catch (e, st) {
      _handleLoginError(e, st);
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> _exchange(String? idToken) async {
    if (idToken == null) {
      throw StateError('ID token kosong: periksa client ID');
    }
    final res = await api.loginWithGoogle(
      idToken: idToken,
      deviceName: _deviceName(),
    );
    await tokens.save(res.tokens);
    _set(AuthStatus.signedIn, u: res.user);
  }

  void _handleLoginError(Object e, StackTrace st) {
    debugPrint('Login error: $e\n$st');
    if (e is ApiException) {
      message = _text(e);
    } else if (e is StateError) {
      message = e.message;
    } else {
      message = 'Login gagal: $e';
    }
  }

  Future<void> logout() async {
    if (busy) return;
    busy = true;
    notifyListeners();
    String? msg;
    try {
      final refresh = await tokens.refreshToken();
      if (refresh != null) await api.logout(refresh); // 204
    } catch (e, st) {
      debugPrint('Logout server error: $e\n$st');
      // Sesi server belum terkonfirmasi dicabut; jangan klaim sebaliknya.
      msg = 'Keluar dari perangkat ini. Server tidak terjangkau, '
          'sesi di server belum terkonfirmasi dicabut.';
    }
    try {
      await tokens.clear();
    } catch (e, st) {
      debugPrint('Logout clear error: $e\n$st');
    }
    try {
      await prepareGoogle();
      await GoogleSignIn.instance.signOut();
    } catch (e, st) {
      debugPrint('Google signOut error: $e\n$st');
    }
    busy = false;
    _set(AuthStatus.signedOut, msg: msg);
  }

  String _text(ApiException e) {
    final rid = e.requestId == null ? '' : '\n(ID: ${e.requestId})';
    switch (e.code) {
      case ApiException.network:
        return 'Tidak dapat terhubung ke server. Periksa koneksi lalu coba lagi.';
      case 'GOOGLE_TOKEN_INVALID':
        return 'Login Google tidak dapat diverifikasi. Silakan coba lagi.';
      case 'ACCOUNT_DISABLED':
        return 'Akun ini tidak dapat digunakan.';
      case 'RATE_LIMITED':
        return 'Terlalu banyak percobaan. Tunggu sebentar lalu coba lagi.';
      case 'AUTH_PROVIDER_UNAVAILABLE':
      case 'SERVICE_UNAVAILABLE':
        return 'Layanan sedang sibuk. Coba lagi nanti.';
      default:
        return 'Terjadi kesalahan (${e.code}).$rid';
    }
  }

  String _deviceName() =>
      kIsWeb ? 'Flutter Web' : 'Flutter ${defaultTargetPlatform.name}';
}
