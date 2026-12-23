/// Carries only campaign labels from a recognized content link into the
/// next authenticated event. Never persist links or authentication parameters.
abstract final class CampaignTouch {
  static Map<String, String>? _pending;
  static DateTime? _expires;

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
          !RegExp(r'\d{8}').hasMatch(value)) {
        labels[key] = value;
      }
    }
    labels.putIfAbsent(
      'source',
      () => labels.containsKey('referral') ? 'Referral' : 'Deep link',
    );
    _pending = labels;
    _expires = DateTime.now().add(const Duration(minutes: 30));
  }

  static Map<String, String> take() {
    final result = _pending;
    _pending = null;
    if (result == null || _expires?.isAfter(DateTime.now()) != true) return {};
    return result;
  }
}
