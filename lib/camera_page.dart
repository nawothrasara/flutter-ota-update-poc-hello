import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:camera_windows/camera_windows.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'face_camera.dart';
import 'face_filter.dart';

/// A colour effect. The same matrix is used for the preview and the photo.
enum CameraEffect {
  normal('Normal', null),
  blackAndWhite('Black & White', [
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0, //
    0, 0, 0, 1, 0, //
  ]),
  sepia('Sepia', [
    0.393, 0.769, 0.189, 0, 0, //
    0.349, 0.686, 0.168, 0, 0, //
    0.272, 0.534, 0.131, 0, 0, //
    0, 0, 0, 1, 0, //
  ]),
  warm('Warm', [
    1.15, 0, 0, 0, 10, //
    0, 1.03, 0, 0, 0, //
    0, 0, 0.82, 0, 0, //
    0, 0, 0, 1, 0, //
  ]),
  cool('Cool', [
    0.85, 0, 0, 0, 0, //
    0, 1, 0, 0, 0, //
    0, 0, 1.18, 0, 10, //
    0, 0, 0, 1, 0, //
  ]),
  invert('Invert', [
    -1, 0, 0, 0, 255, //
    0, -1, 0, 0, 255, //
    0, 0, -1, 0, 255, //
    0, 0, 0, 1, 0, //
  ]);

  const CameraEffect(this.label, this.matrix);

  final String label;
  final List<double>? matrix;

  ColorFilter? get filter {
    final matrix = this.matrix;
    return matrix == null ? null : ColorFilter.matrix(matrix);
  }
}

typedef OpenCamera = Future<FaceCamera> Function(
  int index, {
  required bool detectFaces,
  required void Function(FaceCamera camera) onStopped,
});

/// OpenCV cannot list cameras. camera_windows can, without switching them on,
/// and in the same order as OpenCV because both ask Windows Media Foundation.
Future<int> _countCameras() async =>
    (await CameraWindows().availableCameras()).length;

/// Camera screen for Windows. Android does not use this page.
class CameraPage extends StatefulWidget {
  const CameraPage({
    super.key,
    required this.version,
    this.countCameras = _countCameras,
    this.openCamera = FaceCamera.open,
  });

  final String version;

  // Replaced in tests.
  final Future<int> Function() countCameras;
  final OpenCamera openCamera;

  @override
  State<CameraPage> createState() => _CameraPageState();
}

class _CameraPageState extends State<CameraPage> {
  int _cameraCount = 0;
  int _index = 0;
  FaceCamera? _camera;
  CameraEffect _effect = CameraEffect.normal;
  bool _catFilter = true;
  String? _error;
  bool _opening = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void dispose() {
    final camera = _camera;
    _camera = null;
    if (camera != null) unawaited(camera.close());
    super.dispose();
  }

  /// Closes the current camera, then opens the one at [_index].
  Future<void> _open() async {
    if (_opening) return;
    final old = _camera;
    setState(() {
      _opening = true;
      _error = null;
      _camera = null;
    });

    FaceCamera? next;
    var stopped = false;
    String? error;
    try {
      // Close the old one first; the same camera may be opened again.
      if (old != null) await old.close();
      final count = await widget.countCameras();
      if (!mounted) return;
      _cameraCount = count;
      if (count == 0) {
        error = 'No camera found. Connect a camera and try again.';
      } else {
        if (_index >= count) _index = 0;
        next = await widget.openCamera(
          _index,
          detectFaces: _catFilter,
          onStopped: (camera) {
            stopped = true;
            _onCameraStopped(camera);
          },
        );
        if (stopped) throw StateError('The camera stopped while opening');
      }
    } catch (e) {
      debugPrint('Camera open failed: $e');
      error = e is CameraBlockedException
          ? 'Camera access is blocked. Open Windows Settings > Privacy & '
                'security > Camera, turn on camera access and "Let desktop '
                'apps access your camera", then try again.'
          : 'The camera could not start. It may be in use by another app. '
                'Close other camera apps and try again.';
      await next?.close();
      next = null;
    }

    if (!mounted) {
      await next?.close();
      return;
    }
    // The button may have been pressed while the camera was opening.
    next?.detectFaces = _catFilter;
    setState(() {
      _opening = false;
      _camera = next;
      _error = error;
    });
  }

  /// Handles a camera that stops while running, for example when unplugged.
  void _onCameraStopped(FaceCamera camera) {
    if (!mounted || camera != _camera) return;
    setState(() {
      _camera = null;
      _error =
          'The camera stopped. It may be unplugged or in use by another '
          'app. Check it and try again.';
    });
    unawaited(camera.close());
  }

  void _setCatFilter(bool on) {
    setState(() => _catFilter = on);
    _camera?.detectFaces = on;
  }

  void _switchCamera() {
    _index = (_index + 1) % _cameraCount;
    _open();
  }

  Future<void> _capture() async {
    final frame = _camera?.frame.value;
    if (frame == null || _saving) return;
    // Exactly what is on screen now; the camera keeps running meanwhile.
    final image = frame.image.clone();
    final faces = _catFilter ? frame.faces : const <FaceShape>[];
    final effect = _effect;
    setState(() => _saving = true);
    String message;
    try {
      message = 'Saved: ${await _savePhoto(image, effect, faces)}';
    } catch (e) {
      debugPrint('Capture failed: $e');
      message = 'The photo could not be saved. Please try again.';
    }
    image.dispose();
    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<String> _savePhoto(
    ui.Image image,
    CameraEffect effect,
    List<FaceShape> faces,
  ) async {
    final png = await _drawPhoto(image, effect, faces);
    final downloads = await getDownloadsDirectory();
    if (downloads == null) {
      throw const FileSystemException('Downloads folder not found');
    }
    final folder = Directory('${downloads.path}\\Hello Rasara');
    await folder.create(recursive: true);
    // 2026-12-25T10:11:12.123456 -> 2026-12-25_10-11-12-123456
    final stamp = DateTime.now()
        .toIso8601String()
        .replaceFirst('T', '_')
        .replaceAll(RegExp('[:.]'), '-');
    final file = File('${folder.path}\\Photo_$stamp.png');
    await file.writeAsBytes(png, flush: true);
    return file.path;
  }

  Future<List<int>> _drawPhoto(
    ui.Image image,
    CameraEffect effect,
    List<FaceShape> faces,
  ) async {
    final recorder = ui.PictureRecorder();
    paintScene(Canvas(recorder), image, effect.filter, faces);
    final picture = recorder.endRecording();
    ui.Image? result;
    try {
      result = await picture.toImage(image.width, image.height);
      final data = await result.toByteData(format: ui.ImageByteFormat.png);
      return data!.buffer.asUint8List();
    } finally {
      result?.dispose();
      picture.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ready = _camera != null && !_opening && !_saving;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Center(child: _buildPreview()),
      // In the bottom bar, so the SnackBar never covers the buttons.
      bottomNavigationBar: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final effect in CameraEffect.values)
                    ChoiceChip(
                      label: Text(effect.label),
                      selected: effect == _effect,
                      onSelected: (_) => setState(() => _effect = effect),
                    ),
                ],
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                FilterChip(
                  avatar: const Icon(Icons.pets),
                  label: const Text('Kan + As'),
                  tooltip: 'Cat ears and cartoon eyes',
                  selected: _catFilter,
                  onSelected: _setCatFilter,
                ),
                const SizedBox(width: 12),
                FilledButton.icon(
                  onPressed: ready ? _capture : null,
                  icon: const Icon(Icons.camera_alt),
                  label: Text(_saving ? 'Saving...' : 'Capture'),
                ),
                if (_cameraCount > 1) ...[
                  const SizedBox(width: 12),
                  IconButton.filledTonal(
                    tooltip: 'Switch camera',
                    onPressed: _opening || _saving ? null : _switchCamera,
                    icon: const Icon(Icons.cameraswitch),
                  ),
                ],
              ],
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(
                widget.version.isEmpty ? '' : 'Version ${widget.version}',
                style: const TextStyle(fontSize: 12, color: Colors.white70),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPreview() {
    final error = _error;
    if (error != null) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.no_photography, size: 64, color: Colors.white70),
            const SizedBox(height: 16),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Text(
                error,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 16, color: Colors.white),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(onPressed: _open, child: const Text('Try again')),
          ],
        ),
      );
    }

    final camera = _camera;
    if (camera == null) return const CircularProgressIndicator();
    return ValueListenableBuilder(
      valueListenable: camera.frame,
      builder: (context, frame, _) {
        if (frame == null) return const SizedBox.shrink();
        return AspectRatio(
          aspectRatio: frame.image.width / frame.image.height,
          child: CustomPaint(
            painter: _ScenePainter(
              frame,
              _effect,
              _catFilter ? frame.faces : const [],
            ),
          ),
        );
      },
    );
  }
}

class _ScenePainter extends CustomPainter {
  const _ScenePainter(this.frame, this.effect, this.faces);

  final CameraFrame frame;
  final CameraEffect effect;
  final List<FaceShape> faces;

  @override
  void paint(Canvas canvas, Size size) {
    final image = frame.image;
    canvas
      ..clipRect(Offset.zero & size) // Ears may reach over the edge.
      ..scale(size.width / image.width, size.height / image.height);
    paintScene(canvas, image, effect.filter, faces);
  }

  @override
  bool shouldRepaint(_ScenePainter old) =>
      frame != old.frame || effect != old.effect || faces != old.faces;
}
