import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates_app/core/campaign_touch.dart';

void main() {
  tearDown(() {
    CampaignTouch.onCapture = null;
    CampaignTouch.clear();
  });
  test('restored sessions report once and warm links report immediately', () {
    expect(CampaignTouch.session('A'), isEmpty);
    expect(CampaignTouch.session('A'), isNull);
    Map<String, String>? received;
    CampaignTouch.onCapture = () => received = CampaignTouch.session('A');
    CampaignTouch.capture(
      Uri.parse('https://example.org/?utm_source=listing&ref=98765-43210'),
    );
    expect(received, {'source': 'listing'});
    expect(CampaignTouch.session('A'), isNull);
  });
  test('logout and account switches clear unconsumed touches', () {
    CampaignTouch.session('A');
    CampaignTouch.capture(Uri.parse('https://example.org/?utm_source=private'));
    expect(CampaignTouch.session('B'), isEmpty);
    CampaignTouch.capture(Uri.parse('https://example.org/?utm_source=private'));
    CampaignTouch.session(null);
    expect(CampaignTouch.session('A'), isEmpty);
  });
}
