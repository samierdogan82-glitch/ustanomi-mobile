import 'package:material_ui/material_ui.dart';

import 'poster_image.dart';

/// Full-screen photo post: swipe sideways through its photos; a "2/5" badge
/// and dots show where you are. Vertical swipes still move the feed.
class PhotoCarousel extends StatefulWidget {
  const PhotoCarousel({super.key, required this.photos});
  final List<String> photos;

  @override
  State<PhotoCarousel> createState() => _PhotoCarouselState();
}

class _PhotoCarouselState extends State<PhotoCarousel> {
  final PageController _page = PageController();
  int _index = 0;

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final int n = widget.photos.length;
    return Stack(fit: StackFit.expand, children: <Widget>[
      PageView.builder(
        controller: _page,
        itemCount: n,
        onPageChanged: (int i) => setState(() => _index = i),
        itemBuilder: (BuildContext context, int i) => Semantics(
          image: true,
          label: 'Fotoğraf ${i + 1} / $n',
          child: PosterImage(
            url: widget.photos[i],
            fit: BoxFit.contain,
            fallback: const Center(
                child: Icon(Icons.broken_image_outlined,
                    color: Colors.white38, size: 48)),
          ),
        ),
      ),
      if (n > 1) ...<Widget>[
        Positioned(
          top: 0,
          left: 0,
          child: SafeArea(
            child: Padding(
              // Below the feed's top tabs.
              padding: const EdgeInsets.only(top: 52, left: 12),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  child: Text('${_index + 1}/$n',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w700)),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 8,
          child: IgnorePointer(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                for (int i = 0; i < n; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: i == _index ? 8 : 6,
                    height: i == _index ? 8 : 6,
                    decoration: BoxDecoration(
                      color: i == _index ? Colors.white : Colors.white38,
                      shape: BoxShape.circle,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    ]);
  }
}
