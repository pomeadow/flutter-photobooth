import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../theme/app_palette.dart';

/// One image file of a background, with the aspect ratio it was made for.
class BackgroundVariant {
  /// A bundled image.
  const BackgroundVariant(String this.asset, this.aspectRatio) : file = null;

  /// An image file on disk (a theme pack's `background.png`, step 26).
  const BackgroundVariant.file(String this.file, this.aspectRatio)
    : asset = null;

  /// Asset path, or null for a [file].
  final String? asset;

  /// File path, or null for an [asset].
  final String? file;

  ImageProvider get image =>
      file != null ? FileImage(File(file!)) : AssetImage(asset!);

  /// width ÷ height of the image.
  final double aspectRatio;
}

/// A background available in several aspect ratios. [DesignCanvas] shows the
/// variant whose ratio is closest to the screen's, so each device gets the
/// least-cropped image: 16:9 on monitors / the Windows kiosk, the wider-than-
/// 4:3 original on iPad.
class AppBackground {
  /// [variants] must not be empty.
  const AppBackground(this.variants, {this.showWhole = false});

  final List<BackgroundVariant> variants;

  /// Show the whole picture, from the top of the screen, rather than filling
  /// the screen and cropping what doesn't fit. For artwork in the corners; any
  /// leftover strip shows the plain background colour.
  final bool showWhole;

  /// The variant best matching a screen of [aspectRatio] (width ÷ height).
  BackgroundVariant forAspectRatio(double aspectRatio) {
    var best = variants.first;
    for (final v in variants) {
      if ((v.aspectRatio - aspectRatio).abs() <
          (best.aspectRatio - aspectRatio).abs()) {
        best = v;
      }
    }
    return best;
  }
}

/// Backgrounds available to screens. To add a ratio, export the image,
/// add it under `assets/ui/` and list it here.
class AppBackgrounds {
  AppBackgrounds._();

  static const AppBackground solid = AppBackground([
    BackgroundVariant('assets/ui/background_solid-1920x1080.png', 16 / 9),
    BackgroundVariant('assets/ui/background_solid.png', 5334 / 3264),
  ]);

  static const AppBackground transparent = AppBackground([
    BackgroundVariant('assets/ui/background_transparent-1920x1080.png', 16 / 9),
    BackgroundVariant('assets/ui/background_transparent.png', 5334 / 3264),
  ]);
}

/// Design surface 1920 wide and 1080–1440 high (taller on taller screens:
/// [heightFor]), scaled uniformly to fit any screen.
///
/// Children are laid out in *design pixels*, so sizes look the same on a
/// 1080p kiosk, a laptop, or an iPad; on taller screens the parts that expand
/// get the extra height ([tallness]).
///
/// Layers (bottom → top):
/// 1. Plain [AppPalette.background] fill over the whole screen.
/// 2. Optional [background] image — the variant closest to the screen's
///    aspect ratio — cover-fit over the **whole screen** (not just the
///    canvas), so letterbox bars on non-16:9 screens (e.g. iPad 4:3) show the
///    image instead of empty space. [AppBackground.showWhole] never crops.
/// 3. The [child], centred and scaled to fit (contain) — never cropped.
class DesignCanvas extends StatelessWidget {
  const DesignCanvas({super.key, required this.child, this.background});

  static const double width = 1920;

  /// The canvas height on 16:9 and wider screens, and its minimum.
  static const double height = 1080;
  static const Size size = Size(width, height);

  /// The tallest canvas (a 4:3 screen); taller screens get bands.
  static const double maxHeight = 1440;

  /// Canvas height for a [screen]: 1920 wide at the screen's shape, between
  /// [height] and [maxHeight].
  static double heightFor(Size screen) {
    final ratio = screen.aspectRatio;
    if (!ratio.isFinite || ratio <= 0) return height;
    return (width / ratio).clamp(height, maxHeight);
  }

  /// Canvas height ÷ 1080 around [context]: 1 on 16:9 screens (and outside a
  /// canvas), ~1.24 on a 2388×1668 iPad, 1.33 on 4:3.
  static double tallness(BuildContext context) =>
      (context.dependOnInheritedWidgetOfExactType<_CanvasHeight>()?.height ??
          height) /
      height;

  /// Background, e.g. [AppBackgrounds.solid].
  final AppBackground? background;

  /// Content laid out in a [width]×[height] box.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: AppPalette.of(context).background,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (background case final background?)
            LayoutBuilder(
              builder: (context, constraints) {
                final ratio = constraints.biggest.aspectRatio;
                final variant = background.forAspectRatio(
                  ratio.isFinite && ratio > 0 ? ratio : 16 / 9,
                );
                return Image(
                  // Sources are ~4K; decode smaller to save memory (iPad).
                  image: ResizeImage(variant.image, width: 2560),
                  fit: background.showWhole ? BoxFit.contain : BoxFit.cover,
                  alignment: background.showWhole
                      ? Alignment.topCenter
                      : Alignment.center,
                  filterQuality: FilterQuality.medium,
                );
              },
            ),
          LayoutBuilder(
            builder: (context, constraints) {
              final h = heightFor(constraints.biggest);
              return Center(
                child: FittedBox(
                  fit: BoxFit.contain,
                  child: SizedBox(
                    width: width,
                    height: h,
                    child: _CanvasHeight(height: h, child: child),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// The canvas height, for [DesignCanvas.tallness].
class _CanvasHeight extends InheritedWidget {
  const _CanvasHeight({required this.height, required super.child});

  final double height;

  @override
  bool updateShouldNotify(_CanvasHeight old) => height != old.height;
}
