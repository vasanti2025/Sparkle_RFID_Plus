import 'dart:async';

import 'package:flutter/material.dart';

import '../../features/auth/data/datasources/auth_local_data_source.dart';
import '../../features/auth/data/models/user_model.dart';
import '../../features/auth/domain/entities/user.dart';
import '../../features/auth/presentation/pages/login_page.dart';
import '../../features/location/location_sync_service.dart';
import '../di/injection.dart';
import 'app_session.dart';

/// Sends the user to login when the saved token is expired or the server rejects it.
class SessionExpiry {
  SessionExpiry._();

  static final navigatorKey = GlobalKey<NavigatorState>();
  static bool _busy = false;

  static void onUnauthorized(String path) {
    unawaited(_rejected(path));
  }

  static Future<void> enforce() async {
    if (_busy || !Injection.ready) return;
    final token = AppSession.token;
    if (token.isEmpty || authTokenUsable(token)) return;
    _busy = true;
    try {
      final user = await Injection.restoreSession();
      if (user != null && user.token.isNotEmpty && authTokenUsable(user.token)) {
        _apply(user);
        return;
      }
      await _openLogin();
    } catch (_) {
      await _openLogin();
    } finally {
      _busy = false;
    }
  }

  static Future<void> _rejected(String path) async {
    if (_busy || !Injection.ready || AppSession.token.isEmpty) return;
    if (path.toLowerCase().contains('clientonboardinglogin')) return;
    _busy = true;
    try {
      final user = await Injection.restoreSession.refresh();
      if (user != null && user.token.isNotEmpty) {
        _apply(user);
        return;
      }
      await _openLogin();
    } catch (_) {
      await _openLogin();
    } finally {
      _busy = false;
    }
  }

  static void _apply(User user) {
    AppSession.apply(
      clientCode: user.clientCode,
      userId: user.id,
      token: user.token,
      branchId: user.branchId,
      branchName: user.branchName,
      branchNo: user is UserModel ? user.branchNumber : null,
      employeeId: user is UserModel ? user.staffId : null,
      companyId: user is UserModel ? user.companyId : null,
      roleId: user.roleId,
      roleName: user.roleName,
      employeeName: user.displayName,
    );
  }

  static Future<void> _openLogin() async {
    try {
      await LocationSyncService.applySettings(false);
    } catch (_) {}
    if (Injection.ready) {
      Injection.productSync.abandon();
      try {
        await Injection.signOut();
      } catch (_) {}
    }
    AppSession.clear();
    final navigator = navigatorKey.currentState;
    if (navigator == null) return;
    navigator.pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const LoginPage()),
      (_) => false,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = navigatorKey.currentContext;
      if (context == null) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('Session expired. Please sign in again.')),
      );
    });
  }
}
