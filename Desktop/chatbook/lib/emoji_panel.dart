import 'package:chatbook/utils.dart';
import 'package:flutter/material.dart';

const List<String> kEmojis = [
  '😀', '😃', '😄', '😁', '😆', '😅', '😂', '🤣', '🙂', '😉', '😊', '😇',
  '🥰', '😍', '🤩', '😘', '😋', '😛', '😜', '🤪', '🤗', '🤔', '🤭', '😏',
  '😒', '🙄', '😬', '😌', '😔', '😪', '😴', '😷', '🤒', '🤕', '🥵', '🥶',
  '😎', '🤓', '🧐', '😕', '😟', '🙁', '😮', '😲', '😳', '🥺', '😢', '😭',
  '😱', '😖', '😞', '😤', '😡', '🤬', '💀', '💩', '🤡', '👻', '👽', '🤖',
  '👍', '👎', '👌', '✌️', '🤞', '🤟', '🤘', '👏', '🙌', '🤝', '🙏', '💪',
  '❤️', '🧡', '💛', '💚', '💙', '💜', '🖤', '🤍', '💔', '💕', '💖', '💯',
  '🔥', '✨', '🎉', '🎊', '🎁', '🎂', '🌹', '🌸', '☀️', '🌙', '⭐', '☕',
  '🍕', '🍔', '🍟', '🍿', '🍫', '🍎', '⚽', '🏏', '🎮', '🎵', '📱', '💻',
];

const List<String> kStickers = [
  '😂', '😍', '🥳', '😎', '🤩', '😭', '😡', '🥺', '🤔', '😴', '🙏', '👍',
  '👏', '🔥', '💯', '❤️', '💔', '🎉', '🎂', '🌹', '☕', '🍕', '🤝', '👋',
];

/// Chat-er niche-r emoji / sticker panel.
class EmojiPanel extends StatefulWidget {
  final ValueChanged<String> onEmoji;
  final ValueChanged<String> onSticker;

  const EmojiPanel({required this.onEmoji, required this.onSticker, super.key});

  @override
  State<EmojiPanel> createState() => _EmojiPanelState();
}

class _EmojiPanelState extends State<EmojiPanel> {
  bool stickers = false;

  @override
  Widget build(BuildContext context) {
    final list = stickers ? kStickers : kEmojis;
    return Container(
      height: 280,
      color: solidSurface(context),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: () => setState(() => stickers = false),
                  child: Text(
                    'Emoji',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: stickers ? subtleColor(context) : kPrimary,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: TextButton(
                  onPressed: () => setState(() => stickers = true),
                  child: Text(
                    'Stickers',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: stickers ? kPrimary : subtleColor(context),
                    ),
                  ),
                ),
              ),
            ],
          ),
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.all(8),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: stickers ? 4 : 8,
              ),
              itemCount: list.length,
              itemBuilder: (context, index) {
                final String e = list[index];
                return InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => stickers ? widget.onSticker(e) : widget.onEmoji(e),
                  child: Center(
                    child: Text(e, style: TextStyle(fontSize: stickers ? 40 : 26)),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
