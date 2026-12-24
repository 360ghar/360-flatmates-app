import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/app_failure.dart';
import 'auth_controller.dart';
import 'data/auth_repository.dart';
import 'identifier.dart';

enum PasswordResetStep { idle, sendingOtp, otpSent, verifying, success, error }

class PasswordResetState {
  final PasswordResetStep step;

  /// The identifier (phone or email) the reset OTP was sent to.
  final String? identifier;

  /// Whether the reset is running over the phone (SMS) or email channel.
  final AuthChannel channel;

  /// Set on [PasswordResetStep.error]: a key for `resolveAuthError`.
  final String? errorMessage;

  const PasswordResetState({
    this.step = PasswordResetStep.idle,
    this.identifier,
    this.channel = AuthChannel.phone,
    this.errorMessage,
  });

  PasswordResetState _to(PasswordResetStep step, {String? errorMessage}) =>
      PasswordResetState(
        step: step,
        identifier: identifier,
        channel: channel,
        errorMessage: errorMessage,
      );
}

class PasswordResetController extends AutoDisposeNotifier<PasswordResetState> {
  /// The identifier whose code the server accepted. A code works once, so a
  /// retry (the new password was refused, the connection dropped) goes on with
  /// the session that code opened instead of sending it again.
  String? _acceptedFor;

  late final AuthRepository _repository = ref.read(authRepositoryProvider);

  @override
  PasswordResetState build() {
    // Leaving with the password unchanged must not leave a session behind.
    ref.onDispose(_dropSession);
    return const PasswordResetState();
  }

  Future<void> _dropSession() async {
    if (_acceptedFor == null) return;
    _acceptedFor = null;
    try {
      await _repository.signOut();
    } catch (e) {
      debugPrint('PasswordResetController._dropSession: $e');
    }
  }

  void restoreOtpSent({
    required String identifier,
    required AuthChannel channel,
  }) {
    final trimmed = identifier.trim();
    if (trimmed.isEmpty) return;
    if (state.identifier == trimmed && state.channel == channel) return;
    state = PasswordResetState(
      step: PasswordResetStep.otpSent,
      identifier: trimmed,
      channel: channel,
    );
  }

  /// Sends a reset OTP. Auto-detects the channel from the identifier (an email
  /// shape means email; otherwise phone) — decision 1: OTP for both channels.
  Future<void> sendOtp(String identifier) async {
    final normalized = normalizeIdentifier(identifier);
    final channel = looksLikeEmail(normalized)
        ? AuthChannel.email
        : AuthChannel.phone;
    state = PasswordResetState(
      step: PasswordResetStep.sendingOtp,
      identifier: normalized,
      channel: channel,
    );
    final running = ref.keepAlive();
    try {
      final status = await _repository.checkIdentifierStatus(normalized);
      if (!status.exists) {
        state = state._to(
          PasswordResetStep.error,
          errorMessage: 'failure:account_not_found',
        );
        return;
      }

      if (channel == AuthChannel.email) {
        await _repository.sendPasswordResetEmailOtp(normalized);
      } else {
        await _repository.requestOtp(normalized);
      }
      await _dropSession();
      state = state._to(PasswordResetStep.otpSent);
    } catch (e) {
      state = state._to(
        PasswordResetStep.error,
        errorMessage: authErrorKey(e, authOp: 'resetSend'),
      );
    } finally {
      running.close();
    }
  }

  Future<bool> verifyOtpAndSetPassword({
    required String otp,
    required String newPassword,
  }) async {
    final identifier = state.identifier;
    if (identifier == null) return false;

    state = state._to(PasswordResetStep.verifying);
    final running = ref.keepAlive();
    try {
      await _verify(identifier, otp);
      await _repository.changePassword(newPassword);
      // The reset OTP already proved identity and created a session — keep
      // the user signed in and hand over to the authenticated redirect chain.
      _acceptedFor = null;
      await ref
          .read(authControllerProvider.notifier)
          .completePasswordReset(
            identifier: identifier,
            channel: state.channel,
          );
      state = state._to(PasswordResetStep.success);
      return true;
    } catch (e) {
      state = state._to(
        PasswordResetStep.error,
        errorMessage: authErrorKey(
          e,
          authOp: _acceptedFor == null ? 'verify' : 'resetPassword',
        ),
      );
      return false;
    } finally {
      running.close();
    }
  }

  /// Opens a session with the code, or goes on with the one it opened before.
  /// The backend must know the account every time.
  Future<void> _verify(String identifier, String otp) async {
    try {
      if (_acceptedFor == identifier) {
        await _repository.checkAccount();
      } else if (state.channel == AuthChannel.email) {
        await _repository.verifyEmailOtp(email: identifier, otp: otp);
      } else {
        await _repository.verifyOtp(phone: identifier, otp: otp);
      }
      _acceptedFor = identifier;
    } on AppFailure catch (e) {
      // Supabase took the code; our backend refused the account or did not
      // answer. Only the second is worth another try.
      _acceptedFor = identifier;
      if (e is AuthExpiredFailure ||
          e is PermissionFailure ||
          e is NotFoundFailure) {
        await _dropSession();
      }
      rethrow;
    }
  }
}

final passwordResetControllerProvider =
    NotifierProvider.autoDispose<PasswordResetController, PasswordResetState>(
      PasswordResetController.new,
    );
