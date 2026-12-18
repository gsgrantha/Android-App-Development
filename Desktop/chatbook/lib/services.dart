import 'package:chatbook/utils.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

final FirebaseFirestore _db = FirebaseFirestore.instance;

/// Kono chat-e message pathay (1:1, group, topic, saved messages shobar jonno ek-i).
/// [topicId] dile message oi topic-er bhitore jay.
Future<void> postMessage({
  required String chatId,
  required bool isGroup,
  required List<String> participants,
  required Map<String, dynamic> content,
  required String preview,
  int disappearSeconds = 0,
  String? topicId,
  String topicName = '',
}) async {
  final String me = FirebaseAuth.instance.currentUser!.uid;
  final int now = DateTime.now().millisecondsSinceEpoch;
  final chatRef = _db.collection('chats').doc(chatId);
  final convRef = topicId == null ? chatRef : chatRef.collection('topics').doc(topicId);

  final others = participants.where((p) => p != me).toList();
  final Map<String, dynamic> unreadMap = {
    for (final u in others) u: FieldValue.increment(1),
  };

  final Map<String, dynamic> chatUpdate = {
    'lastMessage': preview,
    'lastMessageTime': now,
    'lastSenderId': me,
    'lastSenderName': myDisplayName(),
    'lastTopic': topicName,
    'unread': unreadMap,
  };
  if (topicId == null) {
    chatUpdate['typing'] = {me: false};
  }
  if (!isGroup) {
    chatUpdate['participants'] = participants;
  }
  await chatRef.set(chatUpdate, SetOptions(merge: true));

  if (topicId != null) {
    await convRef.set(
      {
        'lastMessage': preview,
        'lastMessageTime': now,
        'lastSenderId': me,
        'lastSenderName': myDisplayName(),
        'unread': unreadMap,
        'typing': {me: false},
      },
      SetOptions(merge: true),
    );
  }

  final Map<String, dynamic> message = {
    'senderId': me,
    'senderName': myDisplayName(),
    'text': '',
    'type': 'text',
    'image': '',
    'audio': '',
    'duration': 0,
    'ts': now,
    'seenBy': [me],
    'deleted': false,
    ...content,
  };
  if (disappearSeconds > 0) {
    message['expiresAt'] = now + disappearSeconds * 1000;
  }
  await convRef.collection('messages').add(message);
}

/// Contact-er nam nijer moto kore save kore (khali dile asol nam-e fire jay).
Future<void> setContactAlias(String uid, String alias) async {
  final String me = FirebaseAuth.instance.currentUser!.uid;
  final String value = alias.trim();
  await _db.collection('users').doc(me).update({
    'contactNames.$uid': value.isEmpty ? FieldValue.delete() : value,
  });
}

/// Topic-er shob message muche topic ta delete kore.
Future<void> deleteTopic(String groupId, String topicId) async {
  final topicRef = _db.collection('chats').doc(groupId).collection('topics').doc(topicId);
  final msgs = await topicRef.collection('messages').get();
  final docs = msgs.docs;
  for (int i = 0; i < docs.length; i += 400) {
    final batch = _db.batch();
    for (final d in docs.skip(i).take(400)) {
      batch.delete(d.reference);
    }
    await batch.commit();
  }
  await topicRef.delete();
}

// ---------------------------------------------------------------- contact requests

String requestId(String from, String to) => '${from}_$to';

Future<void> sendContactRequest(String toUid) async {
  final String me = FirebaseAuth.instance.currentUser!.uid;
  await _db.collection('contactRequests').doc(requestId(me, toUid)).set({
    'from': me,
    'to': toUid,
    'status': 'pending',
    'createdAt': DateTime.now().millisecondsSinceEpoch,
  });
}

/// Duijon-i ekhon contact hoye jay.
Future<void> acceptContactRequest(String fromUid) async {
  final String me = FirebaseAuth.instance.currentUser!.uid;
  final batch = _db.batch();
  batch.set(
    _db.collection('users').doc(me),
    {'contacts': FieldValue.arrayUnion([fromUid])},
    SetOptions(merge: true),
  );
  batch.set(
    _db.collection('users').doc(fromUid),
    {'contacts': FieldValue.arrayUnion([me])},
    SetOptions(merge: true),
  );
  batch.delete(_db.collection('contactRequests').doc(requestId(fromUid, me)));
  await batch.commit();
}

Future<void> declineContactRequest(String fromUid) async {
  final String me = FirebaseAuth.instance.currentUser!.uid;
  await _db.collection('contactRequests').doc(requestId(fromUid, me)).delete();
}

Future<void> cancelContactRequest(String toUid) async {
  final String me = FirebaseAuth.instance.currentUser!.uid;
  await _db.collection('contactRequests').doc(requestId(me, toUid)).delete();
}

Future<void> removeContactBothWays(String uid) async {
  final String me = FirebaseAuth.instance.currentUser!.uid;
  final batch = _db.batch();
  batch.set(
    _db.collection('users').doc(me),
    {'contacts': FieldValue.arrayRemove([uid])},
    SetOptions(merge: true),
  );
  batch.set(
    _db.collection('users').doc(uid),
    {'contacts': FieldValue.arrayRemove([me])},
    SetOptions(merge: true),
  );
  await batch.commit();
}

/// Phone / username / Adda ID / email diye user khuje (prothom match).
Future<QueryDocumentSnapshot<Map<String, dynamic>>?> findUser(String input) async {
  final users = _db.collection('users');
  final String text = input.trim();
  if (text.isEmpty) return null;

  Future<QueryDocumentSnapshot<Map<String, dynamic>>?> first(
      String field, String value) async {
    final snap = await users.where(field, isEqualTo: value).limit(1).get();
    return snap.docs.isEmpty ? null : snap.docs.first;
  }

  if (text.contains('@') && !text.startsWith('@')) {
    return await first('email', text) ?? await first('email', text.toLowerCase());
  }
  if (isValidPhone(text) && RegExp(r'^[+0-9\s\-()]+$').hasMatch(text)) {
    return first('phoneKey', phoneKeyOf(text));
  }
  final String name = text.replaceFirst('@', '').toLowerCase();
  return await first('username', name) ?? await first('addaId', text.toUpperCase());
}

// ---------------------------------------------------------------- reports

Future<void> reportToAdmin({
  required String type,
  String? reportedUid,
  String? chatId,
  String? messageId,
  String? text,
}) async {
  await _db.collection('reports').add({
    'type': type,
    'reportedBy': FirebaseAuth.instance.currentUser!.uid,
    'reportedUid': reportedUid,
    'chatId': chatId,
    'messageId': messageId,
    'text': text,
    'createdAt': DateTime.now().millisecondsSinceEpoch,
  });
}
