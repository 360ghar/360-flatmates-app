import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates_app/core/campaign_touch.dart';

void main() {
  final campaign = CampaignTouch();
  tearDown(() {
    campaign.onCapture = null;
    campaign.clear();
  });
  test('restored sessions report once and warm links report immediately', () {
    expect(campaign.session('A'), isEmpty);
    expect(campaign.session('A'), isNull);
    Map<String, String>? received;
    campaign.onCapture = () => received = campaign.session('A');
    campaign.capture(
      Uri.parse('https://example.org/?utm_source=instagram&ref=98765-43210'),
    );
    expect(received, {'source': 'instagram'});
    expect(campaign.session('A'), isNull);
  });
  test('duplicate initial and stream links report just once', () {
    var count = 0;
    campaign.onCapture = () => count++;
    final link = Uri.parse('https://example.org/?utm_source=campaign');
    campaign.capture(link);
    campaign.capture(link);
    expect(count, 1);
    campaign.clear();
    campaign.capture(link);
    expect(count, 2);
  });
  test('different campaign fields with equal values are distinct', () {
    campaign.capture(Uri.parse('https://example.org/?utm_medium=ad'));
    campaign.capture(Uri.parse('https://example.org/?utm_campaign=ad'));
    expect(campaign.take()['campaign'], 'ad');
  });
  test('logout and account switches clear unconsumed touches', () {
    campaign.session('A');
    campaign.capture(Uri.parse('https://example.org/?utm_source=private'));
    expect(campaign.session('B'), isEmpty);
    campaign.capture(Uri.parse('https://example.org/?utm_source=private'));
    campaign.session(null);
    expect(campaign.session('A'), isEmpty);
  });
}
