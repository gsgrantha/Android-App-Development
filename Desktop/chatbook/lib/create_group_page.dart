import 'dart:convert';

import 'package:chatbook/chat_page.dart';
import 'package:chatbook/utils.dart';
import 'package:chatbook/widgets.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

class CreateGroupPage extends StatefulWidget {
  const CreateGroupPage({super.key});

  @override
  State<CreateGroupPage> createState() => _CreateGroupPageState();
}

class _CreateGroupPageState extends State<CreateGroupPage> {
  final String myUid = FirebaseAuth.instance.currentUser!.uid;
  final TextEditingController nameController = TextEditingController();
  final TextEditingController descController = TextEditingController();
  final Set<String> selected = {};
  bool topicsEnabled = false;
  String photo = '';
  bool creating = false;

  @override
  void dispose() {
    nameController.dispose();
    descController.dispose();
    super.dispose();
  }

  Future<void> pickPhoto() async {
    try {
      final XFile? file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 300,
        maxHeight: 300,
        imageQuality: 60,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      setState(() {
        photo = base64Encode(bytes);
      });
    } catch (error) {
      if (mounted) showSnack(context, error.toString());
    }
  }

  Future<void> createGroup() async {
    final String name = nameController.text.trim();
    if (name.isEmpty) {
      showSnack(context, 'Please enter a group name');
      return;
    }
    if (selected.isEmpty) {
      showSnack(context, 'Select at least one member');
      return;
    }

    setState(() {
      creating = true;
    });

    try {
      final int now = DateTime.now().millisecondsSinceEpoch;
      final ref = FirebaseFirestore.instance.collection('chats').doc();
      final String text = '${myDisplayName()} created group "$name"';

      await ref.set({
        'isGroup': true,
        'groupName': name,
        'groupPhoto': photo,
        'adminId': myUid,
        'admins': [myUid],
        'description': descController.text.trim(),
        'inviteCode': generateAddaId(),
        'topicsEnabled': topicsEnabled,
        'participants': [myUid, ...selected],
        'lastMessage': text,
        'lastMessageTime': now,
        'lastSenderId': 'system',
        'lastSenderName': '',
        'createdAt': now,
      });
      await ref.collection('messages').add({
        'senderId': 'system',
        'type': 'system',
        'text': text,
        'ts': now,
        'seenBy': <String>[],
      });

      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (context) {
          return ChatPage(groupId: ref.id);
        }),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        creating = false;
      });
      showSnack(context, error.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('New group')),
      floatingActionButton: FloatingActionButton(
        onPressed: creating ? null : createGroup,
        child: creating
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  color: Colors.white,
                  strokeWidth: 2,
                ),
              )
            : const Icon(Icons.check),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                GestureDetector(
                  onTap: pickPhoto,
                  child: Stack(
                    children: [
                      UserAvatar(
                        name: nameController.text,
                        photo: photo,
                        radius: 32,
                        isGroup: true,
                      ),
                      const Positioned(
                        right: 0,
                        bottom: 0,
                        child: CircleAvatar(
                          radius: 11,
                          backgroundColor: kAccent,
                          child: Icon(Icons.camera_alt,
                              size: 13, color: Colors.white),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    children: [
                      TextField(
                        controller: nameController,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(
                          labelText: 'Group name',
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: descController,
                        decoration: const InputDecoration(
                          labelText: 'Description (optional)',
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.forum_outlined),
            title: const Text('Enable topics'),
            subtitle: const Text('Organise the group into topics, like Telegram'),
            value: topicsEnabled,
            onChanged: (value) {
              setState(() {
                topicsEnabled = value;
              });
            },
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Select members (${selected.length})',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: subtleColor(context),
                ),
              ),
            ),
          ),
          Expanded(
            child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: FirebaseFirestore.instance.collection('users').snapshots(),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(child: Text('Something went wrong:\n${snapshot.error}'));
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final Map<String, dynamic> myDoc = snapshot.data!.docs
                        .where((d) => d.id == myUid)
                        .map((d) => d.data())
                        .firstOrNull ??
                    {};
                final myContacts = ((myDoc['contacts'] as List?) ?? const [])
                    .map((e) => e.toString())
                    .toList();
                final users = snapshot.data!.docs
                    .where((d) =>
                        myContacts.contains(d.id) && d.data()['uid'] != null)
                    .toList();
                users.sort((a, b) => displayNameOf(a.data())
                    .toLowerCase()
                    .compareTo(displayNameOf(b.data()).toLowerCase()));

                if (users.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(
                        'No contacts yet.\nGo back, tap the chat button and use "Add new contact" with your friend\'s phone number.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: subtleColor(context)),
                      ),
                    ),
                  );
                }

                return ListView.builder(
                  itemCount: users.length,
                  itemBuilder: (context, index) {
                    final doc = users[index];
                    final data = doc.data();
                    final String name = displayNameOf(data);
                    return CheckboxListTile(
                      value: selected.contains(doc.id),
                      activeColor: kAccent,
                      secondary: UserAvatar(
                        name: name,
                        photo: data['photo'] as String?,
                        radius: 22,
                      ),
                      title: Text(name),
                      subtitle: Text(
                        (data['about'] as String?) ?? kDefaultAbout,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onChanged: (checked) {
                        setState(() {
                          if (checked == true) {
                            selected.add(doc.id);
                          } else {
                            selected.remove(doc.id);
                          }
                        });
                      },
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
