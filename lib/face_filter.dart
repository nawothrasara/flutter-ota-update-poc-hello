import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

/// Where one face is, in pixels of the (mirrored) camera image.
class FaceShape {
  const FaceShape({
    required this.center,
    required this.size,
    required this.eyeA,
    required this.eyeB,
  });

  /// Values YuNet returns per face: box (4), five points (10) and score (1).
  static const valuesPerFace = 15;

  /// Reads all faces from a YuNet result and scales them to the full image.
  static List<FaceShape> listFrom(Float32List rows, double scale) => [
    for (var i = 0; i + valuesPerFace <= rows.length; i += valuesPerFace)
      FaceShape(
        center:
            Offset(rows[i] + rows[i + 2] / 2, rows[i + 1] + rows[i + 3] / 2) *
            scale,
        size: Size(rows[i + 2], rows[i + 3]) * scale,
        eyeA: Offset(rows[i + 4], rows[i + 5]) * scale,
        eyeB: Offset(rows[i + 6], rows[i + 7]) * scale,
      ),
  ];

  final Offset center;
  final Size size;

  /// The eyes; on an upright head [eyeA] is the left one in the image.
  final Offset eyeA;
  final Offset eyeB;

  FaceShape moveTowards(FaceShape other, double t) => FaceShape(
    center: Offset.lerp(center, other.center, t)!,
    size: Size.lerp(size, other.size, t)!,
    eyeA: Offset.lerp(eyeA, other.eyeA, t)!,
    eyeB: Offset.lerp(eyeB, other.eyeB, t)!,
  );
}

class _Track {
  _Track(this.shape, this.seen);

  FaceShape shape;
  Duration seen;
}

/// Follows faces between frames, so the filter moves smoothly and does not
/// flicker when a face is missed for a moment.
class FaceTracker {
  static const _keepFor = Duration(milliseconds: 250);

  final _tracks = <_Track>[];

  void clear() => _tracks.clear();

  List<FaceShape> update(List<FaceShape> found, Duration now) {
    final left = [...found];
    for (final track in _tracks) {
      FaceShape? nearest;
      var best = double.infinity;
      for (final face in left) {
        final distance = (face.center - track.shape.center).distance;
        if (distance < best && distance < face.size.width * 0.8) {
          best = distance;
          nearest = face;
        }
      }
      if (nearest == null) continue;
      left.remove(nearest);
      // Steady when the face is still, quick when it moves.
      final t = math.min(1.0, 0.35 + 4 * best / nearest.size.width);
      track
        ..shape = track.shape.moveTowards(nearest, t)
        ..seen = now;
    }
    _tracks
      ..removeWhere((track) => now - track.seen > _keepFor)
      ..addAll(left.map((face) => _Track(face, now)));
    return [for (final track in _tracks) track.shape];
  }
}

/// Draws the camera image with its colour effect, then the ears and eyes in
/// their own colours. The preview and the saved photo both use this.
void paintScene(
  Canvas canvas,
  Image image,
  ColorFilter? effect,
  List<FaceShape> faces,
) {
  canvas.drawImage(
    image,
    Offset.zero,
    Paint()
      ..filterQuality = FilterQuality.medium
      ..colorFilter = effect,
  );
  for (final face in faces) {
    _drawCat(canvas, face);
  }
}

const _outline = Color(0xFF3E2723);

void _drawCat(Canvas canvas, FaceShape face) {
  final between = face.eyeB - face.eyeA;
  final middle = face.eyeA + between / 2;
  final width = face.size.width;
  // On a face turned sideways the eyes get close; keep the drawing big.
  final eyeSize = math.max(between.distance, width * 0.36);

  canvas
    ..save()
    ..translate(middle.dx, middle.dy)
    ..rotate(between.direction);
  for (final side in const [-1.0, 1.0]) {
    _drawEar(canvas, side, width, face.size.height);
  }
  for (final side in const [-1.0, 1.0]) {
    _drawEye(canvas, Offset(side * between.distance / 2, 0), eyeSize);
  }
  canvas.restore();
}

void _drawEar(Canvas canvas, double side, double width, double height) {
  Path ear(double scale) {
    final w = width * 0.27 * scale;
    final h = width * 0.66 * scale;
    return Path()
      ..moveTo(-w, 0)
      ..quadraticBezierTo(-w * 0.75, -h * 0.65, 0, -h)
      ..quadraticBezierTo(w * 0.75, -h * 0.65, w, 0)
      ..quadraticBezierTo(0, h * 0.12, -w, 0)
      ..close();
  }

  canvas
    ..save()
    ..translate(side * width * 0.38, -height * 0.46)
    ..rotate(side * 0.3)
    ..drawPath(ear(1), Paint()..color = const Color(0xFFF59331))
    ..drawPath(
      ear(1),
      Paint()
        ..color = _outline
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = width * 0.022,
    )
    ..translate(0, -width * 0.035)
    ..drawPath(ear(0.6), Paint()..color = const Color(0xFFFFB3C1))
    ..restore();
}

void _drawEye(Canvas canvas, Offset center, double size) {
  void circle(Offset offset, double radius, Color color) => canvas.drawCircle(
    center + offset * size,
    radius * size,
    Paint()..color = color,
  );

  final white = Rect.fromCenter(
    center: center,
    width: size * 0.92,
    height: size * 1.06,
  );
  canvas
    ..drawOval(white, Paint()..color = const Color(0xFFFFFFFF))
    ..drawOval(
      white,
      Paint()
        ..color = _outline
        ..style = PaintingStyle.stroke
        ..strokeWidth = size * 0.05,
    );
  circle(const Offset(0, 0.05), 0.31, const Color(0xFF2EAD6B));
  circle(const Offset(0, 0.05), 0.2, const Color(0xFF101010));
  circle(const Offset(-0.1, -0.08), 0.09, const Color(0xFFFFFFFF));
  circle(const Offset(0.1, 0.15), 0.045, const Color(0xFFFFFFFF));
}
