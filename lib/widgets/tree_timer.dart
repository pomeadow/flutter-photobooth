import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'badge_label.dart';

/// The camera screen's countdown: the user's pine artwork
/// (`assets/ui/buttons/timer_tree.png`) with the seconds in a red badge on
/// the lower branches. The number pops in on every tick.
///
/// `seconds: null` shows the "Time's up!" pill instead ([BadgeLabel.timer]).
class TreeTimer extends StatelessWidget {
  const TreeTimer({super.key, required this.seconds, this.height = 160});

  static const asset = 'assets/ui/buttons/timer_tree.png';

  /// Width / height of the trimmed artwork (474×720).
  static const aspectRatio = 474 / 720;

  final int? seconds;
  final double height;

  @override
  Widget build(BuildContext context) {
    final seconds = this.seconds;
    if (seconds == null) return BadgeLabel.timer(seconds: null);

    final width = height * aspectRatio;
    final badge = height * 0.42;
    return SizedBox(
      width: width,
      height: height,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: Image.asset(
              asset,
              fit: BoxFit.contain,
              cacheHeight: (height * 2).round(),
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
          Align(
            alignment: const Alignment(0, 0.3),
            child: TweenAnimationBuilder<double>(
              key: ValueKey(seconds),
              tween: Tween(begin: 1.25, end: 1),
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOutBack,
              builder: (_, scale, child) =>
                  Transform.scale(scale: scale, child: child),
              child: Container(
                width: badge,
                height: badge,
                alignment: Alignment.center,
                decoration: const ShapeDecoration(
                  color: AppColors.red,
                  shape: CircleBorder(
                    side: BorderSide(color: AppColors.gold, width: 4),
                  ),
                ),
                child: FittedBox(
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Text('$seconds', style: AppText.counter),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
