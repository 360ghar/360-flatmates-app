import 'package:flutter/foundation.dart';

/// Carries only campaign labels from a recognized content link into the
/// next authenticated event. Never persist links or authentication parameters.
final class CampaignTouch {
  Map<String, String>? _pending;
  final Stopwatch _age = Stopwatch();
  int? _lastLabels;

  String? _account;
  Map<String, String>? _attempt;
  bool _retry = false;
  void Function()? onCapture;

  /// The event that carried [attempt] was not sent: the next [session] of the
  /// same account sends it again, unless a newer link was opened meanwhile.
  void failed(Map<String, String> attempt) {
    if (!identical(attempt, _attempt)) return;
    _attempt = null;
    _retry = true;
    if (attempt.isNotEmpty) _pending = attempt;
  }

  void clear() {
    _pending = null;
    _age.stop();
    _lastLabels = null;
    _account = null;
    _attempt = null;
    _retry = false;
  }

  Map<String, String>? session(String? account) {
    if (account == null) {
      if (_account != null) clear();
      return null;
    }
    if (_account != null && account != _account) clear();
    final tags = take();
    if (account == _account && tags.isEmpty && !_retry) return null;
    _account = account;
    _retry = false;
    _attempt = tags;
    return tags;
  }

  void capture(Uri link) {
    try {
      _capture(link);
    } on FormatException {
      debugPrint('CampaignTouch.capture: malformed query');
    } on ArgumentError {
      debugPrint('CampaignTouch.capture: invalid query encoding');
    }
  }

  static bool _datedCampaign(String value) {
    final date = RegExp(
      r'^[A-Za-z_-]+(20\d{2}-\d{2}-\d{2})$',
    ).firstMatch(value)?.group(1);
    return date != null &&
        DateTime.tryParse(
              '${date}T00:00:00Z',
            )?.toIso8601String().substring(0, 10) ==
            date;
  }

  void _capture(Uri link) {
    final labels = <String, String>{};
    for (final key in ['source', 'medium', 'campaign', 'content', 'referral']) {
      final value = link.queryParameters[key == 'referral' ? 'ref' : 'utm_$key']
          ?.trim();
      if (value != null &&
          RegExp(r'^[A-Za-z][A-Za-z0-9_-]{0,63}$').hasMatch(value) &&
          (value.replaceAll(RegExp(r'\D'), '').length < 7 ||
              (key == 'campaign' && _datedCampaign(value)))) {
        labels[key] = value;
      }
    }
    labels.putIfAbsent(
      'source',
      () => labels.containsKey('referral') ? 'Referral' : 'Deep link',
    );
    final fingerprint = Object.hashAll(
      labels.entries.map((item) => Object.hash(item.key, item.value)),
    );
    if (_lastLabels == fingerprint &&
        _age.elapsed < const Duration(seconds: 2)) {
      return;
    }
    _lastLabels = fingerprint;
    _age
      ..reset()
      ..start();
    _attempt = null;
    _pending = labels;
    onCapture?.call();
  }

  Map<String, String> take() {
    final result = _pending;
    _pending = null;
    if (result == null || _age.elapsed >= const Duration(minutes: 30)) {
      return {};
    }
    return result;
  }
}
