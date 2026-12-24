import 'dart:ui' show ColorFilter;

/// A colour "look" for the guest's photos (step 27): a 4×5 colour matrix
/// applied while drawing each photo, never to the frame. New — py-photobooth
/// had no filters.
///
/// Matrices are row-major, as [ColorFilter.matrix] takes them: rows R, G, B,
/// A; columns R, G, B, A and an offset in 0–255 units.
class PhotoFilter {
  const PhotoFilter._(
    this.id,
    this.label,
    this.matrix, {
    this.lut,
    this.strength = 1,
    this.grain = 0,
    this.fineGrain = 0,
  });

  /// Stable id (used as a map key and in tests).
  final String id;

  /// What the guest sees on the look tile.
  final String label;

  /// Null = no matrix ([original], or a look with a [lut]).
  final List<double>? matrix;

  /// Asset of a level-12 HaldCLUT (1728×1728 PNG), applied by `LutGrader`
  /// instead of a [matrix]; null for matrix looks.
  final String? lut;

  /// How much of the [lut] is blended in, 0–1.
  final double strength;

  /// Film grain strength, 0–1 (0 = none); drawn by `FilmGrain` over the
  /// photo after the colour matrix.
  final double grain;

  /// Finer grain for a [lut] look, drawn by its shader instead of [grain]:
  /// the typical speck, 0–255 (0 = none).
  final double fineGrain;

  /// The colour filter for a `Paint` or `ColorFiltered`; null without a
  /// [matrix].
  ColorFilter? get colorFilter =>
      matrix == null ? null : ColorFilter.matrix(matrix!);

  static const original = PhotoFilter._('original', 'Original', null);

  /// Fuji Velvia 100 slide film: vivid and contrasty. A colour table (LUT)
  /// from the RawTherapee Film Simulation Collection (CC BY-SA 4.0), blended
  /// with the photo so skin keeps some of its own colour.
  static const velvia = PhotoFilter._(
    'velvia_100',
    'Film (Velvia 100)',
    null,
    lut: 'assets/luts/fuji_velvia_100.png',
    strength: 0.8,
    grain: 0.05,
  );

  /// Kodak T-Max black-and-white film: true blacks, bright faces and very fine
  /// grain; at full strength so no colour is left.
  static const tmax = PhotoFilter._(
    'tmax_3200',
    'Film (Kodak T-Max)',
    null,
    lut: 'assets/luts/kodak_tmax_3200.png',
    fineGrain: 3,
  );

  /// Kodak Kodachrome 64 slide film: deep reds, soft pale skin.
  static const kodachrome = PhotoFilter._(
    'kodachrome_64',
    'Film (Kodachrome)',
    null,
    lut: 'assets/luts/kodak_kodachrome_64.png',
    strength: 0.8,
    grain: 0.05,
  );

  /// Kodak Portra 400 negative film: a portrait film, kind to skin.
  static const portra = PhotoFilter._(
    'portra_400',
    'Film (Portra 400)',
    null,
    lut: 'assets/luts/kodak_portra_400.png',
    strength: 0.8,
    grain: 0.05,
  );

  /// Polaroid PX-680 instant film: soft and faded, with teal shadows.
  static const polaroid = PhotoFilter._(
    'polaroid_px_680',
    'Film (Polaroid)',
    null,
    lut: 'assets/luts/polaroid_px_680.png',
    strength: 0.8,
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

  /// Every built-in look, in the order guests see them: [original]
  /// first, the film looks last.
  static final List<PhotoFilter> presets = [
    original,
    blackAndWhite,
    sepia,
    warm,
    cool,
    velvia,
    kodachrome,
    portra,
    polaroid,
    tmax,
  ];

  /// The preset with [id], or [original] when unknown.
  static PhotoFilter byId(String? id) =>
      presets.firstWhere((f) => f.id == id, orElse: () => original);

  @override
  String toString() => 'PhotoFilter($id)';
}

// --- matrix helpers ---------------------------------------------------------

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
