import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui';

import 'package:audioplayers/audioplayers.dart';
import 'package:chatbook/utils.dart';
import 'package:flutter/material.dart';

final Map<String, Uint8List> _imageCache = {};

Uint8List decodeBase64Cached(String data) {
  return _imageCache.putIfAbsent(data, () => base64Decode(data));
}

/// Profile / group avatar. Online hole chhoto sobuj dot dekhay.
class UserAvatar extends StatelessWidget {
  final String name;
  final String? photo;
  final double radius;
  final bool isGroup;
  final bool showOnline;

  const UserAvatar({
    required this.name,
    this.photo,
    this.radius = 24,
    this.isGroup = false,
    this.showOnline = false,
    super.key,
  });

  Widget buildAvatar() {
    final String? p = photo;
    if (p != null && p.isNotEmpty) {
      try {
        return CircleAvatar(
          radius: radius,
          backgroundColor: Colors.grey.shade300,
          backgroundImage: MemoryImage(decodeBase64Cached(p)),
        );
      } catch (_) {
        // photo kharap hole niche-r avatar dekhabe
      }
    }

    final String trimmed = name.trim();
    final String letter = trimmed.isEmpty ? '?' : trimmed[0].toUpperCase();
    return Container(
      width: radius * 2,
      height: radius * 2,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: isGroup
            ? const LinearGradient(
                colors: [Color(0xFF0EA5E9), Color(0xFF6366F1)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              )
            : kGradient,
      ),
      child: isGroup
          ? Icon(Icons.group, color: Colors.white, size: radius)
          : Text(
              letter,
              style: TextStyle(
                color: Colors.white,
                fontSize: radius * 0.95,
                fontWeight: FontWeight.w700,
              ),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final Widget avatar = buildAvatar();
    if (!showOnline) return avatar;

    final double dot = radius * 0.5 < 10 ? 10 : radius * 0.5;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        avatar,
        Positioned(
          right: 0,
          bottom: 0,
          child: Container(
            width: dot,
            height: dot,
            decoration: BoxDecoration(
              color: kOnline,
              shape: BoxShape.circle,
              border: Border.all(color: solidSurface(context), width: 2),
            ),
          ),
        ),
      ],
    );
  }
}

/// Gradient round button (send, add, etc).
class GradientCircleButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onPressed;
  final double size;

  const GradientCircleButton({
    required this.icon,
    required this.onPressed,
    this.size = 48,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      shape: const CircleBorder(),
      child: Ink(
        width: size,
        height: size,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          gradient: kGradient,
          boxShadow: [
            BoxShadow(
              color: Color(0x405B4BDB),
              blurRadius: 10,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            transitionBuilder: (child, animation) => ScaleTransition(
              scale: animation,
              child: FadeTransition(opacity: animation, child: child),
            ),
            child: Icon(
              icon,
              key: ValueKey<IconData>(icon),
              color: Colors.white,
              size: size * 0.46,
            ),
          ),
        ),
      ),
    );
  }
}

/// Login / Register page-er common layout (logo, title, form).
class AuthScaffold extends StatelessWidget {
  final String title;
  final String subtitle;
  final List<Widget> children;

  const AuthScaffold({
    required this.title,
    required this.subtitle,
    required this.children,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final Color onSurface = Theme.of(context).colorScheme.onSurface;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 0, 0),
                child: IconButton(
                  icon: const Icon(Icons.arrow_back),
                  onPressed: () => Navigator.maybePop(context),
                ),
              ),
            ),
            FadeSlideIn(
              child: GlowingLogo(size: 72),
            ),
            const SizedBox(height: 14),
            FadeSlideIn(
              delayMs: 80,
              child: Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.w800,
                  color: onSurface,
                ),
              ),
            ),
            const SizedBox(height: 6),
            FadeSlideIn(
              delayMs: 140,
              child: Text(
                subtitle,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, color: subtleColor(context)),
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 26, 24, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (int i = 0; i < children.length; i++)
                      FadeSlideIn(delayMs: 200 + i * 55, child: children[i]),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class Base64Image extends StatelessWidget {
  final String data;
  final double? width;
  final BoxFit fit;

  const Base64Image({
    required this.data,
    this.width,
    this.fit = BoxFit.cover,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    try {
      return Image.memory(
        decodeBase64Cached(data),
        width: width,
        fit: fit,
        gaplessPlayback: true,
        errorBuilder: (context, error, stack) =>
            const Icon(Icons.broken_image, size: 48),
      );
    } catch (_) {
      return const Icon(Icons.broken_image, size: 48);
    }
  }
}

class ImageViewerPage extends StatelessWidget {
  final String base64Data;

  const ImageViewerPage({required this.base64Data, super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
      ),
      body: Center(
        child: InteractiveViewer(
          child: Base64Image(data: base64Data, fit: BoxFit.contain),
        ),
      ),
    );
  }
}

/// Voice message player.
class AudioMessage extends StatefulWidget {
  final String audioBase64;
  final int durationSeconds;
  final bool isMe;

  const AudioMessage({
    required this.audioBase64,
    required this.durationSeconds,
    required this.isMe,
    super.key,
  });

  @override
  State<AudioMessage> createState() => _AudioMessageState();
}

class _AudioMessageState extends State<AudioMessage> {
  AudioPlayer? player;
  bool playing = false;
  Duration position = Duration.zero;
  Duration? total;
  final List<StreamSubscription<dynamic>> subs = [];

  @override
  void dispose() {
    for (final s in subs) {
      s.cancel();
    }
    player?.dispose();
    super.dispose();
  }

  AudioPlayer ensurePlayer() {
    final existing = player;
    if (existing != null) return existing;

    final p = AudioPlayer();
    subs.add(p.onPlayerStateChanged.listen((state) {
      if (!mounted) return;
      setState(() {
        playing = state == PlayerState.playing;
      });
    }));
    subs.add(p.onPositionChanged.listen((pos) {
      if (!mounted) return;
      setState(() {
        position = pos;
      });
    }));
    subs.add(p.onDurationChanged.listen((dur) {
      if (!mounted) return;
      setState(() {
        total = dur;
      });
    }));
    subs.add(p.onPlayerComplete.listen((_) {
      if (!mounted) return;
      setState(() {
        playing = false;
        position = Duration.zero;
      });
    }));
    player = p;
    return p;
  }

  Future<void> toggle() async {
    try {
      final p = ensurePlayer();
      if (playing) {
        await p.pause();
      } else if (position > Duration.zero) {
        await p.resume();
      } else {
        await p.play(BytesSource(decodeBase64Cached(widget.audioBase64)));
      }
    } catch (error) {
      if (mounted) showSnack(context, error.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final int totalMs = (total?.inMilliseconds ?? 0) > 0
        ? total!.inMilliseconds
        : widget.durationSeconds * 1000;
    final double progress = totalMs <= 0
        ? 0
        : (position.inMilliseconds / totalMs).clamp(0.0, 1.0).toDouble();
    final int shownSeconds =
        playing || position > Duration.zero ? position.inSeconds : widget.durationSeconds;

    final Color main = widget.isMe ? Colors.white : kPrimary;
    final Color track = widget.isMe ? Colors.white30 : Colors.grey.shade300;

    return SizedBox(
      width: 220,
      child: Row(
        children: [
          IconButton(
            onPressed: toggle,
            icon: Icon(
              playing ? Icons.pause_circle_filled : Icons.play_circle_fill,
              size: 38,
              color: main,
            ),
          ),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 4,
                    color: main,
                    backgroundColor: track,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  formatDuration(shownSeconds),
                  style: TextStyle(
                    fontSize: 12,
                    color: bubbleSubColor(context, widget.isMe),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}


// ================================================================ glass + animation kit

/// App-er pichoner animated aurora: boro glowing orb, floating glow, twinkling dots.
class AuroraBackground extends StatefulWidget {
  final Widget child;

  const AuroraBackground({required this.child, super.key});

  @override
  State<AuroraBackground> createState() => _AuroraBackgroundState();
}

class _AuroraBackgroundState extends State<AuroraBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController controller;

  static const List<List<double>> _stars = [
    [0.10, 0.09, 2.4],
    [0.84, 0.06, 2.0],
    [0.92, 0.17, 3.0],
    [0.18, 0.22, 1.8],
    [0.62, 0.04, 2.2],
    [0.40, 0.14, 1.6],
    [0.76, 0.26, 1.8],
  ];

  @override
  void initState() {
    super.initState();
    controller = AnimationController(vsync: this, duration: const Duration(seconds: 16))
      ..repeat();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool dark = isDark(context);
    final Size size = MediaQuery.of(context).size;
    final double orb = size.width * 1.55;

    final List<Color> orbColors = dark
        ? const [Color(0xFF14083F), Color(0xFF3B1AB8), Color(0xFF7C4DFF), Color(0xFFB9A2FF)]
        : const [Color(0xFFEFE7FF), Color(0xFFD9C8FF), Color(0xFFB79BFF), Color(0xFF9F7BFF)];

    return Stack(
      children: [
        Positioned.fill(child: ColoredBox(color: dark ? kBgDark : kBgLight)),
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: AnimatedBuilder(
                animation: controller,
                builder: (context, _) {
                  final double t = controller.value * 2 * pi;
                  final double dy = sin(t) * 14;
                  final double scale = 1 + sin(t) * 0.025;
                  return Stack(
                    children: [
                      // main orb
                      Positioned(
                        top: -orb * 0.70 + dy,
                        left: (size.width - orb) / 2,
                        width: orb,
                        height: orb,
                        child: Transform.scale(
                          scale: scale,
                          child: Container(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: RadialGradient(
                                center: const Alignment(0, 0.45),
                                radius: 0.62,
                                colors: orbColors,
                                stops: const [0.0, 0.62, 0.9, 1.0],
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: dark
                                      ? const Color(0x777C4DFF)
                                      : const Color(0x559F7BFF),
                                  blurRadius: 90,
                                  spreadRadius: 8,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      // soft bottom glow
                      Positioned(
                        bottom: -size.width * 0.5 + cos(t) * 12,
                        right: -size.width * 0.3,
                        width: size.width * 1.0,
                        height: size.width * 1.0,
                        child: Container(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(
                              colors: [
                                dark ? const Color(0x335B3BFF) : const Color(0x229F7BFF),
                                Colors.transparent,
                              ],
                            ),
                          ),
                        ),
                      ),
                      // twinkling stars
                      if (dark)
                        for (int i = 0; i < _stars.length; i++)
                          Positioned(
                            left: size.width * _stars[i][0],
                            top: size.height * _stars[i][1],
                            child: Opacity(
                              opacity: 0.25 + 0.75 * ((sin(t * 2 + i * 1.7) + 1) / 2),
                              child: Container(
                                width: _stars[i][2],
                                height: _stars[i][2],
                                decoration: const BoxDecoration(
                                  color: Colors.white,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ),
                          ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
        widget.child,
      ],
    );
  }
}

/// Transparent frosted-glass container (blur shoho).
class GlassContainer extends StatelessWidget {
  final Widget child;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final double blur;
  final Color? fill;

  const GlassContainer({
    required this.child,
    this.radius = 24,
    this.padding,
    this.blur = 18,
    this.fill,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: fill ?? glassFill(context),
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: glassBorder(context)),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// Fade + niche theke upore slide animation (list item, form field, card).
class FadeSlideIn extends StatelessWidget {
  final Widget child;
  final int delayMs;
  final int durationMs;
  final double dy;

  const FadeSlideIn({
    required this.child,
    this.delayMs = 0,
    this.durationMs = 420,
    this.dy = 22,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final int total = durationMs + delayMs;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      curve: Curves.easeOutCubic,
      builder: (context, v, child) {
        final double t = ((v * total - delayMs) / durationMs).clamp(0.0, 1.0).toDouble();
        return Opacity(
          opacity: t,
          child: Transform.translate(offset: Offset(0, (1 - t) * dy), child: child),
        );
      },
      child: child,
    );
  }
}

/// Tap korle halka chhoto hoy (press animation).
class Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double scale;

  const Pressable({
    required this.child,
    this.onTap,
    this.onLongPress,
    this.scale = 0.96,
    super.key,
  });

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool down = false;

  void setDown(bool value) {
    if (down != value && mounted) {
      setState(() {
        down = value;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setDown(true),
      onTapUp: (_) => setDown(false),
      onTapCancel: () => setDown(false),
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: AnimatedScale(
        scale: down ? widget.scale : 1,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

/// Design-er moto glowing gradient pill button.
class GradientButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool loading;

  const GradientButton({
    required this.label,
    required this.onPressed,
    this.loading = false,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final bool enabled = onPressed != null && !loading;
    return Pressable(
      onTap: enabled ? onPressed : null,
      child: AnimatedOpacity(
        opacity: enabled ? 1 : 0.55,
        duration: const Duration(milliseconds: 200),
        child: Container(
          height: 56,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            gradient: kGradient,
            borderRadius: BorderRadius.circular(30),
            boxShadow: const [
              BoxShadow(
                color: Color(0x668B5CF6),
                blurRadius: 24,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: loading
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
                )
              : Text(
                  label,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
        ),
      ),
    );
  }
}

/// Filter chip (Top picks / Read & Writing style).
class PillChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const PillChip({
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final bool dark = isDark(context);
    final Color selectedFill = dark ? Colors.white : kPrimary;
    final Color selectedText = dark ? Colors.black : Colors.white;
    return Pressable(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? selectedFill : glassFill(context),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: selected ? selectedFill : glassBorder(context)),
        ),
        child: AnimatedDefaultTextStyle(
          duration: const Duration(milliseconds: 240),
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: selected ? selectedText : Theme.of(context).colorScheme.onSurface,
          ),
          child: Text(label),
        ),
      ),
    );
  }
}

/// Logo jeta halka pulse kore ar glow kore.
class GlowingLogo extends StatefulWidget {
  final double size;

  const GlowingLogo({this.size = 96, super.key});

  @override
  State<GlowingLogo> createState() => _GlowingLogoState();
}

class _GlowingLogoState extends State<GlowingLogo>
    with SingleTickerProviderStateMixin {
  late final AnimationController controller;

  @override
  void initState() {
    super.initState();
    controller = AnimationController(vsync: this, duration: const Duration(seconds: 3))
      ..repeat(reverse: true);
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final double v = Curves.easeInOut.transform(controller.value);
        return Container(
          width: widget.size,
          height: widget.size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: Color.fromRGBO(139, 92, 246, 0.35 + 0.30 * v),
                blurRadius: 28 + 26 * v,
                spreadRadius: 2 + 6 * v,
              ),
            ],
          ),
          child: Transform.scale(
            scale: 1 + 0.04 * v,
            child: Image.asset('assets/images/logo_mark.png'),
          ),
        );
      },
    );
  }
}

/// "Typing..." er bouncing dot-gulo.
class TypingDots extends StatefulWidget {
  const TypingDots({super.key});

  @override
  State<TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<TypingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController controller;

  @override
  void initState() {
    super.initState();
    controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))
      ..repeat();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(3, (i) {
            final double phase = (controller.value * 2 * pi) - i * 0.9;
            final double lift = max(0.0, min(1.0, sin(phase)));
            return Container(
              width: 8,
              height: 8,
              // margin kokhono negative hoy na (negative hole red error box ashe)
              margin: EdgeInsets.fromLTRB(2.5, 5 - lift * 5, 2.5, lift * 5),
              decoration: BoxDecoration(
                color: Color.fromRGBO(167, 139, 250, 0.45 + 0.55 * lift),
                shape: BoxShape.circle,
              ),
            );
          }),
        );
      },
    );
  }
}

/// Bottom navigation: glass bar + majhkhane glowing center button.
class GlassNavBar extends StatelessWidget {
  final int selected; // 0 chats, 1 stories, 2 contacts, 3 settings
  final ValueChanged<int> onSelect;
  final VoidCallback onCenter;
  final int unread;
  final int requests;

  const GlassNavBar({
    required this.selected,
    required this.onSelect,
    required this.onCenter,
    required this.unread,
    required this.requests,
    super.key,
  });

  Widget item(BuildContext context, int index, IconData icon, IconData activeIcon, int badge) {
    final bool active = selected == index;
    final Color onSurface = Theme.of(context).colorScheme.onSurface;
    Widget iconWidget = Icon(
      active ? activeIcon : icon,
      size: 26,
      color: active ? onSurface : subtleColor(context),
    );
    if (badge > 0) {
      iconWidget = Badge(label: Text(badge > 99 ? '99+' : '$badge'), child: iconWidget);
    }
    return Expanded(
      child: Pressable(
        onTap: () => onSelect(index),
        scale: 0.88,
        child: SizedBox(
          height: 62,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedScale(
                scale: active ? 1.14 : 1.0,
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutBack,
                child: iconWidget,
              ),
              const SizedBox(height: 5),
              AnimatedContainer(
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutCubic,
                width: active ? 18 : 0,
                height: 3,
                decoration: BoxDecoration(
                  gradient: kGradient,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
        child: GlassContainer(
          radius: 34,
          blur: 22,
          child: Row(
            children: [
              item(context, 0, Icons.chat_bubble_outline_rounded, Icons.chat_bubble_rounded, unread),
              item(context, 1, Icons.auto_stories_outlined, Icons.auto_stories_rounded, 0),
              _CenterGlowButton(onTap: onCenter),
              item(context, 2, Icons.people_outline_rounded, Icons.people_rounded, requests),
              item(context, 3, Icons.settings_outlined, Icons.settings_rounded, 0),
            ],
          ),
        ),
      ),
    );
  }
}

class _CenterGlowButton extends StatefulWidget {
  final VoidCallback onTap;

  const _CenterGlowButton({required this.onTap});

  @override
  State<_CenterGlowButton> createState() => _CenterGlowButtonState();
}

class _CenterGlowButtonState extends State<_CenterGlowButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController controller;

  @override
  void initState() {
    super.initState();
    controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200))
      ..repeat(reverse: true);
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Pressable(
        onTap: widget.onTap,
        scale: 0.9,
        child: AnimatedBuilder(
          animation: controller,
          builder: (context, _) {
            final double v = Curves.easeInOut.transform(controller.value);
            return Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: kGradient,
                boxShadow: [
                  BoxShadow(
                    color: Color.fromRGBO(139, 92, 246, 0.40 + 0.30 * v),
                    blurRadius: 16 + 14 * v,
                    spreadRadius: 1 + 3 * v,
                  ),
                ],
              ),
              child: const Icon(Icons.add_comment_rounded, color: Colors.white, size: 26),
            );
          },
        ),
      ),
    );
  }
}


// ================================================================ top banner

/// Notun message / request ashle screen-er UPORE slide kore neme ashe.
class TopBanner {
  static OverlayEntry? _entry;

  static void show(
    BuildContext context, {
    required String title,
    required String body,
    required VoidCallback onTap,
  }) {
    _entry?.remove();
    _entry = null;

    final OverlayState? overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    late final OverlayEntry entry;
    void remove() {
      if (_entry == entry) _entry = null;
      if (entry.mounted) entry.remove();
    }

    entry = OverlayEntry(
      builder: (context) => _TopBannerWidget(
        title: title,
        body: body,
        onTap: onTap,
        onDismissed: remove,
      ),
    );
    _entry = entry;
    overlay.insert(entry);
  }
}

class _TopBannerWidget extends StatefulWidget {
  final String title;
  final String body;
  final VoidCallback onTap;
  final VoidCallback onDismissed;

  const _TopBannerWidget({
    required this.title,
    required this.body,
    required this.onTap,
    required this.onDismissed,
  });

  @override
  State<_TopBannerWidget> createState() => _TopBannerWidgetState();
}

class _TopBannerWidgetState extends State<_TopBannerWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController controller;
  late final Animation<Offset> slide;
  Timer? autoClose;
  bool closing = false;

  @override
  void initState() {
    super.initState();
    controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
      reverseDuration: const Duration(milliseconds: 260),
    );
    slide = Tween<Offset>(
      begin: const Offset(0, -1.4),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: controller,
      curve: Curves.easeOutBack,
      reverseCurve: Curves.easeIn,
    ));
    controller.forward();
    autoClose = Timer(const Duration(seconds: 4), close);
  }

  @override
  void dispose() {
    autoClose?.cancel();
    controller.dispose();
    super.dispose();
  }

  Future<void> close() async {
    if (closing || !mounted) return;
    closing = true;
    autoClose?.cancel();
    try {
      await controller.reverse();
    } catch (_) {
      // animation beche gele-o banner soriye felbo
    }
    widget.onDismissed();
  }

  @override
  Widget build(BuildContext context) {
    final bool dark = isDark(context);
    final Color onSurface = Theme.of(context).colorScheme.onSurface;

    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: SlideTransition(
            position: slide,
            child: FadeTransition(
              opacity: controller,
              child: GestureDetector(
                onTap: () {
                  final tap = widget.onTap;
                  close();
                  tap();
                },
                onVerticalDragEnd: (details) {
                  if ((details.primaryVelocity ?? 0) < -150) close();
                },
                child: Material(
                  type: MaterialType.transparency,
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x668B5CF6),
                          blurRadius: 28,
                          offset: Offset(0, 8),
                        ),
                      ],
                    ),
                    child: GlassContainer(
                      radius: 24,
                      blur: 22,
                      fill: dark ? const Color(0xE6170F36) : const Color(0xF2FFFFFF),
                      padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
                      child: Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: kGradient,
                            ),
                            child: const Icon(
                              Icons.chat_bubble_rounded,
                              color: Colors.white,
                              size: 22,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  widget.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w800,
                                    color: onSurface,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  widget.body,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    color: onSurface.withAlpha(200),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          const Text(
                            'Open',
                            style: TextStyle(
                              color: kAccent,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
