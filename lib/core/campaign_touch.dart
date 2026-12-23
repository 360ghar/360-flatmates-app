/// Carries only campaign labels from a recognized content link into the
/// next authenticated event. Never persist links or authentication parameters.
abstract final class CampaignTouch {
  static Map<String, String>? _pending;
  static DateTime? _expires;

  static String? _account;
  static void Function()? onCapture;

  static void clear() {
    _pending = null;
    _expires = null;
    _account = null;
  }

  static Map<String, String>? session(String? account) {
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

  static void capture(Uri link) {
    final labels = <String, String>{};
    for (final key in [
      'source',
      'medium',
      'campaign',
      'term',
      'content',
      'referral',
    ]) {
      final value = link.queryParameters[key == 'referral' ? 'ref' : 'utm_$key']
          ?.trim();
      if (value != null &&
          RegExp(r'^[a-zA-Z0-9_ .+-]{1,80}$').hasMatch(value) &&
          value.replaceAll(RegExp(r'\D'), '').length < 8) {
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

  static Map<String, String> take() {
    final result = _pending;
    _pending = null;
    if (result == null || _expires?.isAfter(DateTime.now()) != true) return {};
    return result;
  }
}
