import 'package:flutter/foundation.dart';

/// Overrides [isWebApp] in tests.
@visibleForTesting
bool? debugIsWebApp;

/// Whether this is the version that runs in a browser, which offers fewer
/// readings than the phone apps.
bool get isWebApp => debugIsWebApp ?? kIsWeb;
