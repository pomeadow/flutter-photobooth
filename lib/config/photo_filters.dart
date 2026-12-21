import 'dart:ui' show ColorFilter;

/// A colour "look" for the guest's photos (step 27): a 4×5 colour matrix
/// applied while drawing each photo, never to the frame. New — py-photobooth
/// had no filters.
///
/// Matrices are row-major, as [ColorFilter.matrix] takes them: rows R, G, B,
/// A; columns R, G, B, A and an offset in 0–255 units.
class PhotoFilter {
  const PhotoFilter._(this.id, this.label, this.matrix, {this.grain = 0});

  /// Stable id (used as a map key and in tests).
  final String id;

  /// What the guest sees on the look tile.
  final String label;

  /// Null = no change ([original]).
  final List<double>? matrix;

  /// Film grain strength, 0–1 (0 = none); drawn by `FilmGrain` over the
  /// photo after the colour matrix.
  final double grain;

  /// The colour filter for a `Paint` or `ColorFiltered`; null for [original].
  ColorFilter? get colorFilter =>
      matrix == null ? null : ColorFilter.matrix(matrix!);

  static const original = PhotoFilter._('original', 'Original', null);

  /// Faded analogue film: lifted blacks, softer contrast, a little less
  /// colour, warm highlights and cool shadows, plus grain (`FilmGrain`; a
  /// matrix can't add it).
  static final film = PhotoFilter._(
    'film',
    'Film',
    _chain([
      _saturation(0.95),
      _contrast(0.9),
      _gainOffset(r: 1.04, b: 0.94, rOff: 8, gOff: 6, bOff: 16),
    ]),
    grain: 0.1,
  );

  // Slide film look
  static final slideFilm = PhotoFilter._(
    'slide_film',
    'Slide Film',
    _chain([
      _saturation(1.35),
      _contrast(1.25),
      _gainOffset(r: 1.0, g: 0.97, b: 1.03, rOff: -4, gOff: -8, bOff: 0),
    ]),
    grain: 0.05,
  );

  static final blackAndWhite = PhotoFilter._(
    'bw',
    'Black & White',
    _chain([_saturation(0), _contrast(1.1)]),
  );

  static final sepia = PhotoFilter._('sepia', 'Sepia', const [
    0.393, 0.769, 0.189, 0, 0, //
    0.349, 0.686, 0.168, 0, 0, //
    0.272, 0.534, 0.131, 0, 0, //
    0, 0, 0, 1, 0,
  ]);

  static final warm = PhotoFilter._(
    'warm',
    'Warm',
    _gainOffset(r: 1.08, b: 0.88, rOff: 8, gOff: 4),
  );

  static final cool = PhotoFilter._(
    'cool',
    'Cool',
    _gainOffset(r: 0.92, b: 1.1, gOff: 2, bOff: 8),
  );

  /// Faded, slightly sepia-toned print.
  static final vintage = PhotoFilter._(
    'vintage',
    'Vintage',
    _chain([
      _mix(sepia.matrix!, 0.45),
      _saturation(0.85),
      _contrast(0.88),
      _gainOffset(rOff: 12, gOff: 8, bOff: 4),
    ]),
  );

  /// Every built-in look, in the order guests see them; [original] first.
  static final List<PhotoFilter> presets = [
    original,
    blackAndWhite,
    film,
    slideFilm,
    sepia,
    warm,
    cool,
    vintage,
  ];

  /// The preset with [id], or [original] when unknown.
  static PhotoFilter byId(String? id) =>
      presets.firstWhere((f) => f.id == id, orElse: () => original);

  @override
  String toString() => 'PhotoFilter($id)';
}

// --- matrix helpers ---------------------------------------------------------

const _identity = <double>[
  1, 0, 0, 0, 0, //
  0, 1, 0, 0, 0, //
  0, 0, 1, 0, 0, //
  0, 0, 0, 1, 0,
];

// Rec. 709 luma, as CSS `saturate()` uses.
const _lr = 0.2126, _lg = 0.7152, _lb = 0.0722;

/// 0 = grey, 1 = unchanged.
List<double> _saturation(double s) => [
  _lr + (1 - _lr) * s, _lg - _lg * s, _lb - _lb * s, 0, 0, //
  _lr - _lr * s, _lg + (1 - _lg) * s, _lb - _lb * s, 0, 0, //
  _lr - _lr * s, _lg - _lg * s, _lb + (1 - _lb) * s, 0, 0, //
  0, 0, 0, 1, 0,
];

/// Contrast around mid-grey: c < 1 lifts blacks and lowers whites.
List<double> _contrast(double c) {
  final o = 128 * (1 - c);
  return [
    c, 0, 0, 0, o, //
    0, c, 0, 0, o, //
    0, 0, c, 0, o, //
    0, 0, 0, 1, 0,
  ];
}

List<double> _gainOffset({
  double r = 1,
  double g = 1,
  double b = 1,
  double rOff = 0,
  double gOff = 0,
  double bOff = 0,
}) => [
  r, 0, 0, 0, rOff, //
  0, g, 0, 0, gOff, //
  0, 0, b, 0, bOff, //
  0, 0, 0, 1, 0,
];

/// [amount] of [m] blended with the identity.
List<double> _mix(List<double> m, double amount) => [
  for (var i = 0; i < 20; i++) _identity[i] * (1 - amount) + m[i] * amount,
];

/// Applies [steps] in order (first step first).
List<double> _chain(List<List<double>> steps) =>
    steps.skip(1).fold(steps.first, (acc, next) => _multiply(next, acc));

/// `a · b` for 4×5 colour matrices (b is applied first).
List<double> _multiply(List<double> a, List<double> b) {
  final out = List<double>.filled(20, 0);
  for (var row = 0; row < 4; row++) {
    for (var col = 0; col < 5; col++) {
      var sum = col == 4 ? a[row * 5 + 4] : 0.0;
      for (var k = 0; k < 4; k++) {
        sum += a[row * 5 + k] * b[k * 5 + col];
      }
      out[row * 5 + col] = sum;
    }
  }
  return out;
}
