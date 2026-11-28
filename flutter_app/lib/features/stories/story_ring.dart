import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';

/// Avatar with the stories ring: gradient when there is something unseen,
/// thin grey when all seen, none when the pro has no active stories.
class StoryRing extends StatelessWidget {
  const StoryRing({
    super.key,
    required this.child,
    required this.state,
    this.size = 64,
  });

  final Widget child;
  final StoryRingState state;
  final double size;

  @override
  Widget build(BuildContext context) {
    final double ring = state == StoryRingState.none ? 0 : 3;
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(ring),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: state == StoryRingState.unseen
            ? UstanomiTokens.brandGradient
            : null,
        color:
            state == StoryRingState.seen ? UstanomiTokens.borderSubtle : null,
      ),
      child: Container(
        padding: EdgeInsets.all(ring > 0 ? 2.5 : 0),
        decoration: const BoxDecoration(
            shape: BoxShape.circle, color: UstanomiTokens.bgPrimary),
        child: ClipOval(child: child),
      ),
    );
  }
}

enum StoryRingState { none, seen, unseen }
