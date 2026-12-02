import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

class ReaderPaperMesh {
  const ReaderPaperMesh({
    required this.outline,
    required this.positions,
    required this.uv,
    required this.normals,
    required this.indices,
  });

  final Path outline;
  final Float32List positions;
  final Float32List uv;
  final List<double> normals;
  final Uint16List indices;

  static ReaderPaperMesh quad({
    required double left,
    required double right,
    required double height,
    required double uLeft,
    required double uRight,
    required double normal,
  }) {
    final l = math.min(left, right);
    final r = math.max(left, right);
    final outline = Path()..addRect(Rect.fromLTRB(l, 0, r, height));
    return ReaderPaperMesh(
      outline: outline,
      positions: Float32List.fromList([l, 0, r, 0, r, height, l, height]),
      uv: Float32List.fromList([
        uLeft,
        0,
        uRight,
        0,
        uRight,
        height,
        uLeft,
        height,
      ]),
      normals: [normal, normal, normal, normal],
      indices: Uint16List.fromList([0, 1, 2, 0, 2, 3]),
    );
  }
}

class ReaderPaperGeometry {
  ReaderPaperGeometry._({
    required this.size,
    required this.gap,
    required this.progress,
    required this.touchY,
    required this.lift,
    required this.sheet,
    required this.front,
    required this.frontInk,
    required this.back,
    required this.backInk,
  });

  factory ReaderPaperGeometry({
    required Size size,
    required double gap,
    required double progress,
    required double touchY,
  }) {
    final t = progress.clamp(0.0, 1.0);
    final lift = math.sin(t * math.pi);
    final w = math.max(1.0, size.width);
    final h = math.max(1.0, size.height);
    final angle = t * math.pi;
    final cosA = math.cos(angle);
    final edgeX = w * cosA;
    final normal = (0.35 + 0.65 * cosA.abs()).clamp(0.0, 1.0);

    final frontMesh = edgeX >= 0
        ? ReaderPaperMesh.quad(
            left: 0,
            right: math.max(0.5, edgeX),
            height: h,
            uLeft: 0,
            uRight: w,
            normal: normal,
          )
        : ReaderPaperMesh.quad(
            left: 0,
            right: 0,
            height: h,
            uLeft: 0,
            uRight: 0,
            normal: normal,
          );

    final backMesh = edgeX < 0
        ? ReaderPaperMesh.quad(
            left: math.min(-0.5, edgeX),
            right: 0,
            height: h,
            uLeft: 0,
            uRight: w,
            normal: normal,
          )
        : ReaderPaperMesh.quad(
            left: 0,
            right: 0,
            height: h,
            uLeft: 0,
            uRight: 0,
            normal: normal,
          );

    final sheet = Path()
      ..addRect(
        Rect.fromLTRB(
          math.min(0.0, edgeX),
          0,
          math.max(w, edgeX),
          h,
        ),
      );

    return ReaderPaperGeometry._(
      size: size,
      gap: gap,
      progress: t,
      touchY: touchY,
      lift: lift,
      sheet: sheet,
      front: frontMesh,
      frontInk: frontMesh,
      back: backMesh,
      backInk: backMesh,
    );
  }

  final Size size;
  final double gap;
  final double progress;
  final double touchY;
  final double lift;
  final Path sheet;
  final ReaderPaperMesh front;
  final ReaderPaperMesh frontInk;
  final ReaderPaperMesh back;
  final ReaderPaperMesh backInk;
}
