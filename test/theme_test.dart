import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:taskflow_copilot/ui/theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // On the web, a font that is not bundled arrives after the first screen is
  // drawn, and Hebrew labels that were measured before that are cut off.
  test('the font of the theme is bundled with the app', () async {
    final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
    final bundled = manifest.cast<Map<String, dynamic>>().map((font) => font['family']);

    expect(bundled, contains(buildTheme().textTheme.bodyMedium!.fontFamily));
  });
}
