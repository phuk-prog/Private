import '../layout_designs.dart';

/// Switches an installation to the Colour Blocks look once. Later layout
/// choices made in Settings are never overridden.
Future<bool> applyNewLookOnce({
  required Future<String?> Function() readMarker,
  required Future<void> Function() writeMarker,
  required void Function(int layoutId) setLayout,
}) async {
  try {
    if (await readMarker() != null) return false;
    // Record first: if storage fails, the user's current look is kept rather
    // than being replaced again on every start.
    await writeMarker();
    setLayout(colourBlocksLayoutId);
    return true;
  } catch (_) {
    // A cosmetic change must never stop the app from opening.
    return false;
  }
}
