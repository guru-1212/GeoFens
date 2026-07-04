// Generates the GeoFens launcher icon (a white map pin on the app's blue->purple
// brand gradient) and writes it to every mipmap density.
//
// Run:  dart run tool/gen_icon.dart
import 'dart:io';
import 'dart:math' as math;

import 'package:image/image.dart' as img;

// Brand gradient endpoints (from the app's profile header).
const _c1 = [0x29, 0x62, 0xFF]; // #2962FF
const _c2 = [0x7C, 0x4D, 0xFF]; // #7C4DFF

// Master render size; densities are downscaled from this for smooth edges.
const int _master = 1024;

// Output density -> pixel size.
const Map<String, int> _densities = {
  'mdpi': 48,
  'hdpi': 72,
  'xhdpi': 96,
  'xxhdpi': 144,
  'xxxhdpi': 192,
};

double _cross(double ax, double ay, double bx, double by, double cx,
        double cy) =>
    (bx - ax) * (cy - ay) - (by - ay) * (cx - ax);

bool _inTriangle(double px, double py, List<double> a, List<double> b,
    List<double> c) {
  final d1 = _cross(px, py, a[0], a[1], b[0], b[1]);
  final d2 = _cross(px, py, b[0], b[1], c[0], c[1]);
  final d3 = _cross(px, py, c[0], c[1], a[0], a[1]);
  final hasNeg = d1 < 0 || d2 < 0 || d3 < 0;
  final hasPos = d1 > 0 || d2 > 0 || d3 > 0;
  return !(hasNeg && hasPos);
}

void main() {
  final n = _master.toDouble();
  final master = img.Image(width: _master, height: _master, numChannels: 4);

  // Pin geometry (in master space).
  final cx = n / 2;
  final headCy = n * 0.40;
  final headR = n * 0.225;
  final holeR = n * 0.095;
  final tip = <double>[cx, n * 0.84];
  // Base vertices sit on the circle at ~50 deg from bottom for a teardrop.
  final theta = 50 * math.pi / 180;
  final baseL =
      <double>[cx - headR * math.sin(theta), headCy + headR * math.cos(theta)];
  final baseR =
      <double>[cx + headR * math.sin(theta), headCy + headR * math.cos(theta)];

  bool insidePin(double x, double y) {
    final dxh = x - cx, dyh = y - headCy;
    final inHead = dxh * dxh + dyh * dyh <= headR * headR;
    final inBody = _inTriangle(x, y, baseL, baseR, tip);
    final inHole = dxh * dxh + dyh * dyh <= holeR * holeR;
    return (inHead || inBody) && !inHole;
  }

  for (var y = 0; y < _master; y++) {
    for (var x = 0; x < _master; x++) {
      // Diagonal brand gradient background (opaque).
      final t = (x + y) / (2 * n);
      final br = (_c1[0] + (_c2[0] - _c1[0]) * t).round();
      final bg = (_c1[1] + (_c2[1] - _c1[1]) * t).round();
      final bb = (_c1[2] + (_c2[2] - _c1[2]) * t).round();

      // 3x3 supersample of the pin for anti-aliased white coverage.
      var hits = 0;
      for (var sy = 0; sy < 3; sy++) {
        for (var sx = 0; sx < 3; sx++) {
          if (insidePin(x + (sx + 0.5) / 3, y + (sy + 0.5) / 3)) hits++;
        }
      }
      final cov = hits / 9.0;

      final r = (br + (255 - br) * cov).round();
      final g = (bg + (255 - bg) * cov).round();
      final b = (bb + (255 - bb) * cov).round();
      master.setPixelRgba(x, y, r, g, b, 255);
    }
  }

  // Write each density.
  final base = Directory('android/app/src/main/res');
  for (final entry in _densities.entries) {
    final resized = img.copyResize(master,
        width: entry.value,
        height: entry.value,
        interpolation: img.Interpolation.cubic);
    final path = '${base.path}/mipmap-${entry.key}/ic_launcher.png';
    File(path).writeAsBytesSync(img.encodePng(resized));
    stdout.writeln('wrote $path (${entry.value}px)');
  }
  stdout.writeln('done.');
}
