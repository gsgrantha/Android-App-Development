import 'dart:async';

import 'package:chatbook/chat_page.dart';
import 'package:chatbook/group_info_page.dart';
import 'package:chatbook/services.dart';
import 'package:chatbook/utils.dart';
import 'package:chatbook/widgets.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

/// Group-er bhitore Telegram-er moto "Topics" (sub-group) list.
class TopicsPage extends StatefulWidget {
  final String groupId;

  const TopicsPage({required this.groupId, super.key});

  @override
  State<TopicsPage> createState() => _TopicsPageState();
}

class _TopicsPageState extends State<TopicsPage> {
  final String me = FirebaseAuth.instance.currentUser!.uid;
  late final DocumentReference<Map<String, dynamic>> chatRef;

  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? chatSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? topicsSub;

  Map<String, dynamic>? chat;
  List<MsgDoc> topics = [];
  bool loaded = false;
  String? error;

  @override
  void initState() {
    super.initState();
    chatRef = FirebaseFirestore.instance.collection('chats').doc(widget.groupId);
    AppState.openChatId = widget.groupId;

    chatSub = chatRef.snapshots().listen((snap) {
      if (!mounted) return;
      setState(() {
        chat = snap.data();
      });
    }, onError: (_) {});

    topicsSub = chatRef.collection('topics').snapshots().listen((snap) {
      if (!mounted) return;
      setState(() {
        topics = snap.docs;
        loaded = true;
        error = null;
      });
    }, onError: (e) {
      if (!mounted) return;
      setState(() {
        error = e.toString();
        loaded = true;
      });
    });
  }

  @override
  void dispose() {
    if (AppState.openChatId == widget.groupId) AppState.openChatId = null;
    chatSub?.cancel();
    topicsSub?.cancel();
    super.dispose();
  }

  bool get isAdmin {
    final admins = ((chat?['admins'] as List?) ?? const []).map((e) => e.toString());
    return admins.contains(me) || chat?['adminId'] == me;
  }

  bool get notMember {
    final members = ((chat?['participants'] as List?) ?? const []).map((e) => e.toString());
    return chat != null && !members.contains(me);
  }

  int numOf(Map<String, dynamic> data, String key) => (data[key] as num?)?.toInt() ?? 0;

  int unreadOf(Map<String, dynamic> data) =>
      ((data['unread'] as Map?)?[me] as num?)?.toInt() ?? 0;

  Future<void> guard(Future<void> Function() action) async {
    try {
      await action();
    } catch (error) {
      if (mounted) showSnack(context, error.toString());
    }
  }

  void openGeneral() {
    Navigator.push(context, MaterialPageRoute(builder: (context) {
      return ChatPage(groupId: widget.groupId);
    }));
  }

  void openTopic(String topicId) {
    Navigator.push(context, MaterialPageRoute(builder: (context) {
      return ChatPage(groupId: widget.groupId, topicId: topicId);
    }));
  }

  void openInfo() {
    Navigator.push(context, MaterialPageRoute(builder: (context) {
      return GroupInfoPage(groupId: widget.groupId);
    }));
  }

  // ------------------------------------------------------------ create / edit

  Future<void> showTopicDialog({MsgDoc? existing}) async {
    final data = existing?.data();
    final nameController = TextEditingController(text: (data?['name'] as String?) ?? '');
    String emoji = (data?['emoji'] as String?) ?? kTopicEmojis.first;
    int colorIndex = 0;
    if (data?['color'] is num) {
      final int idx = kTopicColors.indexWhere((c) => c.toARGB32() == (data!['color'] as num).toInt());
      if (idx >= 0) colorIndex = idx;
    }

    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Text(existing == null ? 'New topic' : 'Edit topic'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: nameController,
                      autofocus: true,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(hintText: 'Topic name'),
                    ),
                    const SizedBox(height: 16),
                    Text('Icon', style: TextStyle(color: subtleColor(context), fontSize: 13)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: kTopicEmojis.map((e) {
                        final bool selected = e == emoji;
                        return GestureDetector(
                          onTap: () => setDialogState(() => emoji = e),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            width: 42,
                            height: 42,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: selected ? tintColor(context) : Colors.transparent,
                              border: Border.all(
                                color: selected ? kAccent : glassBorder(context),
                                width: selected ? 2 : 1,
                              ),
                            ),
                            child: Text(e, style: const TextStyle(fontSize: 22)),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 16),
                    Text('Colour', style: TextStyle(color: subtleColor(context), fontSize: 13)),
                    const SizedBox(height: 8),
                    Row(
                      children: List.generate(kTopicColors.length, (i) {
                        final bool selected = i == colorIndex;
                        return GestureDetector(
                          onTap: () => setDialogState(() => colorIndex = i),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            margin: const EdgeInsets.only(right: 10),
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              color: kTopicColors[i],
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: selected ? Colors.white : Colors.transparent,
                                width: 3,
                              ),
                            ),
                          ),
                        );
                      }),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('Cancel'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, true),
                  child: Text(existing == null ? 'Create' : 'Save'),
                ),
              ],
            );
          },
        );
      },
    );
    if (ok != true) return;

    final String name = nameController.text.trim();
    if (name.isEmpty) {
      if (mounted) showSnack(context, 'Please enter a topic name');
      return;
    }

    await guard(() async {
      if (existing == null) {
        final int now = DateTime.now().millisecondsSinceEpoch;
        final ref = await chatRef.collection('topics').add({
          'name': name,
          'emoji': emoji,
          'color': kTopicColors[colorIndex].toARGB32(),
          'createdBy': me,
          'createdAt': now,
          'lastMessage': '',
          'lastMessageTime': now,
          'lastSenderName': '',
          'closed': false,
          'isPinned': false,
        });
        await addSystemMessage(ref, '${myDisplayName()} created the topic "$name"');
        if (mounted) openTopic(ref.id);
      } else {
        await existing.reference.update({
          'name': name,
          'emoji': emoji,
          'color': kTopicColors[colorIndex].toARGB32(),
        });
      }
    });
  }

  void showTopicOptions(MsgDoc topic) {
    final data = topic.data();
    final bool canManage = isAdmin || data['createdBy'] == me;
    final bool closed = data['closed'] == true;
    final bool pinned = isTopicPinned(data);
    if (!canManage) return;

    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) {
        void close() => Navigator.pop(sheetContext);
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  '${(data['emoji'] as String?) ?? '💬'}  ${(data['name'] as String?) ?? 'Topic'}',
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: const Text('Edit topic'),
                onTap: () {
                  close();
                  showTopicDialog(existing: topic);
                },
              ),
              if (isAdmin)
                ListTile(
                  leading: Icon(pinned ? Icons.push_pin : Icons.push_pin_outlined),
                  title: Text(pinned ? 'Unpin topic' : 'Pin topic'),
                  onTap: () {
                    close();
                    guard(() async {
                      final Map<String, dynamic> update = {'isPinned': !pinned};
                      // purono bool `pinned` thakle muche dei (message-pin Map-e haat dibo na)
                      if (data['pinned'] is bool) {
                        update['pinned'] = FieldValue.delete();
                      }
                      await topic.reference.update(update);
                    });
                  },
                ),
              ListTile(
                leading: Icon(closed ? Icons.lock_open_outlined : Icons.lock_outline),
                title: Text(closed ? 'Reopen topic' : 'Close topic'),
                onTap: () {
                  close();
                  guard(() async {
                    await topic.reference.update({'closed': !closed});
                    await addSystemMessage(
                      topic.reference,
                      closed
                          ? '${myDisplayName()} reopened the topic'
                          : '${myDisplayName()} closed the topic',
                    );
                  });
                },
              ),
              ListTile(
                leading: const Icon(Icons.delete_outline, color: Colors.red),
                title: const Text('Delete topic', style: TextStyle(color: Colors.red)),
                onTap: () async {
                  close();
                  final bool? ok = await showDialog<bool>(
                    context: context,
                    builder: (dialogContext) {
                      return AlertDialog(
                        title: const Text('Delete topic?'),
                        content: const Text('All messages in this topic will be deleted for everyone.'),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(dialogContext, false),
                            child: const Text('Cancel'),
                          ),
                          TextButton(
                            onPressed: () => Navigator.pop(dialogContext, true),
                            child: const Text('Delete', style: TextStyle(color: Colors.red)),
                          ),
                        ],
                      );
                    },
                  );
                  if (ok == true) {
                    guard(() => deleteTopic(widget.groupId, topic.id));
                  }
                },
              ),
            ],
          ),
        );
      },
    );
  }

  // ------------------------------------------------------------ UI

  Widget row({
    required int index,
    required Widget leading,
    required String title,
    required String subtitle,
    required int time,
    required int unread,
    required VoidCallback onTap,
    VoidCallback? onLongPress,
    List<Widget> titleIcons = const [],
  }) {
    return FadeSlideIn(
      delayMs: (index < 8 ? index : 8) * 45,
      durationMs: 380,
      dy: 18,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Pressable(
          onTap: onTap,
          onLongPress: onLongPress,
          scale: 0.975,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: glassBox(context, radius: 24, highlight: unread > 0),
            child: Row(
              children: [
                leading,
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16.5),
                            ),
                          ),
                          ...titleIcons,
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          color: subtleColor(context),
                          fontWeight: unread > 0 ? FontWeight.w600 : FontWeight.normal,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (time > 0)
                      Text(
                        formatChatListTime(time),
                        style: TextStyle(
                          fontSize: 12,
                          color: unread > 0 ? kAccent : subtleColor(context),
                        ),
                      ),
                    if (unread > 0) ...[
                      const SizedBox(height: 6),
                      Container(
                        constraints: const BoxConstraints(minWidth: 22),
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          gradient: kGradient,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          '$unread',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget topicIcon(String emoji, Color color) {
    return Container(
      width: 52,
      height: 52,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color.withAlpha(60),
        border: Border.all(color: color.withAlpha(150), width: 1.5),
      ),
      child: Text(emoji, style: const TextStyle(fontSize: 24)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final String groupName = (chat?['groupName'] as String?) ?? 'Group';
    final int members = ((chat?['participants'] as List?) ?? const []).length;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: InkWell(
          onTap: openInfo,
          child: Row(
            children: [
              UserAvatar(
                name: groupName,
                photo: chat?['groupPhoto'] as String?,
                radius: 20,
                isGroup: true,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      groupName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                    ),
                    Text(
                      '$members members  ·  Topics',
                      style: TextStyle(fontSize: 12, color: subtleColor(context)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          IconButton(icon: const Icon(Icons.info_outline), onPressed: openInfo),
        ],
      ),
      floatingActionButton: notMember
          ? null
          : FloatingActionButton.extended(
              onPressed: () => showTopicDialog(),
              icon: const Icon(Icons.add),
              label: const Text('New topic'),
            ),
      body: buildList(),
    );
  }

  Widget buildList() {
    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('Something went wrong:\n$error'),
        ),
      );
    }
    if (!loaded || chat == null) {
      return const Center(child: CircularProgressIndicator());
    }

    final sorted = topics.toList();
    sorted.sort((a, b) {
      final int pa = isTopicPinned(a.data()) ? 0 : 1;
      final int pb = isTopicPinned(b.data()) ? 0 : 1;
      if (pa != pb) return pa.compareTo(pb);
      return numOf(b.data(), 'lastMessageTime').compareTo(numOf(a.data(), 'lastMessageTime'));
    });

    int topicUnread = 0;
    for (final t in sorted) {
      topicUnread += unreadOf(t.data());
    }
    final int groupUnread = unreadOf(chat!);
    final int generalUnread = (groupUnread - topicUnread) > 0 ? groupUnread - topicUnread : 0;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
      children: [
        if (notMember)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              'You are no longer a participant of this group',
              textAlign: TextAlign.center,
              style: TextStyle(color: subtleColor(context)),
            ),
          ),
        row(
          index: 0,
          leading: Container(
            width: 52,
            height: 52,
            decoration: const BoxDecoration(shape: BoxShape.circle, gradient: kGradient),
            child: const Icon(Icons.tag, color: Colors.white),
          ),
          title: 'General',
          subtitle: 'Main conversation of the group',
          time: 0,
          unread: generalUnread,
          onTap: openGeneral,
        ),
        if (sorted.isEmpty)
          Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              children: [
                Icon(Icons.forum_outlined, size: 56, color: subtleColor(context)),
                const SizedBox(height: 12),
                const Text(
                  'No topics yet',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Text(
                  'Create a topic to keep conversations organised.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: subtleColor(context)),
                ),
              ],
            ),
          ),
        for (int i = 0; i < sorted.length; i++)
          Builder(builder: (context) {
            final t = sorted[i];
            final data = t.data();
            final bool closed = data['closed'] == true;
            final bool pinned = isTopicPinned(data);
            final int colorValue = numOf(data, 'color');
            final Color color = colorValue == 0 ? kPrimary : Color(colorValue);
            final String last = (data['lastMessage'] as String?) ?? '';
            final String sender = (data['lastSenderName'] as String?) ?? '';
            final String lastSenderId = (data['lastSenderId'] as String?) ?? '';
            String subtitle = last.isEmpty ? 'No messages yet' : last;
            if (last.isNotEmpty && sender.isNotEmpty && lastSenderId != 'system') {
              subtitle = '${lastSenderId == me ? 'You' : sender}: $last';
            }
            return KeyedSubtree(
              key: ValueKey(t.id),
              child: row(
                index: i + 1,
                leading: topicIcon((data['emoji'] as String?) ?? '💬', color),
                title: (data['name'] as String?) ?? 'Topic',
                subtitle: subtitle,
                time: numOf(data, 'lastMessageTime'),
                unread: unreadOf(data),
                onTap: () => openTopic(t.id),
                onLongPress: () => showTopicOptions(t),
                titleIcons: [
                  if (pinned)
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: Icon(Icons.push_pin, size: 13, color: subtleColor(context)),
                    ),
                  if (closed)
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: Icon(Icons.lock, size: 13, color: subtleColor(context)),
                    ),
                ],
              ),
            );
          }),
      ],
    );
  }
}
