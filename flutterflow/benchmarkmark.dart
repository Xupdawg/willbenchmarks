// Optional FlutterFlow custom action: benchmarkmark
// Argument: phase (String, non-nullable). Return Value: none.
// Paste below FlutterFlow's automatic imports.
// Only pass fixed phase names; do not pass user text, filenames or identifiers.

import 'package:willbenchmarks/willbenchmarks.dart';

Future<void> benchmarkmark(String phase) async {
  await Willbenchmarks.mark(phase);
}
