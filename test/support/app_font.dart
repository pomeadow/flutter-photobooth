import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_photobooth/theme/app_theme.dart';

/// Loads the real guest font, for tests that check whether text fits (the
/// default test font is much wider).
Future<void> loadAppFont() async {
  final bytes = await File('assets/fonts/DynaPuff.ttf').readAsBytes();
  await (FontLoader(
    AppFonts.display,
  )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
}
