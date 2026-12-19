import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdfx/src/renderer/rgba_data.dart';
import 'package:pdfx/src/renderer/web/rgba_data.dart';
import 'package:web/web.dart' as web;

class PdfTexture extends StatefulWidget {
  const PdfTexture({
    super.key,
    required this.textureId,
    this.placement,
    this.revision,
  });

  final int textureId;

  /// Where to draw the texture in the parent, which fills the page. Used by
  /// [PdfViewPinch] for its real-size overlay.
  ///
  /// With a placement, the widget reads the texture again when [revision]
  /// changes (not on the texture event) and keeps the placement together with
  /// the image read for it: the previous image stays at the previous placement
  /// until the new image is decoded, then both change at once. Moving the
  /// placement before the decode finished showed the previous region's pixels
  /// at the new position for a frame or two.
  final Rect? placement;

  /// Changes whenever the texture holds a new render for [placement].
  final int? revision;

  @override
  State<PdfTexture> createState() => _PdfTextureState();

  RgbaData? get data =>
      (web.window.getProperty('pdfx_texture_$textureId'.toJS) as JSRgbaData?)
          ?.toDart;
}

class _PdfTextureState extends State<PdfTexture> {
  ui.Image? _image;

  /// The placement [_image] was read for (only with [PdfTexture.placement]).
  Rect? _imagePlacement;
  bool _firstBuild = true;

  /// Bumped by every [_load]. Decodes can finish out of order (a larger or
  /// busier image takes longer), so only the latest request may set [_image].
  int _updateRequest = 0;

  bool get _placed => widget.placement != null;

  @override
  void initState() {
    super.initState();
    _WebTextureManager.instance.register(widget.textureId, this);
    if (_placed) {
      // Read now: the texture and the placement given with it belong together.
      _requestUpdate();
    }
  }

  @override
  void dispose() {
    _WebTextureManager.instance.unregister(widget.textureId, this);
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant PdfTexture oldWidget) {
    if (oldWidget.textureId != widget.textureId) {
      _WebTextureManager.instance.unregister(oldWidget.textureId, this);
      _WebTextureManager.instance.register(widget.textureId, this);
      _image = null;
      _imagePlacement = null;
      _requestUpdate();
    } else if (_placed &&
        (oldWidget.revision != widget.revision ||
            oldWidget.placement != widget.placement)) {
      _requestUpdate();
    }
    super.didUpdateWidget(oldWidget);
  }

  /// The texture event from JS. A placed texture is read on [revision]
  /// instead: the event can come before the new placement is built, and
  /// reading then would pair the new image with the previous placement.
  void _onTextureEvent() {
    if (!_placed) {
      _requestUpdate();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_firstBuild) {
      _firstBuild = false;
      if (!_placed) {
        Future.delayed(Duration.zero, _requestUpdate);
      }
    }
    final image = RawImage(
      image: _image,
      alignment: Alignment.topLeft,
      fit: BoxFit.fill,
    );
    if (!_placed) {
      return image;
    }
    final placement = _imagePlacement;
    if (_image == null || placement == null) {
      return const SizedBox.shrink();
    }
    return Stack(
      children: [Positioned.fromRect(rect: placement, child: image)],
    );
  }

  /// Reads the texture as it is now, together with the current placement.
  void _requestUpdate() => _load(widget.data, widget.placement);

  Future<void> _load(RgbaData? data, Rect? placement) async {
    final request = ++_updateRequest;
    ui.Image? image;
    if (data != null) {
      final codec = await ui.instantiateImageCodec(data.data);
      final frame = await codec.getNextFrame();
      image = frame.image;
    } else {
      // Never set state synchronously: this runs from initState and
      // didUpdateWidget too.
      await null;
    }
    if (request != _updateRequest || !mounted) {
      // A newer request superseded this one; its image must not be replaced
      // by this older one.
      image?.dispose();
      return;
    }
    setState(() {
      _image = image;
      _imagePlacement = placement;
    });
  }
}

class RawImageStreamCompleter extends ImageStreamCompleter {
  RawImageStreamCompleter(ui.Image image) {
    setImage(ImageInfo(image: image));
  }
}

/// Receiving WebTexture update event from JS side.
class _WebTextureManager {
  _WebTextureManager._() {
    _events.receiveBroadcastStream().listen((event) {
      if (event is int) {
        notify(event);
      }
    });
  }

  static final instance = _WebTextureManager._();

  final _id2states = <int, List<_PdfTextureState>>{};
  final _events = const EventChannel('io.scer.pdf_renderer/web_events');

  void register(int id, _PdfTextureState state) =>
      _id2states.putIfAbsent(id, () => []).add(state);

  void unregister(int id, _PdfTextureState state) {
    final states = _id2states[id];
    if (states != null) {
      if (states.remove(state)) {
        if (states.isEmpty) {
          _id2states.remove(id);
        }
      }
    }
  }

  void notify(int id) {
    final list = _id2states[id];
    if (list != null) {
      for (final s in list) {
        s._onTextureEvent();
      }
    }
  }
}
