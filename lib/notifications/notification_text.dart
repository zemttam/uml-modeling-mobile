// Fixed notification text (design D8). Deliberately OUTSIDE app_i18n.dart:
// the spec requires the fixed Spanish string regardless of the device's or
// app's language selection, so the in-app EN/ES i18n is not consulted.

import 'package:flutter/foundation.dart';

/// The notification body template, fixed Spanish (design D8).
@visibleForTesting
const String projectActivityBodyTemplate =
    'Tu proyecto <name> está siendo modificado.';

/// The notification body for a project, fixed Spanish (design D8): the
/// app's language toggle does not affect this text (spec: Notification body
/// in Spanish).
String projectActivityBody(String projectName) =>
    'Tu proyecto $projectName está siendo modificado.';
