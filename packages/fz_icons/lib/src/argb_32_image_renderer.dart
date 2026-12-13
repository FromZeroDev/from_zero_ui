import "dart:async";
import "dart:typed_data";

import "dart:ui" as ui;

import "package:flutter/material.dart";
import "package:flutter/services.dart";

class ARGB32ImageRenderer extends StatefulWidget {
  final Uint8List argb32Data; // ARGB32 byte data
  final int width;
  final int height;

  const ARGB32ImageRenderer({
    required this.argb32Data,
    required this.width,
    required this.height,
    super.key,
  });

  @override
  State<ARGB32ImageRenderer> createState() => _ARGB32ImageRendererState();
}

class _ARGB32ImageRendererState extends State<ARGB32ImageRenderer> {
  // TODO: 3 maybe we should implement a proper ImageProvider so it benefits from flutter caching, etc.
  Future<ui.Image>? _imageFuture;

  /// Last decoded image, kept only to dispose it once it is replaced
  ui.Image? _image;

  /// Incremented on every decode so a slow decode can tell it was superseded
  int _decodeId = 0;

  @override
  void initState() {
    super.initState();
    _decode();
  }

  @override
  void didUpdateWidget(covariant ARGB32ImageRenderer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.width != oldWidget.width ||
        widget.height != oldWidget.height ||
        !identical(widget.argb32Data, oldWidget.argb32Data)) {
      _decode();
    }
  }

  void _decode() {
    final decodeId = ++_decodeId;
    final future = _convertARGB32ToImage(widget.argb32Data, widget.width, widget.height);
    _imageFuture = future;
    future.then(
      (image) {
        if (!mounted || decodeId != _decodeId) {
          image.dispose();
          return;
        }
        // Runs before FutureBuilder's own listener, which only then swaps the
        // painted image, so the old one is never painted again after this.
        _image?.dispose();
        _image = image;
      },
      // FutureBuilder already renders the failure, this listener only owns disposal.
      onError: (Object _, StackTrace __) {},
    );
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.width.toDouble(),
      height: widget.height.toDouble(),
      child: FutureBuilder<ui.Image>(
        future: _imageFuture,
        builder: (context, snapshot) {
          if (snapshot.hasData) {
            return RawImage(image: snapshot.data, fit: BoxFit.contain);
          } else if (snapshot.hasError) {
            // log error ??
            return SizedBox.shrink();
          } else {
            return SizedBox.shrink();
          }
        },
      ),
    );
  }

  Future<ui.Image> _convertARGB32ToImage(Uint8List argb32, int width, int height) async {
    // Convert ARGB32 to RGBA
    final rgbaData = _argb32ToRgba(argb32);

    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      rgbaData,
      width,
      height,
      ui.PixelFormat.rgba8888,
      completer.complete,
    );
    return completer.future;
  }

  Uint8List _argb32ToRgba(Uint8List argb32) {
    // ARGB32: [A, R, G, B] per pixel -> Convert to RGBA: [R, G, B, A]
    final rgbaData = Uint8List(argb32.length);
    for (int i = 0; i < argb32.length; i += 4) {
      rgbaData[i] = argb32[i + 1]; // R
      rgbaData[i + 1] = argb32[i + 2]; // G
      rgbaData[i + 2] = argb32[i + 3]; // B
      rgbaData[i + 3] = argb32[i]; // A
    }
    return rgbaData;
  }
}
