import 'package:flutter/widgets.dart';

/// Shows the texture [textureId].
///
/// With [placement], the texture is drawn at that rect of the parent (the
/// parent fills the page), which is how [PdfViewPinch] places its real-size
/// overlay. The native texture is updated in place by the platform, so the
/// placement simply follows the latest one. [revision] is ignored here; the
/// web implementation uses it to know when the texture holds a new render.
// ignore: non_constant_identifier_names
Widget PdfTexture({
  Key? key,
  required int textureId,
  Rect? placement,
  int? revision,
}) {
  final texture = Texture(key: key, textureId: textureId);
  if (placement == null) {
    return texture;
  }
  return Stack(
    children: [Positioned.fromRect(rect: placement, child: texture)],
  );
}
