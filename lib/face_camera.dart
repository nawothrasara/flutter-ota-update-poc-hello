import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:opencv_dart/opencv.dart' as cv;

import 'face_filter.dart';

/// One mirrored camera image and the faces to decorate on it.
class CameraFrame {
  const CameraFrame(this.image, this.faces);

  final ui.Image image;
  final List<FaceShape> faces;
}

/// Windows privacy settings do not let this app use the camera.
class CameraBlockedException implements Exception {
  const CameraBlockedException();
}

/// A running camera. OpenCV reads the frames and finds the faces in a separate
/// isolate, so the screen never waits for the camera.
class FaceCamera {
  FaceCamera._(this._onStopped);

  static const _model = 'assets/yunet/face_detection_yunet_2023mar.onnx';
  static const _openTimeout = Duration(seconds: 20);
  static const _closeTimeout = Duration(seconds: 5);

  final void Function(FaceCamera camera) _onStopped;
  final _messages = ReceivePort();
  final _frame = ValueNotifier<CameraFrame?>(null);
  final _firstFrame = Completer<void>();
  final _exited = Completer<void>();
  final _tracker = FaceTracker();
  final _clock = Stopwatch()..start();
  Isolate? _isolate;
  SendPort? _commands;
  Future<void>? _closing;
  bool _detectFaces = true;

  /// The newest frame. Its image is valid until the next one arrives; clone it
  /// to keep it longer.
  ValueListenable<CameraFrame?> get frame => _frame;

  /// Opens [source], a camera number (or a video file path, for tests), and
  /// completes when the first frame is ready.
  static Future<FaceCamera> open(
    Object source, {
    required bool detectFaces,
    required void Function(FaceCamera camera) onStopped,
  }) async {
    final camera = FaceCamera._(onStopped).._detectFaces = detectFaces;
    try {
      final model = await rootBundle.load(_model);
      camera._messages.listen(camera._onMessage);
      final port = camera._messages.sendPort;
      camera._isolate = await Isolate.spawn(
        _readCamera,
        _WorkerArgs(source, Uint8List.sublistView(model), detectFaces, port),
        onError: port,
        onExit: port,
      );
      await camera._firstFrame.future.timeout(_openTimeout);
      return camera;
    } catch (_) {
      await camera.close();
      if (await _isBlockedByWindows()) throw const CameraBlockedException();
      rethrow;
    }
  }

  set detectFaces(bool value) {
    _detectFaces = value;
    if (!value) _tracker.clear();
    _commands?.send(value);
  }

  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    if (_isolate != null) {
      _commands?.send(_stop);
      try {
        await _exited.future.timeout(_closeTimeout);
      } on TimeoutException {
        debugPrint('Camera isolate did not stop in time');
        _isolate?.kill(priority: Isolate.immediate);
      }
    }
    _messages.close();
    final last = _frame.value;
    _frame.value = null;
    last?.image.dispose();
  }

  void _onMessage(Object? message) {
    switch (message) {
      case SendPort commands:
        _commands = commands;
        commands.send(_closing == null ? _detectFaces : _stop);
      case _FrameMessage frame:
        unawaited(_show(frame));
      case null: // The isolate has ended and released the camera.
        if (!_exited.isCompleted) _exited.complete();
        _fail('The camera isolate ended');
      default: // An error text, or the [error, stack] of an uncaught error.
        _fail(message);
    }
  }

  void _fail(Object? reason) {
    if (_closing != null) return;
    if (!_firstFrame.isCompleted) {
      _firstFrame.completeError(StateError('$reason'));
    } else {
      debugPrint('Camera stopped: $reason');
      _onStopped(this);
    }
  }

  Future<void> _show(_FrameMessage message) async {
    try {
      final image = await _toImage(message);
      if (_closing != null) {
        image.dispose();
        return;
      }
      final faces = _detectFaces
          ? _tracker.update(
              FaceShape.listFrom(message.faces, message.faceScale),
              _clock.elapsed,
            )
          : const <FaceShape>[];
      final old = _frame.value;
      _frame.value = CameraFrame(image, faces);
      old?.image.dispose();
      if (!_firstFrame.isCompleted) _firstFrame.complete();
      _commands?.send(_ready);
    } catch (e) {
      _fail(e);
    }
  }

  static Future<ui.Image> _toImage(_FrameMessage message) async {
    final pixels = message.pixels.materialize().asUint8List();
    final buffer = await ui.ImmutableBuffer.fromUint8List(pixels);
    final descriptor = ui.ImageDescriptor.raw(
      buffer,
      width: message.width,
      height: message.height,
      pixelFormat: ui.PixelFormat.rgba8888,
    );
    final codec = await descriptor.instantiateCodec();
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
      descriptor.dispose();
      buffer.dispose();
    }
  }

  /// OpenCV only reports that a camera did not open, not why, so look at the
  /// switches on the Windows camera privacy page.
  static Future<bool> _isBlockedByWindows() async {
    const key =
        r'Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager'
        r'\ConsentStore\webcam';
    try {
      for (final path in [
        'HKLM\\$key',
        'HKCU\\$key',
        'HKCU\\$key\\NonPackaged',
      ]) {
        final result = await Process.run('reg', ['query', path, '/v', 'Value']);
        if ('${result.stdout}'.contains('Deny')) return true;
      }
    } catch (e) {
      debugPrint('Privacy settings check failed: $e');
    }
    return false;
  }
}

// ---- Camera isolate ----

const _stop = 'stop';
const _ready = 'ready';

class _WorkerArgs {
  const _WorkerArgs(this.source, this.model, this.detectFaces, this.output);

  final Object source;
  final Uint8List model;
  final bool detectFaces;
  final SendPort output;
}

class _FrameMessage {
  const _FrameMessage(
    this.pixels,
    this.width,
    this.height,
    this.faces,
    this.faceScale,
  );

  final TransferableTypedData pixels;
  final int width;
  final int height;

  /// YuNet rows, measured on the small image.
  final Float32List faces;

  /// Turns positions on the small image into positions on the full image.
  final double faceScale;
}

/// Faces are searched on an image of this width; the frame itself stays full
/// size.
const _detectWidth = 320;

/// About one second without a picture means that the camera is gone.
const _maxFailedReads = 30;

Future<void> _readCamera(_WorkerArgs args) async {
  var running = true;
  var detectFaces = args.detectFaces;
  var screenReady = true;
  final commands = ReceivePort();
  commands.listen((command) {
    if (command is bool) detectFaces = command;
    if (command == _ready) screenReady = true;
    if (command == _stop) running = false;
  });
  args.output.send(commands.sendPort);

  final frame = cv.Mat.empty();
  final mirrored = cv.Mat.empty();
  final small = cv.Mat.empty();
  final rgba = cv.Mat.empty();
  cv.VideoCapture? capture;
  cv.FaceDetectorYN? detector;
  var inputSize = (0, 0);
  try {
    final source = args.source;
    capture = source is int
        ? cv.VideoCapture.fromDevice(source, apiPreference: cv.CAP_MSMF)
        : cv.VideoCapture.fromFile('$source', apiPreference: cv.CAP_MSMF);
    if (!capture.isOpened) throw StateError('The camera did not open');
    if (source is int) {
      capture
        ..set(cv.CAP_PROP_FRAME_WIDTH, 1280)
        ..set(cv.CAP_PROP_FRAME_HEIGHT, 720)
        ..set(cv.CAP_PROP_FPS, 30);
    }

    var failedReads = 0;
    while (running) {
      final (ok, _) = capture.read(m: frame);
      if (!ok || frame.isEmpty) {
        if (++failedReads >= _maxFailedReads) {
          throw StateError('The camera sends no pictures');
        }
        await Future<void>.delayed(const Duration(milliseconds: 30));
        continue;
      }
      failedReads = 0;

      // Lets commands that arrived while waiting for the camera in. Without
      // this the screen looks busy and every second frame is skipped.
      await Future<void>.delayed(Duration.zero);

      // Always read, so the picture is never old, but only send a frame when
      // the screen has finished with the last one.
      if (screenReady) {
        screenReady = false;
        cv.flip(frame, 1, dst: mirrored);
        final width = mirrored.cols;
        final height = mirrored.rows;
        final scale = width / _detectWidth;

        var faces = Float32List(0);
        if (detectFaces) {
          final size = (_detectWidth, (height / scale).round());
          cv.resize(mirrored, size, dst: small, interpolation: cv.INTER_AREA);
          final yunet = detector ??= cv.FaceDetectorYN.fromBuffer(
            'onnx',
            args.model,
            Uint8List(0),
            size,
            scoreThreshold: 0.75,
          );
          if (size != inputSize) yunet.setInputSize(inputSize = size);
          final result = yunet.detect(small);
          if (result.rows > 0) {
            faces = Float32List.fromList(Float32List.sublistView(result.data));
          }
          result.dispose();
        }

        cv.cvtColor(mirrored, cv.COLOR_BGR2RGBA, dst: rgba);
        final pixels = TransferableTypedData.fromList([rgba.data]);
        args.output.send(_FrameMessage(pixels, width, height, faces, scale));
      }
    }
  } catch (e) {
    args.output.send('$e');
  } finally {
    capture?.release();
    capture?.dispose();
    detector?.dispose();
    for (final mat in [frame, mirrored, small, rgba]) {
      mat.dispose();
    }
    commands.close();
  }
}
