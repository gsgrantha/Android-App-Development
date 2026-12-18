import 'dart:convert';

import 'package:chatbook/services.dart';
import 'package:chatbook/utils.dart';
import 'package:chatbook/widgets.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

const List<Color> kStoryColors = [
  Color(0xFF5B4BDB),
  Color(0xFFE11D48),
  Color(0xFF0EA5E9),
  Color(0xFF16A34A),
  Color(0xFFF59E0B),
  Color(0xFF111827),
];

const List<String> kStoryReactions = ['❤️', '😂', '😮', '😢', '👏', '🔥'];

int _storyTs(Map<String, dynamic> d) => (d['ts'] as num?)?.toInt() ?? 0;

// ================================================================ Stories tab

class StoriesView extends StatefulWidget {
  final Map<String, Map<String, dynamic>> users;
  final String myUid;

  const StoriesView({required this.users, required this.myUid, super.key});

  @override
  State<StoriesView> createState() => _StoriesViewState();
}

class _StoriesViewState extends State<StoriesView> {
  late final Stream<QuerySnapshot<Map<String, dynamic>>> stream;

  @override
  void initState() {
    super.initState();
    stream = FirebaseFirestore.instance
        .collection('stories')
        .where('expiresAt', isGreaterThan: DateTime.now().millisecondsSinceEpoch)
        .snapshots();
  }

  void openCreate() {
    Navigator.push(context, MaterialPageRoute(builder: (context) {
      return CreateStoryPage(users: widget.users, myUid: widget.myUid);
    }));
  }

  void openViewer(String ownerUid, List<MsgDoc> stories) {
    Navigator.push(context, MaterialPageRoute(builder: (context) {
      return StoryViewerPage(
        stories: stories,
        ownerUid: ownerUid,
        myUid: widget.myUid,
        users: widget.users,
      );
    }));
  }

  Widget ring({required Widget child, required bool unviewed}) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: unviewed ? kGradient : null,
        border: unviewed ? null : Border.all(color: Colors.grey, width: 2),
      ),
      child: Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: solidSurface(context),
        ),
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final users = widget.users;
    final String me = widget.myUid;
    final myContacts = ((users[me]?['contacts'] as List?) ?? const [])
        .map((e) => e.toString())
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 8, 8),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Stories',
                  style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
                ),
              ),
              IconButton(
                tooltip: 'Add story',
                icon: const Icon(Icons.add_circle_outline),
                onPressed: openCreate,
              ),
            ],
          ),
        ),
        Expanded(
          child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: stream,
            builder: (context, snap) {
              if (snap.hasError) {
                return Center(child: Text('Something went wrong:\n${snap.error}'));
              }
              if (!snap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }

              final int now = DateTime.now().millisecondsSinceEpoch;
              final Map<String, List<MsgDoc>> byUser = {};
              for (final d in snap.data!.docs) {
                final data = d.data();
                final int expires = (data['expiresAt'] as num?)?.toInt() ?? 0;
                if (expires <= now) continue;
                final String uid = (data['uid'] as String?) ?? '';
                if (uid != me) {
                  if (!myContacts.contains(uid)) continue;
                  final hidden = (data['hiddenFrom'] as List?) ?? const [];
                  if (hidden.contains(me)) continue;
                }
                byUser.putIfAbsent(uid, () => []).add(d);
              }
              for (final list in byUser.values) {
                list.sort((a, b) => _storyTs(a.data()).compareTo(_storyTs(b.data())));
              }

              final List<MsgDoc> mine = byUser[me] ?? [];
              final others = byUser.keys.where((u) => u != me).toList();

              bool allViewed(List<MsgDoc> list) =>
                  list.every((d) => (d.data()['viewers'] as Map?)?[me] != null);

              others.sort((a, b) {
                final av = allViewed(byUser[a]!) ? 1 : 0;
                final bv = allViewed(byUser[b]!) ? 1 : 0;
                if (av != bv) return av.compareTo(bv);
                return _storyTs(byUser[b]!.last.data())
                    .compareTo(_storyTs(byUser[a]!.last.data()));
              });

              final myUser = users[me];
              final String myName = myUser != null ? displayNameOf(myUser) : myDisplayName();

              return ListView(
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                    leading: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        mine.isEmpty
                            ? UserAvatar(
                                name: myName,
                                photo: myUser?['photo'] as String?,
                                radius: 28,
                              )
                            : ring(
                                unviewed: true,
                                child: UserAvatar(
                                  name: myName,
                                  photo: myUser?['photo'] as String?,
                                  radius: 24,
                                ),
                              ),
                        if (mine.isEmpty)
                          const Positioned(
                            right: -2,
                            bottom: -2,
                            child: CircleAvatar(
                              radius: 11,
                              backgroundColor: kPrimary,
                              child: Icon(Icons.add, size: 16, color: Colors.white),
                            ),
                          ),
                      ],
                    ),
                    title: const Text(
                      'My story',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      mine.isEmpty
                          ? 'Tap to share a moment'
                          : '${mine.length} ${mine.length == 1 ? 'story' : 'stories'} · ${formatChatListTime(_storyTs(mine.last.data()))}',
                      style: TextStyle(color: subtleColor(context)),
                    ),
                    trailing: mine.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.add_circle_outline),
                            onPressed: openCreate,
                          ),
                    onTap: () => mine.isEmpty ? openCreate() : openViewer(me, mine),
                  ),
                  const Divider(height: 24),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                    child: Text(
                      'Recent updates',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: subtleColor(context),
                      ),
                    ),
                  ),
                  if (others.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        children: [
                          Icon(Icons.auto_stories_outlined,
                              size: 56, color: subtleColor(context)),
                          const SizedBox(height: 12),
                          Text(
                            "No updates from your contacts yet.\nStories disappear after 24 hours.",
                            textAlign: TextAlign.center,
                            style: TextStyle(color: subtleColor(context)),
                          ),
                        ],
                      ),
                    ),
                  ...others.map((uid) {
                    final list = byUser[uid]!;
                    final user = users[uid];
                    final String name = displayNameOf(user);
                    return ListTile(
                      contentPadding:
                          const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                      leading: ring(
                        unviewed: !allViewed(list),
                        child: UserAvatar(
                          name: name,
                          photo: visiblePhoto(user),
                          radius: 24,
                        ),
                      ),
                      title: Text(
                        name,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        formatChatListTime(_storyTs(list.last.data())),
                        style: TextStyle(color: subtleColor(context)),
                      ),
                      onTap: () => openViewer(uid, list),
                    );
                  }),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

// ================================================================ Create story

class CreateStoryPage extends StatefulWidget {
  final Map<String, Map<String, dynamic>> users;
  final String myUid;

  const CreateStoryPage({required this.users, required this.myUid, super.key});

  @override
  State<CreateStoryPage> createState() => _CreateStoryPageState();
}

class _CreateStoryPageState extends State<CreateStoryPage> {
  final TextEditingController textController = TextEditingController();
  final TextEditingController captionController = TextEditingController();
  bool photoMode = false;
  int colorIndex = 0;
  String image = '';
  final Set<String> hiddenFrom = {};
  bool posting = false;

  @override
  void dispose() {
    textController.dispose();
    captionController.dispose();
    super.dispose();
  }

  Future<void> pickPhoto(ImageSource source) async {
    try {
      final XFile? file = await ImagePicker().pickImage(
        source: source,
        maxWidth: 900,
        maxHeight: 1400,
        imageQuality: 60,
      );
      if (file == null) return;
      final String encoded = base64Encode(await file.readAsBytes());
      if (encoded.length > 900000) {
        if (mounted) showSnack(context, 'This photo is too large');
        return;
      }
      if (!mounted) return;
      setState(() {
        image = encoded;
        photoMode = true;
      });
    } catch (error) {
      if (mounted) showSnack(context, error.toString());
    }
  }

  Future<void> chooseHidden() async {
    final contacts = ((widget.users[widget.myUid]?['contacts'] as List?) ?? const [])
        .map((e) => e.toString())
        .where((id) => widget.users[id] != null)
        .toList();
    if (contacts.isEmpty) {
      showSnack(context, 'You have no contacts yet');
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text('Hide story from'),
              content: SizedBox(
                width: double.maxFinite,
                child: ListView(
                  shrinkWrap: true,
                  children: contacts.map((id) {
                    return CheckboxListTile(
                      value: hiddenFrom.contains(id),
                      title: Text(displayNameOf(widget.users[id])),
                      onChanged: (checked) {
                        setDialogState(() {
                          if (checked == true) {
                            hiddenFrom.add(id);
                          } else {
                            hiddenFrom.remove(id);
                          }
                        });
                      },
                    );
                  }).toList(),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Done'),
                ),
              ],
            );
          },
        );
      },
    );
    if (mounted) setState(() {});
  }

  Future<void> post() async {
    final String text = textController.text.trim();
    if (photoMode && image.isEmpty) {
      showSnack(context, 'Choose a photo first');
      return;
    }
    if (!photoMode && text.isEmpty) {
      showSnack(context, 'Write something for your story');
      return;
    }
    setState(() => posting = true);
    try {
      final int now = DateTime.now().millisecondsSinceEpoch;
      await FirebaseFirestore.instance.collection('stories').add({
        'uid': widget.myUid,
        'type': photoMode ? 'image' : 'text',
        'text': photoMode ? '' : text,
        'caption': photoMode ? captionController.text.trim() : '',
        'bg': kStoryColors[colorIndex].toARGB32(),
        'image': photoMode ? image : '',
        'ts': now,
        'expiresAt': now + 24 * 3600 * 1000,
        'viewers': <String, dynamic>{},
        'reactions': <String, dynamic>{},
        'hiddenFrom': hiddenFrom.toList(),
      });
      if (!mounted) return;
      showSnack(context, 'Story posted for 24 hours');
      Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      setState(() => posting = false);
      showSnack(context, error.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final Color bg = photoMode ? Colors.black : kStoryColors[colorIndex];
    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        child: Column(
          children: [
            Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.close, color: Colors.white),
                  onPressed: () => Navigator.pop(context),
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Text story',
                  icon: Icon(Icons.text_fields,
                      color: photoMode ? Colors.white54 : Colors.white),
                  onPressed: () => setState(() => photoMode = false),
                ),
                IconButton(
                  tooltip: 'Photo story',
                  icon: Icon(Icons.photo,
                      color: photoMode ? Colors.white : Colors.white54),
                  onPressed: () => pickPhoto(ImageSource.gallery),
                ),
                IconButton(
                  tooltip: 'Camera',
                  icon: const Icon(Icons.photo_camera, color: Colors.white),
                  onPressed: () => pickPhoto(ImageSource.camera),
                ),
                IconButton(
                  tooltip: 'Hide from...',
                  icon: Badge(
                    isLabelVisible: hiddenFrom.isNotEmpty,
                    label: Text('${hiddenFrom.length}'),
                    child: const Icon(Icons.visibility_off_outlined, color: Colors.white),
                  ),
                  onPressed: chooseHidden,
                ),
              ],
            ),
            Expanded(
              child: photoMode
                  ? Column(
                      children: [
                        Expanded(
                          child: image.isEmpty
                              ? const SizedBox.shrink()
                              : Base64Image(data: image, fit: BoxFit.contain),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: TextField(
                            controller: captionController,
                            style: const TextStyle(color: Colors.white),
                            cursorColor: Colors.white,
                            decoration: const InputDecoration(
                              hintText: 'Add a caption...',
                              hintStyle: TextStyle(color: Colors.white54),
                              fillColor: Color(0x33FFFFFF),
                            ),
                          ),
                        ),
                      ],
                    )
                  : Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: TextField(
                          controller: textController,
                          autofocus: true,
                          maxLines: null,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 30,
                            fontWeight: FontWeight.w700,
                          ),
                          cursorColor: Colors.white,
                          decoration: const InputDecoration(
                            hintText: 'Type a status',
                            hintStyle: TextStyle(color: Colors.white54),
                            filled: false,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                          ),
                        ),
                      ),
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Row(
                children: [
                  if (!photoMode)
                    Expanded(
                      child: SizedBox(
                        height: 36,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: kStoryColors.length,
                          separatorBuilder: (context, index) => const SizedBox(width: 10),
                          itemBuilder: (context, index) {
                            return GestureDetector(
                              onTap: () => setState(() => colorIndex = index),
                              child: Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  color: kStoryColors[index],
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: index == colorIndex
                                        ? Colors.white
                                        : Colors.white38,
                                    width: index == colorIndex ? 3 : 1,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    )
                  else
                    const Spacer(),
                  const SizedBox(width: 12),
                  GradientCircleButton(
                    icon: Icons.send_rounded,
                    onPressed: posting ? null : post,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ================================================================ Story viewer

class StoryViewerPage extends StatefulWidget {
  final List<MsgDoc> stories;
  final String ownerUid;
  final String myUid;
  final Map<String, Map<String, dynamic>> users;

  const StoryViewerPage({
    required this.stories,
    required this.ownerUid,
    required this.myUid,
    required this.users,
    super.key,
  });

  @override
  State<StoryViewerPage> createState() => _StoryViewerPageState();
}

class _StoryViewerPageState extends State<StoryViewerPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController controller;
  final TextEditingController replyController = TextEditingController();
  final FocusNode replyFocus = FocusNode();
  int index = 0;

  bool get isMine => widget.ownerUid == widget.myUid;
  MsgDoc get current => widget.stories[index];

  @override
  void initState() {
    super.initState();
    controller = AnimationController(vsync: this, duration: const Duration(seconds: 5));
    controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) next();
    });
    replyFocus.addListener(() {
      if (replyFocus.hasFocus) {
        controller.stop();
      } else if (mounted) {
        controller.forward();
      }
    });
    controller.forward();
    markViewed();
  }

  @override
  void dispose() {
    controller.dispose();
    replyController.dispose();
    replyFocus.dispose();
    super.dispose();
  }

  void markViewed() {
    if (isMine) return;
    final viewers = current.data()['viewers'] as Map?;
    if (viewers?[widget.myUid] != null) return;
    current.reference.update({
      'viewers.${widget.myUid}': DateTime.now().millisecondsSinceEpoch,
    }).catchError((_) {});
  }

  void next() {
    if (!mounted) return;
    if (index < widget.stories.length - 1) {
      setState(() => index++);
      controller.forward(from: 0);
      markViewed();
    } else {
      Navigator.pop(context);
    }
  }

  void previous() {
    if (index > 0) {
      setState(() => index--);
      controller.forward(from: 0);
    } else {
      controller.forward(from: 0);
    }
  }

  Future<void> sendToOwner(String text, String preview) async {
    try {
      final String chatId = chatIdFor(widget.myUid, widget.ownerUid);
      await postMessage(
        chatId: chatId,
        isGroup: false,
        participants: [widget.myUid, widget.ownerUid],
        content: {
          'text': text,
          'replyTo': {
            'id': current.id,
            'name': 'Story',
            'text': preview,
            'type': 'story',
          },
        },
        preview: text,
      );
      if (mounted) showSnack(context, 'Sent');
    } catch (error) {
      if (mounted) showSnack(context, error.toString());
    }
  }

  String storyPreview(Map<String, dynamic> data) {
    if (data['type'] == 'image') {
      final String caption = (data['caption'] as String?) ?? '';
      return caption.isEmpty ? '📷 Photo story' : '📷 $caption';
    }
    return (data['text'] as String?) ?? '';
  }

  Future<void> react(String emoji) async {
    try {
      await current.reference.update({'reactions.${widget.myUid}': emoji});
      await sendToOwner('Reacted $emoji to your story', storyPreview(current.data()));
    } catch (error) {
      if (mounted) showSnack(context, error.toString());
    }
  }

  Future<void> sendReply() async {
    final String text = replyController.text.trim();
    if (text.isEmpty) return;
    replyController.clear();
    replyFocus.unfocus();
    await sendToOwner(text, storyPreview(current.data()));
  }

  Future<void> deleteStory() async {
    try {
      await current.reference.delete();
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) showSnack(context, error.toString());
    }
  }

  void showViewers() {
    controller.stop();
    final data = current.data();
    final viewers = Map<String, dynamic>.from((data['viewers'] as Map?) ?? {});
    final reactions = Map<String, dynamic>.from((data['reactions'] as Map?) ?? {});
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) {
        return SafeArea(
          child: viewers.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(32),
                  child: Text('No views yet', textAlign: TextAlign.center),
                )
              : ListView(
                  shrinkWrap: true,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        'Viewed by ${viewers.length}',
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                      ),
                    ),
                    ...viewers.entries.map((e) {
                      final user = widget.users[e.key];
                      return ListTile(
                        leading: UserAvatar(
                          name: displayNameOf(user),
                          photo: visiblePhoto(user),
                          radius: 20,
                        ),
                        title: Text(displayNameOf(user)),
                        subtitle: Text(formatChatListTime((e.value as num?)?.toInt() ?? 0)),
                        trailing: reactions[e.key] != null
                            ? Text(reactions[e.key].toString(),
                                style: const TextStyle(fontSize: 22))
                            : null,
                      );
                    }),
                  ],
                ),
        );
      },
    ).whenComplete(() {
      if (mounted) controller.forward();
    });
  }

  Widget buildContent(Map<String, dynamic> data) {
    if (data['type'] == 'image') {
      final String caption = (data['caption'] as String?) ?? '';
      return Stack(
        fit: StackFit.expand,
        children: [
          Container(color: Colors.black),
          Base64Image(data: (data['image'] as String?) ?? '', fit: BoxFit.contain),
          if (caption.isNotEmpty)
            Positioned(
              left: 0,
              right: 0,
              bottom: 110,
              child: Container(
                color: Colors.black45,
                padding: const EdgeInsets.all(12),
                child: Text(
                  caption,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 17),
                ),
              ),
            ),
        ],
      );
    }
    final int bg = (data['bg'] as num?)?.toInt() ?? kStoryColors.first.toARGB32();
    return Container(
      color: Color(bg),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(28),
      child: Text(
        (data['text'] as String?) ?? '',
        textAlign: TextAlign.center,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 30,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget buildBottom(Map<String, dynamic> data) {
    if (isMine) {
      final int views = ((data['viewers'] as Map?) ?? const {}).length;
      return Row(
        children: [
          TextButton.icon(
            onPressed: showViewers,
            icon: const Icon(Icons.visibility, color: Colors.white),
            label: Text('$views', style: const TextStyle(color: Colors.white, fontSize: 16)),
          ),
          const Spacer(),
          IconButton(
            icon: const Icon(Icons.delete_outline, color: Colors.white),
            onPressed: deleteStory,
          ),
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: kStoryReactions.map((e) {
            return GestureDetector(
              onTap: () => react(e),
              child: Text(e, style: const TextStyle(fontSize: 28)),
            );
          }).toList(),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: replyController,
                focusNode: replyFocus,
                style: const TextStyle(color: Colors.white),
                cursorColor: Colors.white,
                decoration: const InputDecoration(
                  hintText: 'Reply...',
                  hintStyle: TextStyle(color: Colors.white60),
                  fillColor: Color(0x33FFFFFF),
                ),
              ),
            ),
            const SizedBox(width: 8),
            GradientCircleButton(icon: Icons.send_rounded, onPressed: sendReply, size: 46),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = current.data();
    final owner = widget.users[widget.ownerUid];
    final String name = isMine ? 'My story' : displayNameOf(owner);

    return Scaffold(
      backgroundColor: Colors.black,
      resizeToAvoidBottomInset: false,
      body: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (details) {
                final double width = MediaQuery.of(context).size.width;
                if (replyFocus.hasFocus) {
                  replyFocus.unfocus();
                } else if (details.globalPosition.dx < width / 3) {
                  previous();
                } else {
                  next();
                }
              },
              child: buildContent(data),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                  child: AnimatedBuilder(
                    animation: controller,
                    builder: (context, _) {
                      return Row(
                        children: List.generate(widget.stories.length, (i) {
                          final double value = i < index
                              ? 1
                              : (i == index ? controller.value : 0);
                          return Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 2),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(2),
                                child: LinearProgressIndicator(
                                  value: value,
                                  minHeight: 3,
                                  color: Colors.white,
                                  backgroundColor: Colors.white30,
                                ),
                              ),
                            ),
                          );
                        }),
                      );
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                  child: Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.arrow_back, color: Colors.white),
                        onPressed: () => Navigator.pop(context),
                      ),
                      UserAvatar(
                        name: name,
                        photo: isMine ? (owner?['photo'] as String?) : visiblePhoto(owner),
                        radius: 18,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 16,
                              ),
                            ),
                            Text(
                              formatChatListTime(_storyTs(data)),
                              style: const TextStyle(color: Colors.white70, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    12,
                    0,
                    12,
                    12 + MediaQuery.of(context).viewInsets.bottom,
                  ),
                  child: buildBottom(data),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
