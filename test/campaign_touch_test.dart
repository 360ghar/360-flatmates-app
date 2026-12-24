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
  test('labels of an event that was not sent go out with the next one', () {
    final startup = campaign.session('A')!;
    campaign.failed(startup);
    expect(campaign.session('A'), isEmpty);
    expect(campaign.session('A'), isNull);

    campaign.capture(Uri.parse('https://example.org/?utm_source=ad'));
    final event = campaign.session('A')!;
    campaign.failed(event);
    expect(campaign.session('A'), {'source': 'ad'});
    expect(campaign.session('A'), isNull);
  });
  test('a late failure never replaces a newer link or crosses accounts', () {
    Uri link(String source) =>
        Uri.parse('https://example.org/?utm_source=$source');
    campaign.capture(link('old'));
    final old = campaign.session('A')!;
    campaign.capture(link('new'));
    campaign.failed(old);
    final event = campaign.session('A')!;
    expect(event, {'source': 'new'});
    campaign.session(null);
    campaign.failed(event);
    expect(campaign.session('B'), isEmpty);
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
  test('retains campaign slugs but discards prose and short phone numbers', () {
    campaign.capture(
      Uri.parse(
        'https://example.org/view/42?utm_source=web_ad&ref=555-1234&utm_content=Alice+Smith+needs+a+room&utm_campaign=winter-2026-02-31',
      ),
    );
    final labels = campaign.take();
    expect(labels['source'], 'web_ad');
    expect(labels.containsKey('referral'), isFalse);
    expect(labels.containsKey('content'), isFalse);
    expect(labels.containsKey('campaign'), isFalse);
  });
  test(
    'accepts campaign slugs and calendar suffixes within the privacy policy',
    () {
      for (final slug in ['winter-sale', 'winter-2028-02-29']) {
        campaign.capture(
          Uri.parse(
            'https://example.org/?utm_source=organic&utm_campaign=$slug&ref=invite-1234567',
          ),
        );
        expect(campaign.take(), {'source': 'organic', 'campaign': slug});
        campaign.clear();
      }
    },
  );
}
