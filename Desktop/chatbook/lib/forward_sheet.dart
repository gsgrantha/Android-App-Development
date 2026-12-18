import 'package:chatbook/services.dart';
import 'package:chatbook/utils.dart';
import 'package:chatbook/widgets.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

class _Target {
  final String chatId;
  final bool isGroup;
  final List<String> participants;
  final String name;
  final String? photo;
  final bool saved;

  _Target({
    required this.chatId,
    required this.isGroup,
    required this.participants,
    required this.name,
    this.photo,
    this.saved = false,
  });
}

/// Message forward korar jonno chat / contact-er list dekhay.
Future<void> showForwardSheet(
  BuildContext context, {
  required Map<String, dynamic> message,
}) async {
  final String me = FirebaseAuth.instance.currentUser!.uid;
  final db = FirebaseFirestore.instance;

  final List<_Target> targets = [
    _Target(
      chatId: chatIdFor(me, me),
      isGroup: false,
      participants: [me, me],
      name: 'Saved messages',
      saved: true,
    ),
  ];

  try {
    final mySnap = await db.collection('users').doc(me).get();
    final contactIds = ((mySnap.data()?['contacts'] as List?) ?? const [])
        .map((e) => e.toString())
        .toList();
    for (final id in contactIds) {
      final snap = await db.collection('users').doc(id).get();
      final data = snap.data();
      if (data == null) continue;
      targets.add(_Target(
        chatId: chatIdFor(me, id),
        isGroup: false,
        participants: [me, id],
        name: displayNameOf(data),
        photo: visiblePhoto(data),
      ));
    }

    final groups =
        await db.collection('chats').where('participants', arrayContains: me).get();
    for (final g in groups.docs) {
      final data = g.data();
      if (data['isGroup'] != true) continue;
      targets.add(_Target(
        chatId: g.id,
        isGroup: true,
        participants:
            ((data['participants'] as List?) ?? const []).map((e) => e.toString()).toList(),
        name: (data['groupName'] as String?) ?? 'Group',
        photo: data['groupPhoto'] as String?,
      ));
    }
  } catch (error) {
    if (context.mounted) showSnack(context, error.toString());
    return;
  }

  if (!context.mounted) return;

  final Set<int> selected = {};
  final bool? send = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) {
      return StatefulBuilder(
        builder: (context, setSheetState) {
          return SafeArea(
            child: SizedBox(
              height: MediaQuery.of(context).size.height * 0.7,
              child: Column(
                children: [
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'Forward to...',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                    ),
                  ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: targets.length,
                      itemBuilder: (context, index) {
                        final t = targets[index];
                        return CheckboxListTile(
                          value: selected.contains(index),
                          activeColor: kPrimary,
                          secondary: t.saved
                              ? const CircleAvatar(
                                  backgroundColor: kPrimary,
                                  child: Icon(Icons.bookmark, color: Colors.white),
                                )
                              : UserAvatar(
                                  name: t.name,
                                  photo: t.photo,
                                  radius: 20,
                                  isGroup: t.isGroup,
                                ),
                          title: Text(t.name),
                          onChanged: (checked) {
                            setSheetState(() {
                              if (checked == true) {
                                selected.add(index);
                              } else {
                                selected.remove(index);
                              }
                            });
                          },
                        );
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: FilledButton(
                      onPressed: selected.isEmpty
                          ? null
                          : () => Navigator.pop(sheetContext, true),
                      child: Text('Send (${selected.length})'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );

  if (send != true) return;

  final String type = (message['type'] as String?) ?? 'text';
  final String text = (message['text'] as String?) ?? '';
  final String preview = type == 'image'
      ? '📷 Photo'
      : (type == 'audio' ? '🎤 Voice message' : text);

  try {
    for (final index in selected) {
      final t = targets[index];
      await postMessage(
        chatId: t.chatId,
        isGroup: t.isGroup,
        participants: t.participants,
        content: {
          'text': text,
          'type': type,
          'image': (message['image'] as String?) ?? '',
          'audio': (message['audio'] as String?) ?? '',
          'duration': (message['duration'] as num?)?.toInt() ?? 0,
          'forwarded': true,
        },
        preview: preview,
      );
    }
    if (context.mounted) {
      showSnack(context, 'Forwarded to ${selected.length} chat${selected.length == 1 ? '' : 's'}');
    }
  } catch (error) {
    if (context.mounted) showSnack(context, error.toString());
  }
}
