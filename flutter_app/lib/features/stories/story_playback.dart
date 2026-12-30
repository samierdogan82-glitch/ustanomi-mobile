import 'stories_models.dart';

/// Where we are in a stories session: which pro, which story. Pure, so the
/// tap/advance rules are unit-tested without widgets.
class StoryPlayback {
  StoryPlayback(this.groups, {int groupIndex = 0, int? storyIndex})
      : assert(groups.isNotEmpty),
        groupIndex = groupIndex.clamp(0, groups.length - 1) {
    this.storyIndex = storyIndex ?? groups[this.groupIndex].firstUnseenIndex;
  }

  final List<StoryGroup> groups;
  int groupIndex;
  late int storyIndex;

  StoryGroup get group => groups[groupIndex];
  StoryItem get story => group.stories[storyIndex];
  bool get isLastStoryOfGroup => storyIndex >= group.stories.length - 1;
  bool get isLastGroup => groupIndex >= groups.length - 1;

  /// Next story, or the next pro's first story. False when the session ends.
  bool next() {
    if (!isLastStoryOfGroup) {
      storyIndex++;
      return true;
    }
    if (isLastGroup) return false;
    groupIndex++;
    storyIndex = 0;
    return true;
  }

  /// Previous story; at the first story of a pro, the previous pro's last.
  /// At the very start it restarts the current story (returns true).
  bool previous() {
    if (storyIndex > 0) {
      storyIndex--;
      return true;
    }
    if (groupIndex == 0) return true;
    groupIndex--;
    storyIndex = group.stories.length - 1;
    return true;
  }

  /// The story [next] would land on, without moving; null at the very end.
  StoryItem? peekNext() {
    if (!isLastStoryOfGroup) return group.stories[storyIndex + 1];
    if (isLastGroup) return null;
    return groups[groupIndex + 1].stories.first;
  }

  /// Jump to another pro (horizontal swipe); starts at their first unseen.
  void jumpToGroup(int index) {
    groupIndex = index.clamp(0, groups.length - 1);
    storyIndex = group.firstUnseenIndex;
  }

  /// Tap zones: left 30 % goes back, the rest goes forward (mirrors RTL-free
  /// convention used by story UIs).
  static bool isBackTap(double dx, double width) => dx < width * 0.3;
}
