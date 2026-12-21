import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A phone registered with another project than the API's service account gets
/// no push, and nothing reports an error.
void main() {
  test('PUSH-1 both platforms use the Firebase project the API sends from', () {
    final android =
        jsonDecode(File('android/app/google-services.json').readAsStringSync())
            as Map<String, dynamic>;
    final ios = File('ios/GoogleService-Info.plist').readAsStringSync();

    expect((android['project_info'] as Map)['project_id'], 'oewang');
    expect(
      ios,
      matches(RegExp(r'<key>PROJECT_ID</key>\s*<string>oewang</string>')),
    );
    expect(ios, contains('<string>com.oewang.app</string>'));
  });
}
