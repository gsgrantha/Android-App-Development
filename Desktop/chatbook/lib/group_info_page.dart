import 'dart:convert';

import 'package:chatbook/user_profile_page.dart';
import 'package:chatbook/utils.dart';
import 'package:chatbook/widgets.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

class GroupInfoPage extends StatefulWidget {
  final String groupId;

  const GroupInfoPage({required this.groupId, super.key});

  @override
  State<GroupInfoPage> createState() => _GroupInfoPageState();
}

class _GroupInfoPageState extends State<GroupInfoPage> {
  final String me = FirebaseAuth.instance.currentUser!.uid;
  late final DocumentReference<Map<String, dynamic>> chatRef;

  @override
  void initState() {
    super.initState();
    chatRef = FirebaseFirestore.instance.collection('chats').doc(widget.groupId);
  }

  Future<void> run(Future<void> Function() action) async {
    try {
      await action();
    } catch (error) {
      if (mounted) showSnack(context, error.toString());
    }
  }

  Future<String?> askText(String title, String current, {int maxLines = 1}) {
    final controller = TextEditingController(text: current);
    return showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(title),
          content: TextField(
            controller: controller,
            autofocus: true,
            maxLines: maxLines,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, controller.text.trim()),
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
  }

  Future<bool?> confirm(String title, String message, String action) {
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

  Future<void> editName(String current) async {
    final String? name = await askText('Group name', current);
    if (name == null || name.isEmpty || name == current) return;
    await run(() async {
      await chatRef.update({'groupName': name});
      await addSystemMessage(
          chatRef, '${myDisplayName()} changed the group name to "$name"');
    });
  }

  Future<void> editDescription(String current) async {
    final String? text = await askText('Group description', current, maxLines: 3);
    if (text == null || text == current) return;
    await run(() async {
      await chatRef.update({'description': text});
    });
  }

  Future<void> setNickname(String uid, String realName, String current) async {
    final String? nick = await askText(
      uid == me ? 'My nickname in this group' : 'Nickname for $realName',
      current,
    );
    if (nick == null || nick == current) return;
    await run(() async {
      await chatRef.update({
        'nicknames.$uid': nick.isEmpty ? FieldValue.delete() : nick,
      });
      if (mounted) {
        showSnack(context, nick.isEmpty ? 'Nickname removed' : 'Nickname saved');
      }
    });
  }

  Future<void> setTopicsEnabled(bool value) async {
    await run(() async {
      await chatRef.update({'topicsEnabled': value});
      await addSystemMessage(
        chatRef,
        value
            ? '${myDisplayName()} turned on Topics for this group'
            : '${myDisplayName()} turned off Topics',
      );
    });
  }

  Future<void> changePhoto() async {
    await run(() async {
      final XFile? file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 300,
        maxHeight: 300,
        imageQuality: 60,
      );
      if (file == null) return;
      final String data = base64Encode(await file.readAsBytes());
      await chatRef.update({'groupPhoto': data});
    });
  }

  Future<void> setAdmin(String uid, String name, bool makeAdmin) async {
    await run(() async {
      await chatRef.update({
        'admins': makeAdmin ? FieldValue.arrayUnion([uid]) : FieldValue.arrayRemove([uid]),
      });
      await addSystemMessage(
        chatRef,
        makeAdmin
            ? '${myDisplayName()} made $name an admin'
            : '${myDisplayName()} removed $name as admin',
      );
    });
  }

  Future<void> removeMember(String uid, String name) async {
    final bool? ok = await confirm('Remove $name?', 'They will be removed from this group.', 'Remove');
    if (ok != true) return;
    await run(() async {
      await chatRef.update({
        'participants': FieldValue.arrayRemove([uid]),
        'admins': FieldValue.arrayRemove([uid]),
      });
      await addSystemMessage(chatRef, '${myDisplayName()} removed $name');
    });
  }

  Future<void> addMembers(
    List<String> uids,
    Map<String, Map<String, dynamic>> users,
  ) async {
    if (uids.isEmpty) return;
    await run(() async {
      await chatRef.update({'participants': FieldValue.arrayUnion(uids)});
      final names = uids.map((u) => displayNameOf(users[u])).join(', ');
      await addSystemMessage(chatRef, '${myDisplayName()} added $names');
    });
  }

  Future<void> newInviteCode() async {
    await run(() async {
      await chatRef.update({'inviteCode': generateAddaId()});
      if (mounted) showSnack(context, 'New invite link created');
    });
  }

  Future<void> leaveGroup(Map<String, dynamic> chat) async {
    final bool? ok = await confirm(
      'Leave group?',
      'You will no longer receive messages from this group.',
      'Leave',
    );
    if (ok != true) return;

    await run(() async {
      final List<String> participants =
          ((chat['participants'] as List?) ?? []).map((e) => e.toString()).toList();
      final admins =
          ((chat['admins'] as List?) ?? []).map((e) => e.toString()).toList();
      final remaining = participants.where((p) => p != me).toList();

      final Map<String, dynamic> update = {
        'participants': FieldValue.arrayRemove([me]),
        'admins': FieldValue.arrayRemove([me]),
      };
      if (chat['adminId'] == me && remaining.isNotEmpty) {
        final nextOwner = admins.firstWhere(
          (a) => a != me && remaining.contains(a),
          orElse: () => remaining.first,
        );
        update['adminId'] = nextOwner;
        update['admins'] = FieldValue.arrayUnion([nextOwner]);
      }
      await chatRef.update(update);
      await addSystemMessage(chatRef, '${myDisplayName()} left');
      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
    });
  }

  Future<void> deleteGroup() async {
    final bool? ok = await confirm(
      'Delete group?',
      'The group and all its messages will be deleted for everyone.',
      'Delete',
    );
    if (ok != true) return;

    await run(() async {
      final msgs = await chatRef.collection('messages').get();
      final docs = msgs.docs;
      for (int i = 0; i < docs.length; i += 400) {
        final batch = FirebaseFirestore.instance.batch();
        for (final d in docs.skip(i).take(400)) {
          batch.delete(d.reference);
        }
        await batch.commit();
      }
      await chatRef.delete();
      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
    });
  }

  void showAddSheet(
    List<String> currentMembers,
    Map<String, Map<String, dynamic>> users,
  ) {
    final myContacts = ((users[me]?['contacts'] as List?) ?? const [])
        .map((e) => e.toString())
        .toList();
    final candidates = users.entries
        .where((e) =>
            myContacts.contains(e.key) &&
            !currentMembers.contains(e.key) &&
            e.value['uid'] != null)
        .toList();
    candidates.sort((a, b) => displayNameOf(a.value)
        .toLowerCase()
        .compareTo(displayNameOf(b.value).toLowerCase()));

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        final Set<String> picked = {};
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return SafeArea(
              child: SizedBox(
                height: MediaQuery.of(context).size.height * 0.6,
                child: Column(
                  children: [
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(
                        'Add members',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                    ),
                    Expanded(
                      child: candidates.isEmpty
                          ? const Center(
                              child: Padding(
                                padding: EdgeInsets.all(24),
                                child: Text(
                                  'No contacts to add.\nAdd contacts first from the Contacts tab.',
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            )
                          : ListView(
                              children: candidates.map((e) {
                                return CheckboxListTile(
                                  value: picked.contains(e.key),
                                  activeColor: kPrimary,
                                  secondary: UserAvatar(
                                    name: displayNameOf(e.value),
                                    photo: visiblePhoto(e.value),
                                    radius: 20,
                                  ),
                                  title: Text(displayNameOf(e.value)),
                                  onChanged: (checked) {
                                    setSheetState(() {
                                      if (checked == true) {
                                        picked.add(e.key);
                                      } else {
                                        picked.remove(e.key);
                                      }
                                    });
                                  },
                                );
                              }).toList(),
                            ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: FilledButton(
                        onPressed: () {
                          Navigator.pop(sheetContext);
                          addMembers(picked.toList(), users);
                        },
                        child: const Text('Add'),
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
  }

  Widget memberTile({
    required String uid,
    required Map<String, dynamic>? user,
    required String owner,
    required List<String> admins,
    required bool iAmOwner,
    required bool iAmAdmin,
    required Map<String, dynamic> nicknames,
  }) {
    final String nick = ((nicknames[uid] as String?) ?? '').trim();
    final String profileName = displayNameOf(user);
    final String name = uid == me
        ? (nick.isEmpty ? 'You' : 'You  ·  $nick')
        : (nick.isEmpty ? profileName : nick);
    final bool isOwner = uid == owner;
    final bool isAdminUser = isOwner || admins.contains(uid);

    Widget? trailing;
    if (isOwner) {
      trailing = const Text('Owner', style: TextStyle(color: kPrimary, fontSize: 12));
    } else if (isAdminUser && !iAmOwner) {
      trailing = const Text('Admin', style: TextStyle(color: kPrimary, fontSize: 12));
    } else if (uid != me && (iAmOwner || (iAmAdmin && !isAdminUser))) {
      trailing = PopupMenuButton<String>(
        onSelected: (value) {
          final String realName = displayNameOf(user);
          if (value == 'promote') setAdmin(uid, realName, true);
          if (value == 'demote') setAdmin(uid, realName, false);
          if (value == 'remove') removeMember(uid, realName);
        },
        itemBuilder: (context) => [
          if (iAmOwner && !isAdminUser)
            const PopupMenuItem(value: 'promote', child: Text('Make admin')),
          if (iAmOwner && isAdminUser)
            const PopupMenuItem(value: 'demote', child: Text('Remove as admin')),
          const PopupMenuItem(value: 'remove', child: Text('Remove from group')),
        ],
      );
    }

    final String username = (user?['username'] as String?) ?? '';
    final String sub = [
      if (nick.isNotEmpty && uid != me) 'aka $profileName',
      if (username.isNotEmpty) '@$username',
      (user?['about'] as String?) ?? kDefaultAbout,
    ].join('  ·  ');

    return ListTile(
      leading: UserAvatar(name: name, photo: visiblePhoto(user), radius: 22),
      title: Text(name),
      subtitle: Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: trailing,
      onTap: () {
        Navigator.push(context, MaterialPageRoute(builder: (context) {
          return UserProfilePage(uid: uid);
        }));
      },
      onLongPress: (uid == me || iAmAdmin)
          ? () => setNickname(uid, profileName, nick)
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Group info')),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: chatRef.snapshots(),
        builder: (context, chatSnap) {
          final Map<String, dynamic>? chat = chatSnap.data?.data();
          if (chat == null) {
            return const Center(child: CircularProgressIndicator());
          }

          return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: FirebaseFirestore.instance.collection('users').snapshots(),
            builder: (context, userSnap) {
              final Map<String, Map<String, dynamic>> users = {};
              for (final d in userSnap.data?.docs ?? const []) {
                users[d.id] = d.data();
              }

              final String groupName = (chat['groupName'] as String?) ?? 'Group';
              final String description = (chat['description'] as String?) ?? '';
              final String owner = (chat['adminId'] as String?) ?? '';
              final admins = ((chat['admins'] as List?) ?? const [])
                  .map((e) => e.toString())
                  .toList();
              final bool iAmOwner = owner == me;
              final bool iAmAdmin = iAmOwner || admins.contains(me);
              final List<String> members = ((chat['participants'] as List?) ?? [])
                  .map((e) => e.toString())
                  .toList();
              final String inviteCode = (chat['inviteCode'] as String?) ?? '';
              final nicknames = Map<String, dynamic>.from((chat['nicknames'] as Map?) ?? {});
              final bool topicsOn = chat['topicsEnabled'] == true;
              final String myNick = ((nicknames[me] as String?) ?? '').trim();

              return ListView(
                children: [
                  const SizedBox(height: 20),
                  Center(
                    child: Stack(
                      children: [
                        UserAvatar(
                          name: groupName,
                          photo: chat['groupPhoto'] as String?,
                          radius: 56,
                          isGroup: true,
                        ),
                        if (iAmAdmin)
                          Positioned(
                            right: 0,
                            bottom: 0,
                            child: CircleAvatar(
                              radius: 18,
                              backgroundColor: kPrimary,
                              child: IconButton(
                                padding: EdgeInsets.zero,
                                icon: const Icon(Icons.camera_alt,
                                    color: Colors.white, size: 18),
                                onPressed: changePhoto,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Text(
                          groupName,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      if (iAmAdmin)
                        IconButton(
                          icon: const Icon(Icons.edit, size: 20),
                          onPressed: () => editName(groupName),
                        ),
                    ],
                  ),
                  Center(
                    child: Text(
                      'Group · ${members.length} members',
                      style: TextStyle(color: subtleColor(context)),
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Icons.info_outline),
                    title: Text(description.isEmpty ? 'No description' : description),
                    subtitle: const Text('Description'),
                    trailing: iAmAdmin
                        ? IconButton(
                            icon: const Icon(Icons.edit, size: 20),
                            onPressed: () => editDescription(description),
                          )
                        : null,
                  ),
                  if (inviteCode.isNotEmpty)
                    ListTile(
                      leading: const Icon(Icons.link),
                      title: Text('adda://join/$inviteCode'),
                      subtitle: const Text('Invite link (share it, then use "Join group")'),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.copy, size: 20),
                            onPressed: () {
                              Clipboard.setData(
                                ClipboardData(text: 'adda://join/$inviteCode'),
                              );
                              showSnack(context, 'Invite link copied');
                            },
                          ),
                          if (iAmAdmin)
                            IconButton(
                              icon: const Icon(Icons.refresh, size: 20),
                              tooltip: 'Reset link',
                              onPressed: newInviteCode,
                            ),
                        ],
                      ),
                    )
                  else if (iAmAdmin)
                    ListTile(
                      leading: const Icon(Icons.link),
                      title: const Text('Create invite link'),
                      onTap: newInviteCode,
                    ),
                  const Divider(),
                  ListTile(
                    leading: const Icon(Icons.badge_outlined),
                    title: const Text('My nickname'),
                    subtitle: Text(myNick.isEmpty ? 'Not set  ·  tap to set' : myNick),
                    trailing: const Icon(Icons.edit, size: 18),
                    onTap: () => setNickname(me, myDisplayName(), myNick),
                  ),
                  if (iAmAdmin)
                    SwitchListTile(
                      secondary: const Icon(Icons.forum_outlined),
                      title: const Text('Topics'),
                      subtitle: const Text('Split the group into topics, like Telegram'),
                      value: topicsOn,
                      onChanged: setTopicsEnabled,
                    ),
                  if (iAmAdmin)
                    ListTile(
                      leading: const CircleAvatar(
                        backgroundColor: kPrimary,
                        child: Icon(Icons.person_add, color: Colors.white),
                      ),
                      title: const Text('Add members'),
                      onTap: () => showAddSheet(members, users),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                    child: Text(
                      'Members',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: subtleColor(context),
                      ),
                    ),
                  ),
                  if (iAmAdmin)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                      child: Text(
                        'Tip: long-press a member to set a nickname.',
                        style: TextStyle(color: subtleColor(context), fontSize: 12),
                      ),
                    ),
                  ...members.map((uid) => memberTile(
                        uid: uid,
                        user: users[uid],
                        owner: owner,
                        admins: admins,
                        iAmOwner: iAmOwner,
                        iAmAdmin: iAmAdmin,
                        nicknames: nicknames,
                      )),
                  const Divider(),
                  ListTile(
                    leading: const Icon(Icons.exit_to_app, color: Colors.red),
                    title: const Text('Leave group', style: TextStyle(color: Colors.red)),
                    onTap: () => leaveGroup(chat),
                  ),
                  if (iAmOwner)
                    ListTile(
                      leading: const Icon(Icons.delete_forever, color: Colors.red),
                      title: const Text('Delete group',
                          style: TextStyle(color: Colors.red)),
                      onTap: deleteGroup,
                    ),
                  const SizedBox(height: 24),
                ],
              );
            },
          );
        },
      ),
    );
  }
}
