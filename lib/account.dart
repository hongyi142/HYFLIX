import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:window_manager/window_manager.dart';
import 'api.dart';
import 'fetch.dart';
import 'save.dart';
import 'state.dart';
import 'ui.dart' show isDesktopOs;
import 'words.dart';

/// Sign-in and everything about the account, on Supabase. Failures are thrown;
/// [whyNot] puts them in words. [saver] keeps the library and settings.
class Account {
  GoTrueClient get _auth => Supabase.instance.client.auth;
  bool _proved = false;

  /// Picks up where this device left off, also without a connection.
  Future<void> start() async {
    // Back from Google in a browser, which loaded the page anew.
    if (kIsWeb) _google = Uri.base.queryParameters.containsKey('code');
    await Supabase.initialize(url: server, publishableKey: serverKey);
    if (_auth.currentSession != null) enter();
    // Signed out from elsewhere, such as a deleted account.
    _auth.onAuthStateChange.listen((e) {
      if (e.event == AuthChangeEvent.signedOut && app.signedIn) {
        saver.close();
        app.signOut();
      }
      // Phones come back from Google through a link that opens the app.
      if (e.event == AuthChangeEvent.signedIn && _google && !app.signedIn) {
        _google = false;
        enter();
      }
      if (e.event == AuthChangeEvent.userUpdated || e.event == AuthChangeEvent.tokenRefreshed) app.update(_read);
    }, onError: (_) {});
  }

  void _read() {
    final u = _auth.currentUser;
    if (u == null) return;
    app
      ..email = u.email ?? ''
      ..name = nameFrom(u.userMetadata, u.email);
  }

  /// Opens the app as whoever is signed in.
  void enter() {
    final u = _auth.currentUser!;
    app.signIn(fresh: true, name: nameFrom(u.userMetadata, u.email), email: u.email ?? '');
    final lang = u.userMetadata?['lang'];
    // Empty is English. People from Google have none until they choose.
    if (lang is String) app.language = lang == 'zh' ? '简体中文' : 'English';
    if (!kIsWeb) app.dl.load(u.id).ignore();
    saver.start(u.id).ignore();
    _torbox(u.id).ignore();
    // The server sends it once. Asking here also covers someone who closed the app halfway.
    if (u.appMetadata['welcomed'] != true) Supabase.instance.client.functions.invoke('welcome').ignore();
  }

  Future<void> _torbox(String who) async {
    final r = await Supabase.instance.client.from('torbox_keys').select('key').maybeSingle();
    if (r != null && _auth.currentUser?.id == who) app.update(() => app.torboxKey = r['key']);
  }

  /// Only the person themselves can read it back.
  Future<void> saveTorbox(String key) => Supabase.instance.client.from('torbox_keys').upsert({'user_id': _auth.currentUser!.id, 'key': key});

  bool _google = false;
  HttpServer? _back;

  /// False for people who only use Google, who have no password to ask for.
  bool get hasPassword => (_auth.currentUser?.appMetadata['providers'] as List?)?.contains('email') ?? true;

  /// Opens Google in the browser. On computers it completes once signed in; phones continue in [start].
  /// Returns false when the person tried again meanwhile.
  Future<bool> google() async {
    final r = await http.get(Uri.parse('$server/auth/v1/settings'), headers: {'apikey': serverKey}).timeout(const Duration(seconds: 10));
    if (jsonDecode(r.body)['external']?['google'] != true) throw const Trouble('Google sign-in isn’t ready yet.');
    // This page makes way for Google's, and [start] goes on from there.
    if (kIsWeb) {
      await _auth.signInWithOAuth(OAuthProvider.google, redirectTo: '${Uri.base.origin}${Uri.base.path}');
      return false;
    }
    if (!isDesktopOs) {
      _google = await _auth.signInWithOAuth(OAuthProvider.google, redirectTo: 'hyflix://login', authScreenLaunchMode: LaunchMode.externalApplication);
      if (!_google) throw const Trouble('Couldn’t open your browser.');
      return false;
    }
    // The browser hands the answer to this computer only. It is useless without the secret kept in the app.
    await _back?.close(force: true);
    final back = _back = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final late = Timer(const Duration(minutes: 5), () => back.close(force: true));
    try {
      final to = await _auth.getOAuthSignInUrl(provider: OAuthProvider.google, redirectTo: 'http://127.0.0.1:${back.port}/');
      if (!await launchUrl(Uri.parse(to.url), mode: LaunchMode.externalApplication)) throw const Trouble('Couldn’t open your browser.');
      await for (final q in back) {
        final code = q.uri.queryParameters['code'], no = q.uri.queryParameters['error'];
        // Browsers also ask for an icon.
        if (code == null && no == null) {
          q.response.statusCode = 404;
          await q.response.close();
          continue;
        }
        q.response
          ..headers.contentType = ContentType.html
          ..write('<!doctype html><meta charset="utf-8"><title>HYFLIX</title><body style="background:#06070b;color:#fff;font:600 20px system-ui;display:grid;place-items:center;height:90vh">${code == null ? tx('Sign-in was cancelled. You can close this page.', '登录已取消，可以关闭此页面。') : tx('You’re signed in. Go back to HYFLIX.', '登录成功，请回到 HYFLIX。')}');
        await q.response.close();
        if (code == null) throw const Trouble('Google sign-in was cancelled.');
        await _auth.exchangeCodeForSession(code);
        windowManager.focus().ignore();
        return true;
      }
      // Closed by a newer try, or after five minutes.
      return false;
    } finally {
      late.cancel();
      await back.close(force: true);
    }
  }

  /// Deletes the account and everything kept with it. [proof] is the password, or the email for people without one.
  Future<void> delete(String proof) async {
    if (hasPassword) {
      await signIn(app.email, proof);
    } else if (proof.trim().toLowerCase() != app.email.toLowerCase()) {
      throw const Trouble('That isn’t the email of this account.');
    }
    try {
      await Supabase.instance.client.functions.invoke('delete-account');
    } on FunctionException {
      throw const Trouble('Something went wrong. Try again.');
    }
    saver.close(forget: true);
    app.dl.wipe().ignore();
    app.signOut();
    // The account is gone, so this only clears the device.
    _auth.signOut(scope: SignOutScope.local).ignore();
  }

  Future<void> signIn(String email, String password) => _auth.signInWithPassword(email: email, password: password);

  /// False when the email already has an account.
  Future<bool> signUp(String name, String email, String password) async {
    final r = await _auth.signUp(email: email, password: password, data: {'name': name, 'lang': _lang});
    // Supabase answers a taken email with an empty user, so strangers can't probe for accounts.
    return r.session != null || (r.user?.identities?.isNotEmpty ?? false);
  }

  Future<void> confirm(String email, String code) => _auth.verifyOTP(email: email, token: code, type: OtpType.signup);
  Future<void> sendAgain(String email) => _auth.resend(email: email, type: OtpType.signup);

  Future<void> forgot(String email) {
    _proved = false;
    return _auth.resetPasswordForEmail(email);
  }

  /// A code works once, so a refused password can be tried again without it.
  Future<void> reset(String email, String code, String password) async {
    if (!_proved) await _auth.verifyOTP(email: email, token: code, type: OtpType.recovery);
    _proved = true;
    await _auth.updateUser(UserAttributes(password: password));
    _proved = false;
  }

  /// The language emails are written in: empty for English.
  String get _lang => zh ? 'zh' : '';
  void speak() => _auth.updateUser(UserAttributes(data: {'lang': _lang})).ignore();

  Future<void> rename(String name) => _auth.updateUser(UserAttributes(data: {'name': name}));

  /// Both ask for the current password, so an unlocked device is not enough.
  Future<void> changeEmail(String password, String email) async {
    await signIn(app.email, password);
    await _auth.updateUser(UserAttributes(email: email));
  }

  Future<void> changePassword(String password, String next) async {
    await signIn(app.email, password);
    await _auth.updateUser(UserAttributes(password: next));
  }

  /// Leaves at once. The server hears about it when it can.
  void signOut() {
    saver.close();
    app.signOut();
    _auth.signOut().ignore();
  }
}

Account account = Account();

String nameFrom(Map<String, dynamic>? data, String? email) {
  for (final x in [data?['name'], data?['full_name'], email?.split('@').first]) {
    if (x is String && x.trim().isNotEmpty) return x.trim();
  }
  return 'HYFLIX';
}

/// A sentence for the person, never the server's own wording.
String whyNot(Object e) => switch (e) {
  Trouble(:final text) => text,
  PostgrestException() => 'Something went wrong. Try again.',
  AuthRetryableFetchException() => 'Can’t connect. Check your internet connection, then try again.',
  AuthException(code: 'invalid_credentials') => 'That email and password don’t match.',
  AuthException(code: 'otp_expired') => 'That code is wrong or has expired.',
  AuthException(code: 'weak_password') => 'Choose a harder password to guess.',
  AuthException(code: 'same_password') => 'Choose a password you haven’t used here.',
  AuthException(code: 'email_exists' || 'user_already_exists') => 'This email already has an account.',
  AuthException(code: 'email_address_invalid') => 'This email doesn’t look complete.',
  AuthException(code: 'over_email_send_rate_limit' || 'over_request_rate_limit') => 'Too many tries just now. Wait a while, then try again.',
  AuthException(code: 'email_address_not_authorized') => 'We can’t send email to this address yet.',
  AuthException() => 'Something went wrong. Try again.',
  _ => 'Can’t connect. Check your internet connection, then try again.',
};
