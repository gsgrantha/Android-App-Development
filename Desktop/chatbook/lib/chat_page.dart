import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chatbook/emoji_panel.dart';
import 'package:chatbook/forward_sheet.dart';
import 'package:chatbook/group_info_page.dart';
import 'package:chatbook/media_gallery_page.dart';
import 'package:chatbook/services.dart';
import 'package:chatbook/user_profile_page.dart';
import 'package:chatbook/utils.dart';
import 'package:chatbook/widgets.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

/// 1:1 chat-er jonno [otherUid], group chat-er jonno [groupId] din.
/// [otherUid] nijer uid hole eta "Saved messages".
class ChatPage extends StatefulWidget {
  final String? otherUid;
  final String? groupId;
  final String? topicId;

  const ChatPage({this.otherUid, this.groupId, this.topicId, super.key})
      : assert(otherUid != null || groupId != null);

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> with WidgetsBindingObserver {
  final String me = FirebaseAuth.instance.currentUser!.uid;
  late final String chatId;
  late final DocumentReference<Map<String, dynamic>> chatRef;

  /// Topic hole topic-er document, na hole chatRef-i. Message, typing, pinned
  /// ar unread ei ref-e thake.
  late final DocumentReference<Map<String, dynamic>> convRef;
  Map<String, dynamic>? convData;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? convSub;

  bool get isTopic => widget.topicId != null;
  Map<String, dynamic>? get conv => isTopic ? convData : chatData;

  bool get isGroup => widget.groupId != null;
  String get otherUid => widget.otherUid ?? '';
  bool get isSaved => !isGroup && otherUid == me;

  final TextEditingController controller = TextEditingController();
  final FocusNode inputFocus = FocusNode();
  final AudioRecorder recorder = AudioRecorder();

  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? chatSub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? mySub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? otherSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? msgSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? starSub;

  Map<String, dynamic>? chatData;
  Map<String, dynamic>? myData;
  Map<String, dynamic>? otherData;
  final Map<String, Map<String, dynamic>> members = {};
  Set<String> starredIds = {};

  List<MsgDoc> docs = [];
  bool loaded = false;
  String? error;

  Map<String, dynamic>? replyTo;
  MsgDoc? editingDoc;
  bool searching = false;
  String searchText = '';
  bool showEmoji = false;
  List<String> mentionMatches = [];

  Timer? typingTimer;
  Timer? tickTimer;
  bool isTyping = false;
  bool inForeground = true;
  bool markingSeen = false;

  bool recording = false;
  int recordSeconds = 0;
  Timer? recTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    chatId = isGroup ? widget.groupId! : chatIdFor(me, otherUid);
    chatRef = FirebaseFirestore.instance.collection('chats').doc(chatId);
    convRef = isTopic ? chatRef.collection('topics').doc(widget.topicId) : chatRef;
    AppState.openChatId = chatId;

    final users = FirebaseFirestore.instance.collection('users');

    chatSub = chatRef.snapshots().listen((snap) {
      if (!mounted) return;
      setState(() {
        chatData = snap.data();
      });
      if (isGroup) loadMembers();
    }, onError: (_) {});

    if (isTopic) {
      convSub = convRef.snapshots().listen((snap) {
        if (!mounted) return;
        setState(() {
          convData = snap.data();
        });
      }, onError: (_) {});
    }

    mySub = users.doc(me).snapshots().listen((snap) {
      if (!mounted) return;
      updateContactAliases(snap.data());
      setState(() {
        myData = snap.data();
        if (isSaved) otherData = snap.data();
      });
    }, onError: (_) {});

    if (!isGroup && !isSaved) {
      otherSub = users.doc(otherUid).snapshots().listen((snap) {
        if (!mounted) return;
        setState(() {
          otherData = snap.data();
        });
      }, onError: (_) {});
    }

    starSub = users
        .doc(me)
        .collection('starred')
        .where('chatId', isEqualTo: chatId)
        .snapshots()
        .listen((snap) {
      if (!mounted) return;
      setState(() {
        starredIds = snap.docs.map((d) => (d.data()['msgId'] as String?) ?? '').toSet();
      });
    }, onError: (_) {});

    msgSub = convRef
        .collection('messages')
        .orderBy('ts', descending: true)
        .limit(300)
        .snapshots()
        .listen((snap) {
      if (!mounted) return;
      setState(() {
        docs = snap.docs;
        loaded = true;
        error = null;
      });
      markSeen();
      purgeExpired();
    }, onError: (e) {
      if (!mounted) return;
      setState(() {
        error = e.toString();
        loaded = true;
      });
    });

    inputFocus.addListener(() {
      if (inputFocus.hasFocus && showEmoji && mounted) {
        setState(() {
          showEmoji = false;
        });
      }
    });

    // Disappearing message ar online status refresh-er jonno
    tickTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (!mounted) return;
      setState(() {});
      purgeExpired();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (AppState.openChatId == chatId) AppState.openChatId = null;
    chatSub?.cancel();
    convSub?.cancel();
    mySub?.cancel();
    otherSub?.cancel();
    msgSub?.cancel();
    starSub?.cancel();
    typingTimer?.cancel();
    tickTimer?.cancel();
    recTimer?.cancel();
    setTyping(false);
    recorder.dispose();
    controller.dispose();
    inputFocus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    inForeground = state == AppLifecycleState.resumed;
    if (inForeground) markSeen();
  }

  // ------------------------------------------------------------ helpers

  bool get topicClosed => isTopic && convData?['closed'] == true;
  String get topicName => (convData?['name'] as String?) ?? 'Topic';
  String get topicEmoji => (convData?['emoji'] as String?) ?? '💬';
  Color get topicColor {
    final value = (convData?['color'] as num?)?.toInt();
    return value == null ? kPrimary : Color(value);
  }

  List<String> get participants {
    final raw = chatData?['participants'];
    if (raw is List) return raw.map((e) => e.toString()).toList();
    return isGroup ? [me] : [me, otherUid];
  }

  bool get muted => ((chatData?['mutedBy'] as List?) ?? const []).contains(me);

  bool get iBlocked =>
      ((myData?['blocked'] as List?) ?? const []).contains(otherUid);

  bool get blockedMe =>
      ((otherData?['blocked'] as List?) ?? const []).contains(me);

  bool get notMember =>
      isGroup && chatData != null && !participants.contains(me);

  bool get isAdmin {
    final admins = ((chatData?['admins'] as List?) ?? const []).map((e) => e.toString());
    return admins.contains(me) || chatData?['adminId'] == me;
  }

  bool get canPin => !isGroup || isAdmin;

  int get disappearSeconds => (chatData?['disappear'] as num?)?.toInt() ?? 0;

  int get clearedAt =>
      ((conv?['clearedAt'] as Map?)?[me] as num?)?.toInt() ?? 0;

  int get wallpaper => (myData?['wallpaper'] as num?)?.toInt() ?? 0;

  /// Group-er nickname (jodi thake).
  String? nickOf(String uid) {
    final nick = ((chatData?['nicknames'] as Map?)?[uid] as String?)?.trim() ?? '';
    return nick.isEmpty ? null : nick;
  }

  String nameOf(String uid) {
    if (uid == me) return 'You';
    if (isGroup) {
      return nickOf(uid) ?? displayNameOf(members[uid]);
    }
    return displayNameOf(otherData);
  }

  String senderNameOf(Map<String, dynamic> data) {
    final String id = (data['senderId'] as String?) ?? '';
    if (id == me) return 'You';
    if (isGroup) {
      final nick = nickOf(id);
      if (nick != null) return nick;
      if (members[id] != null) return displayNameOf(members[id]);
    }
    final String stored = ((data['senderName'] as String?) ?? '').trim();
    if (stored.isNotEmpty) return stored;
    return nameOf(id);
  }

  bool isHidden(Map<String, dynamic> d, int now) {
    if (((d['deletedFor'] as List?) ?? const []).contains(me)) return true;
    final int ts = (d['ts'] as num?)?.toInt() ?? 0;
    if (ts <= clearedAt) return true;
    final int? expires = (d['expiresAt'] as num?)?.toInt();
    if (expires != null && expires <= now) return true;
    return false;
  }

  /// 0 = sent, 1 = delivered, 2 = seen
  int statusOf(Map<String, dynamic> data) {
    final recipients = participants.where((p) => p != me).toList();
    if (recipients.isEmpty) return 0;

    final seenBy = ((data['seenBy'] as List?) ?? const []).map((e) => e.toString()).toList();
    if (recipients.every(seenBy.contains)) return 2;

    final int ts = (data['ts'] as num?)?.toInt() ?? 0;
    final delivered = chatData?['delivered'] as Map?;
    final bool ok = recipients.every(
      (u) => ((delivered?[u] as num?)?.toInt() ?? 0) >= ts,
    );
    return ok ? 1 : 0;
  }

  Future<void> loadMembers() async {
    final missing = participants.where((id) => !members.containsKey(id)).toList();
    if (missing.isEmpty) return;
    final users = FirebaseFirestore.instance.collection('users');
    for (final id in missing) {
      try {
        final snap = await users.doc(id).get();
        members[id] = snap.data() ?? {};
      } catch (_) {
        // member-er info na pele "User" dekhabe
      }
    }
    if (mounted) setState(() {});
  }

  Future<void> purgeExpired() async {
    final int now = DateTime.now().millisecondsSinceEpoch;
    final expired = docs.where((d) {
      final int? e = (d.data()['expiresAt'] as num?)?.toInt();
      return e != null && e <= now;
    }).toList();
    if (expired.isEmpty) return;
    try {
      final batch = FirebaseFirestore.instance.batch();
      for (final d in expired.take(100)) {
        batch.delete(d.reference);
      }
      await batch.commit();
    } catch (_) {
      // porer bar abar chesta korbe
    }
  }

  // ------------------------------------------------------------ seen / typing

  Future<void> markSeen() async {
    if (!inForeground || markingSeen || !mounted) return;

    final bool receipts = readReceiptsOn(myData);
    final int unreadCount = ((conv?['unread'] as Map?)?[me] as num?)?.toInt() ?? 0;

    final unseen = docs.where((d) {
      final data = d.data();
      if (data['type'] == 'system') return false;
      if (data['senderId'] == me) return false;
      final seenBy = (data['seenBy'] as List?) ?? const [];
      return !seenBy.contains(me);
    }).toList();

    if (receipts) {
      if (unseen.isEmpty && unreadCount == 0) return;
    } else {
      if (unreadCount == 0) return;
    }

    markingSeen = true;
    try {
      final batch = FirebaseFirestore.instance.batch();
      if (receipts) {
        for (final d in unseen) {
          batch.update(d.reference, {
            'seenBy': FieldValue.arrayUnion([me]),
          });
        }
      }
      batch.set(
        convRef,
        {
          'unread': {me: 0},
        },
        SetOptions(merge: true),
      );
      if (isTopic) {
        final int groupUnread =
            ((chatData?['unread'] as Map?)?[me] as num?)?.toInt() ?? 0;
        final int next = groupUnread - unreadCount;
        batch.set(
          chatRef,
          {
            'unread': {me: next < 0 ? 0 : next},
          },
          SetOptions(merge: true),
        );
      }
      await batch.commit();
    } catch (_) {
      // seen update na hole kono somossa nai
    } finally {
      markingSeen = false;
    }
  }

  void setTyping(bool value) {
    if (isSaved || isTyping == value) return;
    isTyping = value;
    convRef.set(
      {
        'typing': {me: value},
      },
      SetOptions(merge: true),
    ).catchError((_) {});
  }

  void updateMentions(String text) {
    if (!isGroup) return;
    final match = RegExp(r'@(\w*)$').firstMatch(text);
    if (match == null) {
      mentionMatches = [];
      return;
    }
    final String q = match.group(1)!.toLowerCase();
    mentionMatches = members.entries
        .where((e) => e.key != me)
        .where((e) {
          final String u = ((e.value['username'] as String?) ?? '').toLowerCase();
          final String n = displayNameOf(e.value).toLowerCase();
          return q.isEmpty || u.startsWith(q) || n.startsWith(q);
        })
        .map((e) => e.key)
        .toList();
  }

  void pickMention(String uid) {
    final data = members[uid];
    final String username = ((data?['username'] as String?) ?? '').trim();
    final String tag = username.isNotEmpty
        ? username
        : displayNameOf(data).replaceAll(' ', '');
    final String text = controller.text;
    final String replaced = text.replaceFirst(RegExp(r'@(\w*)$'), '@$tag ');
    controller.text = replaced;
    controller.selection = TextSelection.collapsed(offset: replaced.length);
    setState(() {
      mentionMatches = [];
    });
  }

  void onTextChanged(String text) {
    updateMentions(text);
    setState(() {});
    typingTimer?.cancel();
    if (text.trim().isEmpty) {
      setTyping(false);
      return;
    }
    setTyping(true);
    typingTimer = Timer(const Duration(seconds: 3), () => setTyping(false));
  }

  void insertEmoji(String emoji) {
    final String text = controller.text;
    final TextSelection sel = controller.selection;
    final int start = sel.start < 0 ? text.length : sel.start;
    final int end = sel.end < 0 ? text.length : sel.end;
    controller.text = text.replaceRange(start, end, emoji);
    controller.selection = TextSelection.collapsed(offset: start + emoji.length);
    onTextChanged(controller.text);
  }

  void toggleEmojiPanel() {
    if (showEmoji) {
      setState(() {
        showEmoji = false;
      });
      inputFocus.requestFocus();
    } else {
      inputFocus.unfocus();
      setState(() {
        showEmoji = true;
      });
    }
  }

  // ------------------------------------------------------------ sending

  Future<void> sendMessage({
    String text = '',
    String type = 'text',
    String image = '',
    String audio = '',
    int duration = 0,
  }) async {
    final String preview = type == 'image'
        ? '📷 Photo'
        : (type == 'audio' ? '🎤 Voice message' : text);

    final Map<String, dynamic> content = {
      'text': text,
      'type': type,
      'image': image,
      'audio': audio,
      'duration': duration,
    };
    final reply = replyTo;
    if (reply != null) {
      content['replyTo'] = reply;
    }

    try {
      await postMessage(
        chatId: chatId,
        isGroup: isGroup,
        participants: isGroup ? participants : [me, otherUid],
        content: content,
        preview: preview,
        disappearSeconds: disappearSeconds,
        topicId: widget.topicId,
        topicName: isTopic ? topicName : '',
      );
      isTyping = false;
      if (mounted && reply != null) {
        setState(() {
          replyTo = null;
        });
      }
    } catch (error) {
      if (mounted) showSnack(context, error.toString());
    }
  }

  Future<void> sendText() async {
    final String text = controller.text.trim();
    if (text.isEmpty) return;

    final edit = editingDoc;
    if (edit != null) {
      controller.clear();
      setState(() {
        editingDoc = null;
        mentionMatches = [];
      });
      await applyEdit(edit, text);
      return;
    }

    controller.clear();
    typingTimer?.cancel();
    setState(() {
      mentionMatches = [];
    });
    await sendMessage(text: text);
  }

  Future<void> applyEdit(MsgDoc doc, String text) async {
    try {
      await doc.reference.update({'text': text, 'edited': true});
      final int ts = (doc.data()['ts'] as num?)?.toInt() ?? 0;
      final int last = (conv?['lastMessageTime'] as num?)?.toInt() ?? -1;
      if (ts == last) {
        await convRef.set({'lastMessage': text}, SetOptions(merge: true));
      }
    } catch (error) {
      if (mounted) showSnack(context, error.toString());
    }
  }

  void startEdit(MsgDoc doc) {
    setState(() {
      editingDoc = doc;
      replyTo = null;
    });
    controller.text = (doc.data()['text'] as String?) ?? '';
    controller.selection = TextSelection.collapsed(offset: controller.text.length);
    inputFocus.requestFocus();
  }

  void cancelEdit() {
    controller.clear();
    setState(() {
      editingDoc = null;
    });
  }

  Future<void> sendSticker(String emoji) async {
    await sendMessage(text: emoji, type: 'sticker');
  }

  Future<void> pickAndSendImage(ImageSource source) async {
    try {
      final XFile? file = await ImagePicker().pickImage(
        source: source,
        maxWidth: 900,
        maxHeight: 900,
        imageQuality: 60,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      final String encoded = base64Encode(bytes);
      if (encoded.length > 900000) {
        if (mounted) showSnack(context, 'This photo is too large');
        return;
      }
      await sendMessage(type: 'image', image: encoded);
    } catch (error) {
      if (mounted) showSnack(context, error.toString());
    }
  }

  // ------------------------------------------------------------ voice

  Future<void> startRecording() async {
    try {
      if (!await recorder.hasPermission()) {
        if (mounted) showSnack(context, 'Microphone permission is needed');
        return;
      }
      final dir = await getTemporaryDirectory();
      final String path =
          '${dir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          bitRate: 32000,
          sampleRate: 16000,
          numChannels: 1,
        ),
        path: path,
      );
      if (!mounted) return;
      setState(() {
        recording = true;
        recordSeconds = 0;
      });
      recTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted) return;
        setState(() {
          recordSeconds++;
        });
        if (recordSeconds >= 60) finishRecording(send: true);
      });
    } catch (error) {
      if (mounted) showSnack(context, error.toString());
    }
  }

  Future<void> finishRecording({required bool send}) async {
    if (!recording) return;
    recTimer?.cancel();
    final int seconds = recordSeconds;
    if (mounted) {
      setState(() {
        recording = false;
      });
    }
    try {
      final String? path = await recorder.stop();
      if (path == null) return;
      final file = File(path);
      if (send && seconds >= 1) {
        final bytes = await file.readAsBytes();
        final String encoded = base64Encode(bytes);
        if (encoded.length > 900000) {
          if (mounted) showSnack(context, 'Voice message is too long');
        } else {
          await sendMessage(type: 'audio', audio: encoded, duration: seconds);
        }
      }
      if (await file.exists()) await file.delete();
    } catch (error) {
      if (mounted) showSnack(context, error.toString());
    }
  }

  // ------------------------------------------------------------ message actions

  Future<void> guard(Future<void> Function() action) async {
    try {
      await action();
    } catch (error) {
      if (mounted) showSnack(context, error.toString());
    }
  }

  Future<void> react(MsgDoc doc, String emoji) {
    return guard(() async {
      final current = (doc.data()['reactions'] as Map?)?[me];
      await doc.reference.update({
        'reactions.$me': current == emoji ? FieldValue.delete() : emoji,
      });
    });
  }

  Future<void> deleteForEveryone(MsgDoc doc) {
    return guard(() async {
      await doc.reference.update({
        'deleted': true,
        'text': '',
        'image': '',
        'audio': '',
        'reactions': FieldValue.delete(),
      });
    });
  }

  Future<void> deleteForMe(MsgDoc doc) {
    return guard(() async {
      await doc.reference.update({
        'deletedFor': FieldValue.arrayUnion([me]),
      });
    });
  }

  Future<void> toggleStar(MsgDoc doc) {
    return guard(() async {
      final ref = FirebaseFirestore.instance
          .collection('users')
          .doc(me)
          .collection('starred')
          .doc('${chatId}_${doc.id}');
      if (starredIds.contains(doc.id)) {
        await ref.delete();
        return;
      }
      final data = doc.data();
      await ref.set({
        'chatId': chatId,
        'topicId': widget.topicId ?? '',
        'msgId': doc.id,
        'isGroup': isGroup,
        'otherUid': isGroup ? '' : otherUid,
        'senderName': senderNameOf(data),
        'preview': previewOf(data),
        'ts': (data['ts'] as num?)?.toInt() ?? 0,
        'starredAt': DateTime.now().millisecondsSinceEpoch,
      });
    });
  }

  Future<void> pinMessage(MsgDoc doc) {
    return guard(() async {
      final data = doc.data();
      await convRef.set(
        {
          'pinned': {
            'id': doc.id,
            'text': previewOf(data),
            'senderName': senderNameOf(data),
          },
        },
        SetOptions(merge: true),
      );
    });
  }

  Future<void> unpinMessage() {
    return guard(() async {
      await convRef.update({'pinned': FieldValue.delete()});
    });
  }

  void setReply(MsgDoc doc) {
    final data = doc.data();
    setState(() {
      editingDoc = null;
      replyTo = {
        'id': doc.id,
        'name': senderNameOf(data),
        'text': previewOf(data),
        'type': (data['type'] as String?) ?? 'text',
      };
    });
    inputFocus.requestFocus();
  }

  Future<void> reportMessage(MsgDoc doc) async {
    final data = doc.data();
    final bool? ok = await confirm(
      title: 'Report message?',
      message: 'This message will be reported for review.',
      action: 'Report',
    );
    if (ok != true) return;
    await guard(() async {
      await reportToAdmin(
        type: 'message',
        reportedUid: data['senderId'] as String?,
        chatId: chatId,
        messageId: doc.id,
        text: previewOf(data),
      );
      if (mounted) showSnack(context, 'Reported. Thank you.');
    });
  }

  Future<bool?> confirm({
    required String title,
    required String message,
    required String action,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(action, style: const TextStyle(color: Colors.red)),
            ),
          ],
        );
      },
    );
  }

  // ------------------------------------------------------------ chat actions

  Future<void> toggleMute() {
    return guard(() async {
      await chatRef.set(
        {
          'mutedBy': muted
              ? FieldValue.arrayRemove([me])
              : FieldValue.arrayUnion([me]),
        },
        SetOptions(merge: true),
      );
      if (mounted) showSnack(context, muted ? 'Chat unmuted' : 'Chat muted');
    });
  }

  Future<void> toggleBlock() {
    final bool wasBlocked = iBlocked;
    return guard(() async {
      await FirebaseFirestore.instance.collection('users').doc(me).set(
        {
          'blocked': wasBlocked
              ? FieldValue.arrayRemove([otherUid])
              : FieldValue.arrayUnion([otherUid]),
        },
        SetOptions(merge: true),
      );
      if (mounted) {
        showSnack(context, wasBlocked ? 'Contact unblocked' : 'Contact blocked');
      }
    });
  }

  Future<void> reportUser() async {
    final bool? ok = await confirm(
      title: 'Report this user?',
      message: 'The user will be reported for review. You can also block them.',
      action: 'Report',
    );
    if (ok != true) return;
    await guard(() async {
      await reportToAdmin(type: 'user', reportedUid: otherUid);
      if (mounted) showSnack(context, 'Reported. Thank you.');
    });
  }

  Future<void> clearChat() async {
    final bool? ok = await confirm(
      title: 'Clear chat?',
      message: 'All messages will be removed from this chat on your side only.',
      action: 'Clear',
    );
    if (ok != true) return;
    await guard(() async {
      await convRef.set(
        {
          'clearedAt': {me: DateTime.now().millisecondsSinceEpoch},
        },
        SetOptions(merge: true),
      );
    });
  }

  Future<void> chooseDisappearing() async {
    if (isGroup && !isAdmin) {
      showSnack(context, 'Only group admins can change this');
      return;
    }
    const options = [0, 60, 3600, 86400, 604800];
    final int? choice = await showDialog<int>(
      context: context,
      builder: (dialogContext) {
        return SimpleDialog(
          title: const Text('Disappearing messages'),
          children: options.map((seconds) {
            return SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, seconds),
              child: Row(
                children: [
                  Icon(
                    disappearSeconds == seconds
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                    color: kPrimary,
                  ),
                  const SizedBox(width: 12),
                  Text(formatDisappear(seconds), style: const TextStyle(fontSize: 16)),
                ],
              ),
            );
          }).toList(),
        );
      },
    );
    if (choice == null || choice == disappearSeconds) return;
    await guard(() async {
      await chatRef.set({'disappear': choice}, SetOptions(merge: true));
      await addSystemMessage(
        convRef,
        choice == 0
            ? '${myDisplayName()} turned off disappearing messages'
            : '${myDisplayName()} set messages to disappear after ${formatDisappear(choice)}',
      );
    });
  }

  void openMedia() {
    final now = DateTime.now().millisecondsSinceEpoch;
    final images = docs
        .where((d) {
          final data = d.data();
          return data['type'] == 'image' &&
              data['deleted'] != true &&
              !isHidden(data, now);
        })
        .map((d) => (d.data()['image'] as String?) ?? '')
        .where((s) => s.isNotEmpty)
        .toList();
    Navigator.push(context, MaterialPageRoute(builder: (context) {
      return MediaGalleryPage(images: images);
    }));
  }

  void openInfo() {
    if (isGroup) {
      Navigator.push(context, MaterialPageRoute(builder: (context) {
        return GroupInfoPage(groupId: chatId);
      }));
    } else if (!isSaved) {
      Navigator.push(context, MaterialPageRoute(builder: (context) {
        return UserProfilePage(uid: otherUid);
      }));
    }
  }

  void showUserInfo() {
    final user = otherData;
    final String name = displayNameOf(user);
    final String username = (user?['username'] as String?) ?? '';
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              UserAvatar(name: name, photo: visiblePhoto(user), radius: 52),
              const SizedBox(height: 16),
              Text(
                name,
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
              ),
              if (username.isNotEmpty)
                Text('@$username', style: TextStyle(color: subtleColor(context))),
              const SizedBox(height: 8),
              Text(
                (user?['about'] as String?) ?? kDefaultAbout,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 6),
              Text(
                'Status: ${(user?['status'] as String?) ?? 'Available'}',
                style: TextStyle(color: subtleColor(context), fontSize: 13),
              ),
              if (((user?['phone'] as String?) ?? '').isNotEmpty)
                Text(
                  user!['phone'] as String,
                  style: TextStyle(color: subtleColor(context), fontSize: 13),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }

  void showAttachSheet() {
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.photo_library, color: kPrimary),
                title: const Text('Gallery'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  pickAndSendImage(ImageSource.gallery);
                },
              ),
              ListTile(
                leading: const Icon(Icons.camera_alt, color: kPrimary),
                title: const Text('Camera'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  pickAndSendImage(ImageSource.camera);
                },
              ),
            ],
          ),
        );
      },
    );
  }

  void showMessageOptions(MsgDoc doc) {
    final Map<String, dynamic> data = doc.data();
    if (data['deleted'] == true || data['type'] == 'system') return;

    final bool isMe = data['senderId'] == me;
    final String type = (data['type'] as String?) ?? 'text';
    final bool isText = type == 'text';
    final int ts = (data['ts'] as num?)?.toInt() ?? 0;
    final bool canEdit = isMe &&
        isText &&
        DateTime.now().millisecondsSinceEpoch - ts < 15 * 60 * 1000;
    final bool starred = starredIds.contains(doc.id);
    final bool pinnedNow = asMap(conv?['pinned'])?['id'] == doc.id;
    const emojis = ['👍', '❤️', '😂', '😮', '😢', '🙏'];

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        void close() => Navigator.pop(sheetContext);

        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.8,
            ),
            child: ListView(
              shrinkWrap: true,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: emojis.map((e) {
                      return GestureDetector(
                        onTap: () {
                          close();
                          react(doc, e);
                        },
                        child: Text(e, style: const TextStyle(fontSize: 30)),
                      );
                    }).toList(),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.reply),
                  title: const Text('Reply'),
                  onTap: () {
                    close();
                    setReply(doc);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.forward),
                  title: const Text('Forward'),
                  onTap: () {
                    close();
                    showForwardSheet(context, message: data);
                  },
                ),
                if (isText)
                  ListTile(
                    leading: const Icon(Icons.copy),
                    title: const Text('Copy'),
                    onTap: () {
                      Clipboard.setData(
                        ClipboardData(text: (data['text'] as String?) ?? ''),
                      );
                      close();
                      showSnack(context, 'Copied');
                    },
                  ),
                ListTile(
                  leading: Icon(starred ? Icons.star : Icons.star_border),
                  title: Text(starred ? 'Remove star' : 'Star'),
                  onTap: () {
                    close();
                    toggleStar(doc);
                  },
                ),
                if (canPin)
                  ListTile(
                    leading: Icon(pinnedNow ? Icons.push_pin : Icons.push_pin_outlined),
                    title: Text(pinnedNow ? 'Unpin' : 'Pin'),
                    onTap: () {
                      close();
                      pinnedNow ? unpinMessage() : pinMessage(doc);
                    },
                  ),
                if (canEdit)
                  ListTile(
                    leading: const Icon(Icons.edit_outlined),
                    title: const Text('Edit'),
                    onTap: () {
                      close();
                      startEdit(doc);
                    },
                  ),
                ListTile(
                  leading: const Icon(Icons.delete_outline),
                  title: const Text('Delete for me'),
                  onTap: () {
                    close();
                    deleteForMe(doc);
                  },
                ),
                if (isMe)
                  ListTile(
                    leading: const Icon(Icons.delete, color: Colors.red),
                    title: const Text('Delete for everyone',
                        style: TextStyle(color: Colors.red)),
                    onTap: () {
                      close();
                      deleteForEveryone(doc);
                    },
                  ),
                if (!isMe && !isSaved)
                  ListTile(
                    leading: const Icon(Icons.flag_outlined),
                    title: const Text('Report'),
                    onTap: () {
                      close();
                      reportMessage(doc);
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  // ------------------------------------------------------------ UI: app bar

  bool get someoneTyping {
    if (isSaved) return false;
    final typingMap = conv?['typing'] as Map?;
    if (typingMap == null) return false;
    for (final e in typingMap.entries) {
      if (e.value == true && e.key != me) return true;
    }
    return false;
  }

  String statusLine() {
    if (isSaved) return 'Message yourself';

    if (isGroup) {
      final typingMap = conv?['typing'] as Map?;
      final List<String> typingNames = [];
      if (typingMap != null) {
        for (final e in typingMap.entries) {
          if (e.value == true && e.key != me) {
            typingNames.add(nameOf(e.key.toString()));
          }
        }
      }
      if (typingNames.isNotEmpty) return '${typingNames.join(', ')} typing...';
      if (isTopic) return (chatData?['groupName'] as String?) ?? 'Group';
      return participants.map(nameOf).join(', ');
    }

    if (blockedMe) return '';
    final bool typing = (conv?['typing'] as Map?)?[otherUid] == true;
    if (typing) return 'typing...';
    if (canSee(otherData, 'online') && isOnlineNow(otherData)) return 'online';
    if (!canSee(otherData, 'lastSeen')) return '';
    final lastSeen = otherData?['lastSeen'];
    if (lastSeen is! num) return '';
    return formatLastSeen(lastSeen.toInt());
  }

  PreferredSizeWidget buildAppBar() {
    if (searching) {
      return AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            setState(() {
              searching = false;
              searchText = '';
            });
          },
        ),
        title: TextField(
          autofocus: true,
          decoration: plainDecoration('Search messages...'),
          onChanged: (value) {
            setState(() {
              searchText = value.trim().toLowerCase();
            });
          },
        ),
      );
    }

    final String name = isSaved
        ? 'Saved messages'
        : (isTopic
            ? topicName
            : isGroup
            ? ((chatData?['groupName'] as String?) ?? 'Group')
            : displayNameOf(otherData));
    final String? photo = isGroup
        ? (chatData?['groupPhoto'] as String?)
        : (isSaved ? null : visiblePhoto(otherData));
    final String status = statusLine();
    final bool showDot = !isGroup &&
        !isSaved &&
        !blockedMe &&
        canSee(otherData, 'online') &&
        isOnlineNow(otherData);

    return AppBar(
      titleSpacing: 0,
      title: InkWell(
        onTap: openInfo,
        child: Row(
          children: [
            isSaved
                ? Container(
                    width: 40,
                    height: 40,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: kGradient,
                    ),
                    child: const Icon(Icons.bookmark, color: Colors.white),
                  )
                : (isTopic
                    ? Container(
                        width: 40,
                        height: 40,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: topicColor.withAlpha(60),
                          border: Border.all(color: topicColor.withAlpha(160), width: 1.5),
                        ),
                        child: Text(topicEmoji, style: const TextStyle(fontSize: 20)),
                      )
                    : UserAvatar(
                        name: name,
                        photo: photo,
                        radius: 20,
                        isGroup: isGroup,
                        showOnline: showDot,
                      )),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                  if (status.isNotEmpty)
                    Text(
                      status,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: (status == 'online' || status.endsWith('typing...'))
                            ? kOnline
                            : subtleColor(context),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        PopupMenuButton<String>(
          onSelected: (value) {
            switch (value) {
              case 'search':
                setState(() {
                  searching = true;
                });
                break;
              case 'media':
                openMedia();
                break;
              case 'mute':
                toggleMute();
                break;
              case 'disappear':
                chooseDisappearing();
                break;
              case 'clear':
                clearChat();
                break;
              case 'info':
              case 'profile':
                openInfo();
                break;
              case 'block':
                toggleBlock();
                break;
              case 'report':
                reportUser();
                break;
            }
          },
          itemBuilder: (context) => [
            const PopupMenuItem(value: 'search', child: Text('Search')),
            const PopupMenuItem(value: 'media', child: Text('Shared media')),
            if (!isSaved)
              PopupMenuItem(value: 'mute', child: Text(muted ? 'Unmute' : 'Mute')),
            if (!isSaved)
              PopupMenuItem(
                value: 'disappear',
                child: Text(
                  disappearSeconds > 0
                      ? 'Disappearing: ${formatDisappear(disappearSeconds)}'
                      : 'Disappearing messages',
                ),
              ),
            const PopupMenuItem(value: 'clear', child: Text('Clear chat')),
            if (isGroup)
              const PopupMenuItem(value: 'info', child: Text('Group info'))
            else if (!isSaved) ...[
              const PopupMenuItem(value: 'profile', child: Text('View profile')),
              PopupMenuItem(
                value: 'block',
                child: Text(iBlocked ? 'Unblock' : 'Block'),
              ),
              const PopupMenuItem(value: 'report', child: Text('Report')),
            ],
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !showEmoji,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && showEmoji) {
          setState(() {
            showEmoji = false;
          });
        }
      },
      child: Scaffold(
        appBar: buildAppBar(),
        body: Container(
          decoration: wallpaperDecoration(context, wallpaper),
          child: Column(
            children: [
              buildPinnedBar(),
              Expanded(child: buildMessages()),
              buildBottom(),
            ],
          ),
        ),
      ),
    );
  }

  Widget buildPinnedBar() {
    final pinned = asMap(conv?['pinned']);
    if (pinned == null) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      color: surfaceColor(context),
      padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
      child: Row(
        children: [
          const Icon(Icons.push_pin, size: 18, color: kPrimary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Pinned message',
                  style: TextStyle(
                    color: kPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  '${(pinned['senderName'] as String?) ?? ''}: ${(pinned['text'] as String?) ?? ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13),
                ),
              ],
            ),
          ),
          if (canPin)
            IconButton(
              icon: const Icon(Icons.close, size: 18),
              onPressed: unpinMessage,
            ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------ UI: messages

  Widget buildMessages() {
    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('Something went wrong:\n$error'),
        ),
      );
    }
    if (!loaded) {
      return const Center(child: CircularProgressIndicator());
    }

    final int now = DateTime.now().millisecondsSinceEpoch;
    List<MsgDoc> shown = docs.where((d) => !isHidden(d.data(), now)).toList();
    if (searchText.isNotEmpty) {
      shown = shown.where((d) {
        final data = d.data();
        if (data['deleted'] == true || data['type'] != 'text') return false;
        return ((data['text'] as String?) ?? '').toLowerCase().contains(searchText);
      }).toList();
    }

    if (shown.isEmpty) {
      return Center(
        child: Text(
          searchText.isNotEmpty ? 'No messages found' : 'Say hi 👋',
          style: TextStyle(fontSize: 18, color: subtleColor(context)),
        ),
      );
    }

    final bool typingNow = someoneTyping;

    return ListView.builder(
      reverse: true,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      itemCount: shown.length + (typingNow ? 1 : 0),
      itemBuilder: (context, rawIndex) {
        if (typingNow && rawIndex == 0) {
          return const _TypingBubble();
        }
        final int index = typingNow ? rawIndex - 1 : rawIndex;
        final doc = shown[index];
        final data = doc.data();
        final int ts = (data['ts'] as num?)?.toInt() ?? 0;

        bool showDate = true;
        if (index + 1 < shown.length) {
          final int prevTs = (shown[index + 1].data()['ts'] as num?)?.toInt() ?? 0;
          showDate = !isSameDay(
            DateTime.fromMillisecondsSinceEpoch(ts),
            DateTime.fromMillisecondsSinceEpoch(prevTs),
          );
        }

        final Widget item = data['type'] == 'system'
            ? _SystemMessage(text: (data['text'] as String?) ?? '')
            : _MessageBubble(
                data: data,
                isMe: data['senderId'] == me,
                isGroup: isGroup,
                senderName: senderNameOf(data),
                status: statusOf(data),
                starred: starredIds.contains(doc.id),
                onLongPress: () => showMessageOptions(doc),
              );

        final Widget row = Column(
          children: [
            if (showDate) _DayChip(label: formatDayLabel(ts)),
            item,
          ],
        );

        final bool fresh = DateTime.now().millisecondsSinceEpoch - ts < 4000;
        return KeyedSubtree(
          key: ValueKey(doc.id),
          child: fresh
              ? FadeSlideIn(durationMs: 320, dy: 16, child: row)
              : row,
        );
      },
    );
  }

  // ------------------------------------------------------------ UI: bottom

  Widget notice(Widget child) {
    return SafeArea(
      top: false,
      child: Container(
        width: double.infinity,
        color: inputBarColor(context),
        padding: const EdgeInsets.all(16),
        child: child,
      ),
    );
  }

  Widget buildBottom() {
    if (notMember) {
      return notice(Text(
        'You are no longer a participant of this group',
        textAlign: TextAlign.center,
        style: TextStyle(color: subtleColor(context)),
      ));
    }
    if (topicClosed && !isAdmin) {
      return notice(Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.lock_outline, size: 18, color: subtleColor(context)),
          const SizedBox(width: 8),
          Text('This topic is closed', style: TextStyle(color: subtleColor(context))),
        ],
      ));
    }
    if (!isGroup && !isSaved && iBlocked) {
      return notice(Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            'You blocked this contact. ',
            style: TextStyle(color: subtleColor(context)),
          ),
          GestureDetector(
            onTap: toggleBlock,
            child: const Text(
              'Unblock',
              style: TextStyle(color: kPrimary, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ));
    }
    if (!isGroup && !isSaved && blockedMe) {
      return notice(Text(
        "You can't send messages to this contact",
        textAlign: TextAlign.center,
        style: TextStyle(color: subtleColor(context)),
      ));
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (mentionMatches.isNotEmpty) buildMentionChips(),
        if (editingDoc != null)
          buildInfoBar(
            icon: Icons.edit_outlined,
            title: 'Editing message',
            text: (editingDoc!.data()['text'] as String?) ?? '',
            onClose: cancelEdit,
          )
        else if (replyTo != null)
          buildInfoBar(
            icon: Icons.reply,
            title: (replyTo!['name'] as String?) ?? '',
            text: (replyTo!['text'] as String?) ?? '',
            onClose: () {
              setState(() {
                replyTo = null;
              });
            },
          ),
        buildInputBar(),
        if (showEmoji)
          EmojiPanel(
            onEmoji: insertEmoji,
            onSticker: sendSticker,
          ),
      ],
    );
  }

  Widget buildMentionChips() {
    return Container(
      height: 48,
      color: inputBarColor(context),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        children: mentionMatches.map((uid) {
          final data = members[uid];
          final String username = ((data?['username'] as String?) ?? '');
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: ActionChip(
              avatar: UserAvatar(
                name: displayNameOf(data),
                photo: visiblePhoto(data),
                radius: 12,
              ),
              label: Text(username.isNotEmpty ? '@$username' : displayNameOf(data)),
              onPressed: () => pickMention(uid),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget buildInfoBar({
    required IconData icon,
    required String title,
    required String text,
    required VoidCallback onClose,
  }) {
    return Container(
      margin: const EdgeInsets.fromLTRB(8, 6, 8, 0),
      padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
      decoration: BoxDecoration(
        color: inputBarColor(context),
        border: const Border(left: BorderSide(color: kPrimary, width: 4)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: kPrimary),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: kPrimary,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
                Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: subtleColor(context), fontSize: 13),
                ),
              ],
            ),
          ),
          IconButton(icon: const Icon(Icons.close, size: 20), onPressed: onClose),
        ],
      ),
    );
  }

  Widget buildInputBar() {
    if (recording) {
      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
          child: Row(
            children: [
              Expanded(
                child: Container(
                  height: 48,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                    color: inputBarColor(context),
                    borderRadius: BorderRadius.circular(26),
                  ),
                  child: Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.delete, color: Colors.red),
                        onPressed: () => finishRecording(send: false),
                      ),
                      const Icon(Icons.mic, color: Colors.red),
                      const SizedBox(width: 8),
                      Text(
                        formatDuration(recordSeconds),
                        style: const TextStyle(fontSize: 16),
                      ),
                      const Spacer(),
                      Text(
                        'Recording...',
                        style: TextStyle(color: subtleColor(context)),
                      ),
                      const SizedBox(width: 8),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              GradientCircleButton(
                icon: Icons.send_rounded,
                onPressed: () => finishRecording(send: true),
              ),
            ],
          ),
        ),
      );
    }

    final bool hasText = controller.text.trim().isNotEmpty;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: GlassContainer(
                radius: 28,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    IconButton(
                      icon: Icon(
                        showEmoji ? Icons.keyboard : Icons.emoji_emotions_outlined,
                        color: Colors.grey,
                      ),
                      onPressed: toggleEmojiPanel,
                    ),
                    Expanded(
                      child: TextField(
                        controller: controller,
                        focusNode: inputFocus,
                        onChanged: onTextChanged,
                        minLines: 1,
                        maxLines: 5,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: plainDecoration('Message').copyWith(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 12,
                          ),
                        ),
                      ),
                    ),
                    if (editingDoc == null) ...[
                      IconButton(
                        icon: const Icon(Icons.attach_file, color: Colors.grey),
                        onPressed: showAttachSheet,
                      ),
                      IconButton(
                        icon: const Icon(Icons.camera_alt, color: Colors.grey),
                        onPressed: () => pickAndSendImage(ImageSource.camera),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(width: 6),
            GradientCircleButton(
              icon: editingDoc != null
                  ? Icons.check
                  : (hasText ? Icons.send_rounded : Icons.mic),
              onPressed: (hasText || editingDoc != null)
                  ? sendText
                  : startRecording,
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- widgets

class _TypingBubble extends StatelessWidget {
  const _TypingBubble();

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: receivedBubbleColor(context),
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(18),
            topRight: Radius.circular(18),
            bottomRight: Radius.circular(18),
            bottomLeft: Radius.circular(4),
          ),
          border: Border.all(color: glassBorder(context)),
        ),
        child: const TypingDots(),
      ),
    );
  }
}

class _DayChip extends StatelessWidget {
  final String label;

  const _DayChip({required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: glassFillStrong(context),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 12, color: subtleColor(context)),
      ),
    );
  }
}

class _SystemMessage extends StatelessWidget {
  final String text;

  const _SystemMessage({required this.text});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: glassFillStrong(context),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: subtleColor(context)),
        ),
      ),
    );
  }
}

/// Text-er bhitore @mention gulo rongin kore.
Widget _mentionText(String text, Color color, Color mentionColor) {
  final spans = <TextSpan>[];
  int last = 0;
  for (final match in RegExp(r'@\w+').allMatches(text)) {
    if (match.start > last) {
      spans.add(TextSpan(text: text.substring(last, match.start)));
    }
    spans.add(TextSpan(
      text: match.group(0),
      style: TextStyle(color: mentionColor, fontWeight: FontWeight.w700),
    ));
    last = match.end;
  }
  if (last < text.length) {
    spans.add(TextSpan(text: text.substring(last)));
  }
  return Text.rich(
    TextSpan(children: spans),
    style: TextStyle(fontSize: 16, color: color),
  );
}

class _MessageBubble extends StatelessWidget {
  final Map<String, dynamic> data;
  final bool isMe;
  final bool isGroup;
  final String senderName;
  final int status; // 0 sent, 1 delivered, 2 seen
  final bool starred;
  final VoidCallback onLongPress;

  const _MessageBubble({
    required this.data,
    required this.isMe,
    required this.isGroup,
    required this.senderName,
    required this.status,
    required this.starred,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final bool deleted = data['deleted'] == true;
    final String type = (data['type'] as String?) ?? 'text';
    final bool isSticker = type == 'sticker' && !deleted;
    final int ts = (data['ts'] as num?)?.toInt() ?? 0;
    final bool edited = data['edited'] == true;
    final bool forwarded = data['forwarded'] == true;
    final bool disappearing = data['expiresAt'] != null;

    final Color textColor = bubbleTextColor(context, isMe);
    final Color subColor = bubbleSubColor(context, isMe);
    final Color tint = isMe
        ? const Color(0x33FFFFFF)
        : (isDark(context) ? const Color(0x33FFFFFF) : const Color(0x14000000));
    final Color accent = isMe ? Colors.white : kPrimary;

    final Widget meta = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (starred) Icon(Icons.star, size: 12, color: isMe ? Colors.white : Colors.amber),
        if (starred) const SizedBox(width: 3),
        if (disappearing) Icon(Icons.timer_outlined, size: 12, color: subColor),
        if (disappearing) const SizedBox(width: 3),
        if (edited && !deleted)
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Text('edited', style: TextStyle(fontSize: 10, color: subColor)),
          ),
        Text(formatClock(ts), style: TextStyle(fontSize: 11, color: subColor)),
        if (isMe && !deleted) ...[
          const SizedBox(width: 4),
          Icon(
            status == 0 ? Icons.done : Icons.done_all,
            size: 16,
            color: status == 2 ? const Color(0xFF8CF5D2) : subColor,
          ),
        ],
      ],
    );

    Widget content;
    if (deleted) {
      content = Wrap(
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.end,
        children: [
          Text(
            '🚫 This message was deleted',
            style: TextStyle(
              fontSize: 15,
              fontStyle: FontStyle.italic,
              color: subColor,
            ),
          ),
          const SizedBox(width: 8),
          meta,
        ],
      );
    } else if (type == 'image') {
      final String image = (data['image'] as String?) ?? '';
      content = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          GestureDetector(
            onTap: () {
              Navigator.push(context, MaterialPageRoute(builder: (context) {
                return ImageViewerPage(base64Data: image);
              }));
            },
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 320),
                child: Base64Image(data: image, width: 220),
              ),
            ),
          ),
          const SizedBox(height: 4),
          meta,
        ],
      );
    } else if (type == 'audio') {
      content = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          AudioMessage(
            audioBase64: (data['audio'] as String?) ?? '',
            durationSeconds: (data['duration'] as num?)?.toInt() ?? 0,
            isMe: isMe,
          ),
          meta,
        ],
      );
    } else if (isSticker) {
      content = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text((data['text'] as String?) ?? '', style: const TextStyle(fontSize: 72)),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: const Color(0x66000000),
              borderRadius: BorderRadius.circular(10),
            ),
            child: DefaultTextStyle(
              style: const TextStyle(color: Colors.white),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(formatClock(ts),
                      style: const TextStyle(fontSize: 11, color: Colors.white)),
                  if (isMe) ...[
                    const SizedBox(width: 4),
                    Icon(
                      status == 0 ? Icons.done : Icons.done_all,
                      size: 15,
                      color: status == 2 ? const Color(0xFF8CF5D2) : Colors.white70,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      );
    } else {
      content = Wrap(
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.end,
        children: [
          _mentionText(
            (data['text'] as String?) ?? '',
            textColor,
            isMe ? const Color(0xFFFFE08A) : kPrimary,
          ),
          const SizedBox(width: 8),
          meta,
        ],
      );
    }

    final reply = data['replyTo'] as Map?;
    final reactions = (data['reactions'] as Map?) ?? const {};
    final List<Widget> children = [];

    if (isGroup && !isMe && !deleted) {
      children.add(Padding(
        padding: const EdgeInsets.only(bottom: 2),
        child: Text(
          senderName,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.bold,
            color: senderColor((data['senderId'] as String?) ?? ''),
          ),
        ),
      ));
    }

    if (forwarded && !deleted) {
      children.add(Padding(
        padding: const EdgeInsets.only(bottom: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.forward, size: 13, color: subColor),
            const SizedBox(width: 3),
            Text(
              'Forwarded',
              style: TextStyle(
                fontSize: 12,
                fontStyle: FontStyle.italic,
                color: subColor,
              ),
            ),
          ],
        ),
      ));
    }

    if (reply != null && !deleted) {
      children.add(Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
        decoration: BoxDecoration(
          color: tint,
          border: Border(left: BorderSide(color: accent, width: 4)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              (reply['name'] as String?) ?? '',
              style: TextStyle(
                color: accent,
                fontWeight: FontWeight.bold,
                fontSize: 12,
              ),
            ),
            Text(
              (reply['text'] as String?) ?? '',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: subColor),
            ),
          ],
        ),
      ));
    }

    children.add(content);

    if (reactions.isNotEmpty && !deleted) {
      final Map<String, int> counts = {};
      for (final value in reactions.values) {
        final String key = value.toString();
        counts[key] = (counts[key] ?? 0) + 1;
      }
      children.add(Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Wrap(
          spacing: 4,
          children: counts.entries.map((e) {
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: tint,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                e.value > 1 ? '${e.key} ${e.value}' : e.key,
                style: const TextStyle(fontSize: 13),
              ),
            );
          }).toList(),
        ),
      ));
    }

    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPress: onLongPress,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 3),
          padding: isSticker
              ? const EdgeInsets.symmetric(horizontal: 4, vertical: 2)
              : const EdgeInsets.fromLTRB(10, 8, 10, 6),
          constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.78,
          ),
          decoration: isSticker
              ? null
              : BoxDecoration(
                  gradient: isMe ? kGradient : null,
                  color: isMe ? null : receivedBubbleColor(context),
                  borderRadius: BorderRadius.only(
                    topLeft: const Radius.circular(18),
                    topRight: const Radius.circular(18),
                    bottomLeft: Radius.circular(isMe ? 18 : 4),
                    bottomRight: Radius.circular(isMe ? 4 : 18),
                  ),
                  border: isMe ? null : Border.all(color: glassBorder(context)),
                  boxShadow: isMe
                      ? const [
                          BoxShadow(
                            color: Color(0x558B5CF6),
                            blurRadius: 14,
                            offset: Offset(0, 4),
                          ),
                        ]
                      : null,
                ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: children,
          ),
        ),
      ),
    );
  }
}
