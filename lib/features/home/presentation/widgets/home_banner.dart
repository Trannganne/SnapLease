import 'dart:async';
import 'package:flutter/material.dart';

class HomeBanner extends StatefulWidget {
  const HomeBanner({super.key, this.onExplore});
  final VoidCallback? onExplore;
  static const assets = [
    'assets/images/banner1.jpg',
    'assets/images/banner2.jpg',
    'assets/images/banner3.jpg',
  ];
  @override
  State<HomeBanner> createState() => _HomeBannerState();
}

class _HomeBannerState extends State<HomeBanner> with WidgetsBindingObserver {
  final PageController _controller = PageController();
  Timer? _timer;
  int _page = 0;
  bool _visible = true;
  bool _foreground = true;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = TickerMode.of(context);
    _schedule();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _schedule();
  }

  void _schedule() {
    _timer?.cancel();
    if (!mounted ||
        !_visible ||
        !_foreground ||
        _dragging ||
        MediaQuery.accessibleNavigationOf(context)) {
      return;
    }
    _timer = Timer(
      const Duration(seconds: 3),
      () => _move((_page + 1) % HomeBanner.assets.length),
    );
  }

  void _move(int page) {
    _timer?.cancel();
    if (!mounted || !_controller.hasClients) return;
    if (page == _page) {
      _schedule();
      return;
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.jumpToPage(page);
    } else {
      _controller.animateToPage(
        page,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeInOutCubic,
      );
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              if (notification is ScrollStartNotification &&
                  notification.dragDetails != null) {
                _dragging = true;
                _timer?.cancel();
              } else if (notification is ScrollEndNotification) {
                _dragging = false;
                _schedule();
              }
              return false;
            },
            child: PageView.builder(
              key: const ValueKey('home-banner-carousel'),
              controller: _controller,
              itemCount: HomeBanner.assets.length,
              onPageChanged: (page) {
                setState(() => _page = page);
                _schedule();
              },
              itemBuilder:
                  (context, index) => Semantics(
                    label: 'Banner ${index + 1} trên 3',
                    child: Material(
                      color: Theme.of(context).colorScheme.surface,
                      child: InkWell(
                        onTap: widget.onExplore,
                        child: Image.asset(
                          HomeBanner.assets[index],
                          fit: BoxFit.contain,
                        ),
                      ),
                    ),
                  ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 10),
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: List.generate(
          HomeBanner.assets.length,
          (index) => Semantics(
            selected: index == _page,
            button: true,
            label: 'Chọn banner ${index + 1}',
            child: InkResponse(
              onTap: () => _move(index),
              radius: 16,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
                child: AnimatedContainer(
                  key: ValueKey('banner-dot-$index'),
                  duration: const Duration(milliseconds: 200),
                  width: index == _page ? 22 : 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color:
                        index == _page
                            ? Theme.of(context).colorScheme.primary
                            : Theme.of(context).colorScheme.outline,
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ],
  );
}
