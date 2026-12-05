import 'package:flutter/material.dart';

/// Displays one child at [currentIndex] while keeping all [children] mounted
/// (preserving scroll positions, nested navigators, and state like
/// [IndexedStack]), animating switches with a subtle directional slide and
/// cross-fade.
///
/// Inactive children remain [Offstage] with [TickerMode] disabled so they do
/// not paint, run animations, receive pointer events, or pollute semantics.
/// When [MediaQuery.disableAnimationsOf] is true, switches snap immediately.
class AnimatedTabContainer extends StatefulWidget {
  final int currentIndex;
  final List<Widget> children;
  final Duration duration;
  final Curve curve;

  /// Horizontal fractional distance each tab travels during a switch.
  final double slideOffset;

  const AnimatedTabContainer({
    super.key,
    required this.currentIndex,
    required this.children,
    this.duration = const Duration(milliseconds: 220),
    this.curve = Curves.easeOutCubic,
    this.slideOffset = 0.035,
  });

  @override
  State<AnimatedTabContainer> createState() => _AnimatedTabContainerState();
}

class _AnimatedTabContainerState extends State<AnimatedTabContainer>
    with SingleTickerProviderStateMixin {
  static const _zeroOffset = AlwaysStoppedAnimation<Offset>(Offset.zero);
  static const _fullOpacity = AlwaysStoppedAnimation<double>(1.0);

  late final AnimationController _controller;
  late CurvedAnimation _curvedAnimation;
  late Animation<Offset> _incomingSlide;
  late Animation<Offset> _outgoingSlide;
  late Animation<double> _incomingOpacity;
  late Animation<double> _outgoingOpacity;

  late int _activeIndex;
  int? _outgoingIndex;
  int _direction = 1;

  @override
  void initState() {
    super.initState();
    _activeIndex = widget.currentIndex;
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
      value: 1.0,
    );
    _controller.addStatusListener(_onAnimationStatus);
    _curvedAnimation = CurvedAnimation(
      parent: _controller,
      curve: widget.curve,
    );
    _rebuildTweens();
  }

  void _rebuildTweens() {
    final dx = _direction * widget.slideOffset;
    _incomingSlide = Tween<Offset>(
      begin: Offset(dx, 0),
      end: Offset.zero,
    ).animate(_curvedAnimation);
    _outgoingSlide = Tween<Offset>(
      begin: Offset.zero,
      end: Offset(-dx, 0),
    ).animate(_curvedAnimation);
    _incomingOpacity = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(_curvedAnimation);
    _outgoingOpacity = Tween<double>(
      begin: 1.0,
      end: 0.0,
    ).animate(_curvedAnimation);
  }

  void _onAnimationStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && _outgoingIndex != null) {
      setState(() => _outgoingIndex = null);
    }
  }

  @override
  void didUpdateWidget(covariant AnimatedTabContainer oldWidget) {
    super.didUpdateWidget(oldWidget);

    var tweensDirty = widget.slideOffset != oldWidget.slideOffset;
    if (widget.duration != oldWidget.duration) {
      _controller.duration = widget.duration;
    }
    if (widget.curve != oldWidget.curve) {
      _curvedAnimation.dispose();
      _curvedAnimation = CurvedAnimation(
        parent: _controller,
        curve: widget.curve,
      );
      tweensDirty = true;
    }

    if (widget.currentIndex != _activeIndex) {
      final disableAnimations = MediaQuery.disableAnimationsOf(context);
      if (disableAnimations) {
        _outgoingIndex = null;
        _activeIndex = widget.currentIndex;
        _controller.value = 1.0;
      } else {
        _direction = widget.currentIndex > _activeIndex ? 1 : -1;
        _outgoingIndex = _activeIndex;
        _activeIndex = widget.currentIndex;
        tweensDirty = true;
        _controller.forward(from: 0.0);
      }
    }

    if (_outgoingIndex != null && _outgoingIndex! >= widget.children.length) {
      _outgoingIndex = null;
    }

    if (tweensDirty) {
      _rebuildTweens();
    }
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_onAnimationStatus);
    _curvedAnimation.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isTransitioning = _outgoingIndex != null && _controller.isAnimating;

    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          for (var i = 0; i < widget.children.length; i++)
            _buildBranch(
              index: i,
              child: widget.children[i],
              isActive: i == _activeIndex,
              isOutgoing: isTransitioning && i == _outgoingIndex,
              isTransitioning: isTransitioning,
            ),
        ],
      ),
    );
  }

  Widget _buildBranch({
    required int index,
    required Widget child,
    required bool isActive,
    required bool isOutgoing,
    required bool isTransitioning,
  }) {
    final isVisible = isActive || isOutgoing;

    final Animation<Offset> slide;
    final Animation<double> opacity;
    if (isTransitioning && isActive) {
      slide = _incomingSlide;
      opacity = _incomingOpacity;
    } else if (isOutgoing) {
      slide = _outgoingSlide;
      opacity = _outgoingOpacity;
    } else {
      slide = _zeroOffset;
      opacity = _fullOpacity;
    }

    return Offstage(
      offstage: !isVisible,
      child: TickerMode(
        enabled: isActive,
        child: IgnorePointer(
          ignoring: !isActive,
          child: ExcludeSemantics(
            excluding: !isActive,
            child: SlideTransition(
              position: slide,
              child: FadeTransition(
                opacity: opacity,
                child: RepaintBoundary(child: child),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
