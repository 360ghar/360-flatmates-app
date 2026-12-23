import 'package:flutter/foundation.dart';

/// Carries only campaign labels from a recognized content link into the
/// next authenticated event. Never persist links or authentication parameters.
final class CampaignTouch {
  Map<String, String>? _pending;
  DateTime? _expires;

  String? _account;
  void Function()? onCapture;

  void clear() {
    _pending = null;
    _expires = null;
    _account = null;
  }

  Map<String, String>? session(String? account) {
    if (account == null) {
      if (_account != null) clear();
      return null;
    }
    if (_account != null && account != _account) clear();
    final tags = take();
    if (account == _account && tags.isEmpty) return null;
    _account = account;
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

  void _capture(Uri link) {
    final labels = <String, String>{};
    for (final key in ['source', 'medium', 'campaign', 'content', 'referral']) {
      final value = link.queryParameters[key == 'referral' ? 'ref' : 'utm_$key']
          ?.trim();
      if (value != null &&
          RegExp(r'^[a-zA-Z0-9_ .+-]{1,80}$').hasMatch(value) &&
          (value.replaceAll(RegExp(r'\D'), '').length < 8 ||
              (key == 'campaign' &&
                  RegExp(
                    r'^[A-Za-z_-]+20\d{2}-(0[1-9]|1[0-2])-(0[1-9]|[12]\d|3[01])$',
                  ).hasMatch(value)))) {
        labels[key] = value;
      }
    }
    labels.putIfAbsent(
      'source',
      () => labels.containsKey('referral') ? 'Referral' : 'Deep link',
    );
    _pending = labels;
    _expires = DateTime.now().add(const Duration(minutes: 30));
    onCapture?.call();
  }

  Map<String, String> take() {
    final result = _pending;
    _pending = null;
    if (result == null || _expires?.isAfter(DateTime.now()) != true) return {};
    return result;
  }
}
