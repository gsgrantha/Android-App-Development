import 'package:chatbook/chat_page.dart';
import 'package:chatbook/create_group_page.dart';
import 'package:chatbook/navigation.dart';
import 'package:chatbook/services.dart';
import 'package:chatbook/user_profile_page.dart';
import 'package:chatbook/utils.dart';
import 'package:chatbook/widgets.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

/// Contacts tab: contact list, requests, find people, join group, saved messages.
class ContactsView extends StatefulWidget {
  final Map<String, Map<String, dynamic>> users;
  final String myUid;
  final List<String> requests; // je uid-ra amake request pathiyeche

  const ContactsView({
    required this.users,
    required this.myUid,
    required this.requests,
    super.key,
  });

  @override
  State<ContactsView> createState() => _ContactsViewState();
}

class _ContactsViewState extends State<ContactsView> {
  String query = '';

  String get myUid => widget.myUid;

  CollectionReference<Map<String, dynamic>> get usersRef =>
      FirebaseFirestore.instance.collection('users');

  List<String> listOf(String field) {
    return ((widget.users[myUid]?[field] as List?) ?? const [])
        .map((e) => e.toString())
        .toList();
  }

  void openProfile(String uid) {
    Navigator.push(context, MaterialPageRoute(builder: (context) {
      return UserProfilePage(uid: uid);
    }));
  }

  Future<void> editContactName(String uid) async {
    final data = widget.users[uid];
    final controller = TextEditingController(text: contactAliases[uid] ?? '');
    final String? action = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Edit contact name'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Only you will see this name. Profile name: ${realNameOf(data)}',
                style: TextStyle(color: subtleColor(context), fontSize: 13),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: controller,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                  hintText: realNameOf(data),
                  prefixIcon: const Icon(Icons.edit_outlined),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            if (contactAliases.containsKey(uid))
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, 'reset'),
                child: const Text('Reset'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, 'save'),
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
    if (action == null) return;
    try {
      await setContactAlias(uid, action == 'reset' ? '' : controller.text);
      if (mounted) showSnack(context, 'Contact name updated');
    } catch (error) {
      if (mounted) showSnack(context, error.toString());
    }
  }

  void openChat(String uid) {
    Navigator.push(context, MaterialPageRoute(builder: (context) {
      return ChatPage(otherUid: uid);
    }));
  }

  Future<String?> askText({
    required String title,
    required String description,
    required String hint,
    required IconData icon,
    required String action,
  }) {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                description,
                style: TextStyle(color: subtleColor(context), fontSize: 14),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: controller,
                autofocus: true,
                decoration: InputDecoration(hintText: hint, prefixIcon: Icon(icon)),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, controller.text.trim()),
              child: Text(action),
            ),
          ],
        );
      },
    );
  }

  // ------------------------------------------------------------ find people

  Future<void> showFindDialog() async {
    final String? value = await askText(
      title: 'Add new contact',
      description:
          "Enter your friend's phone number, username, Adda ID or email.",
      hint: '01712345678  or  @username',
      icon: Icons.search,
      action: 'Find',
    );
    if (value == null || value.isEmpty) return;

    try {
      final doc = await findUser(value);
      if (!mounted) return;

      if (doc == null) {
        showDialog<void>(
          context: context,
          builder: (dialogContext) {
            return AlertDialog(
              title: const Text('Not found'),
              content: const Text(
                'No $kAppName account matches this. Check the spelling, or ask your friend to register first.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('OK'),
                ),
              ],
            );
          },
        );
        return;
      }
      if (doc.id == myUid) {
        showSnack(context, 'This is you');
        return;
      }
      showUserSheet(doc.id, doc.data());
    } catch (error) {
      if (mounted) showSnack(context, error.toString());
    }
  }

  void showUserSheet(String uid, Map<String, dynamic> data) {
    final bool isContact = listOf('contacts').contains(uid);
    final bool incoming = widget.requests.contains(uid);
    final String name = displayNameOf(data);
    final String username = (data['username'] as String?) ?? '';

    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                UserAvatar(name: name, photo: visiblePhoto(data), radius: 40),
                const SizedBox(height: 12),
                Text(
                  name,
                  style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
                ),
                if (username.isNotEmpty)
                  Text('@$username', style: TextStyle(color: subtleColor(context))),
                const SizedBox(height: 6),
                Text(
                  (data['about'] as String?) ?? kDefaultAbout,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: subtleColor(context)),
                ),
                const SizedBox(height: 20),
                if (!isContact)
                  FilledButton(
                    onPressed: () {
                      Navigator.pop(sheetContext);
                      sendRequestTo(uid, name);
                    },
                    child: Text(incoming ? 'Accept request' : 'Send contact request'),
                  ),
                if (!isContact) const SizedBox(height: 10),
                OutlinedButton(
                  onPressed: () {
                    Navigator.pop(sheetContext);
                    openChat(uid);
                  },
                  child: const Text('Message'),
                ),
                const SizedBox(height: 10),
                TextButton(
                  onPressed: () {
                    Navigator.pop(sheetContext);
                    openProfile(uid);
                  },
                  child: const Text('View full profile'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> sendRequestTo(String uid, String name) async {
    try {
      if (widget.requests.contains(uid)) {
        await acceptContactRequest(uid);
        if (mounted) showSnack(context, '$name is now your contact');
        return;
      }
      final existing = await FirebaseFirestore.instance
          .collection('contactRequests')
          .doc(requestId(myUid, uid))
          .get();
      if (!mounted) return;
      if (existing.exists) {
        showSnack(context, 'Request already sent to $name');
        return;
      }
      await sendContactRequest(uid);
      if (mounted) showSnack(context, 'Request sent to $name');
    } catch (error) {
      if (mounted) showSnack(context, error.toString());
    }
  }

  // ------------------------------------------------------------ join group

  Future<void> joinGroupByCode() async {
    final String? value = await askText(
      title: 'Join a group',
      description: 'Paste the invite link or invite code you received.',
      hint: 'Invite code',
      icon: Icons.link,
      action: 'Join',
    );
    if (value == null || value.isEmpty) return;

    final String code = value.split('/').last.trim().toUpperCase();
    try {
      final snap = await FirebaseFirestore.instance
          .collection('chats')
          .where('inviteCode', isEqualTo: code)
          .limit(1)
          .get();
      if (!mounted) return;
      if (snap.docs.isEmpty || snap.docs.first.data()['isGroup'] != true) {
        showSnack(context, 'Invalid invite code');
        return;
      }
      final doc = snap.docs.first;
      final members = ((doc.data()['participants'] as List?) ?? const [])
          .map((e) => e.toString())
          .toList();
      if (!members.contains(myUid)) {
        await doc.reference.update({
          'participants': FieldValue.arrayUnion([myUid]),
        });
        await addSystemMessage(doc.reference, '${myDisplayName()} joined using the invite link');
      }
      if (!mounted) return;
      openGroupChat(context, doc.id, topicsEnabled: doc.data()['topicsEnabled'] == true);
    } catch (error) {
      if (mounted) showSnack(context, error.toString());
    }
  }

  // ------------------------------------------------------------ contact actions

  Future<void> toggleInList(String field, String uid, bool add) {
    return usersRef.doc(myUid).set(
      {
        field: add ? FieldValue.arrayUnion([uid]) : FieldValue.arrayRemove([uid]),
      },
      SetOptions(merge: true),
    );
  }

  void showContactOptions(String uid, String name) {
    final bool fav = listOf('favorites').contains(uid);
    final bool blocked = listOf('blocked').contains(uid);

    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  name,
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.person_outline),
                title: const Text('View profile'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  openProfile(uid);
                },
              ),
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: const Text('Edit name'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  editContactName(uid);
                },
              ),
              ListTile(
                leading: Icon(fav ? Icons.star : Icons.star_border, color: Colors.amber),
                title: Text(fav ? 'Remove from favorites' : 'Add to favorites'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  toggleInList('favorites', uid, !fav);
                },
              ),
              ListTile(
                leading: const Icon(Icons.block),
                title: Text(blocked ? 'Unblock' : 'Block'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  toggleInList('blocked', uid, !blocked);
                },
              ),
              ListTile(
                leading: const Icon(Icons.person_remove, color: Colors.red),
                title: const Text('Remove contact', style: TextStyle(color: Colors.red)),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  try {
                    await removeContactBothWays(uid);
                  } catch (error) {
                    if (mounted) showSnack(context, error.toString());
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

  Widget actionTile(IconData icon, String title, String subtitle, VoidCallback onTap) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 0),
      leading: Container(
        width: 44,
        height: 44,
        decoration: const BoxDecoration(shape: BoxShape.circle, gradient: kGradient),
        child: Icon(icon, color: Colors.white, size: 22),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(subtitle, style: TextStyle(color: subtleColor(context), fontSize: 12)),
      onTap: onTap,
    );
  }

  Widget requestsSection() {
    final pending = widget.requests.where((id) => widget.users[id] != null).toList();
    if (pending.isEmpty) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      decoration: BoxDecoration(
        color: tintColor(context),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Text(
              'Contact requests (${pending.length})',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
          ...pending.map((uid) {
            final data = widget.users[uid]!;
            final String name = displayNameOf(data);
            final String username = (data['username'] as String?) ?? '';
            return ListTile(
              leading: UserAvatar(name: name, photo: visiblePhoto(data), radius: 22),
              title: Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(username.isNotEmpty ? '@$username' : 'wants to connect'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Decline',
                    icon: const Icon(Icons.close, color: Colors.red),
                    onPressed: () async {
                      try {
                        await declineContactRequest(uid);
                      } catch (error) {
                        if (mounted) showSnack(context, error.toString());
                      }
                    },
                  ),
                  IconButton(
                    tooltip: 'Accept',
                    icon: const Icon(Icons.check_circle, color: kOnline),
                    onPressed: () async {
                      try {
                        await acceptContactRequest(uid);
                        if (mounted) showSnack(context, '$name is now your contact');
                      } catch (error) {
                        if (mounted) showSnack(context, error.toString());
                      }
                    },
                  ),
                ],
              ),
            );
          }),
          const SizedBox(height: 4),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final users = widget.users;
    final contactIds = listOf('contacts');
    final favorites = listOf('favorites');

    final contacts = contactIds
        .where((id) => users[id] != null && id != myUid)
        .where((id) {
      if (query.isEmpty) return true;
      final data = users[id]!;
      return displayNameOf(data).toLowerCase().contains(query) ||
          ((data['username'] as String?) ?? '').toLowerCase().contains(query) ||
          ((data['phone'] as String?) ?? '').contains(query);
    }).toList();

    contacts.sort((a, b) {
      final int fa = favorites.contains(a) ? 0 : 1;
      final int fb = favorites.contains(b) ? 0 : 1;
      if (fa != fb) return fa.compareTo(fb);
      return displayNameOf(users[a]).toLowerCase().compareTo(displayNameOf(users[b]).toLowerCase());
    });

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 8, 4),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Contacts',
                  style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
                ),
              ),
              IconButton(
                tooltip: 'Add new contact',
                icon: const Icon(Icons.person_add_alt_outlined),
                onPressed: showFindDialog,
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: TextField(
            onChanged: (value) {
              setState(() {
                query = value.trim().toLowerCase();
              });
            },
            decoration: const InputDecoration(
              hintText: 'Search contacts',
              prefixIcon: Icon(Icons.search),
              contentPadding: EdgeInsets.symmetric(vertical: 0),
            ),
          ),
        ),
        requestsSection(),
        if (query.isEmpty) ...[
          actionTile(Icons.person_add, 'Add new contact',
              'By phone, username, Adda ID or email', showFindDialog),
          actionTile(Icons.group_add, 'New group', 'Chat with many friends together', () {
            Navigator.push(context, MaterialPageRoute(builder: (context) {
              return const CreateGroupPage();
            }));
          }),
          actionTile(Icons.link, 'Join group', 'Use an invite link or code', joinGroupByCode),
          actionTile(Icons.bookmark, 'Saved messages', 'Notes and things to remember',
              () => openChat(myUid)),
          const Divider(height: 24),
        ],
        if (contacts.isEmpty)
          Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              children: [
                Icon(Icons.people_outline, size: 56, color: subtleColor(context)),
                const SizedBox(height: 12),
                Text(
                  contactIds.isEmpty ? 'No contacts yet' : 'No contacts found',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Text(
                  contactIds.isEmpty
                      ? 'Tap "Add new contact" and send a request to your friend.'
                      : 'Try a different name.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: subtleColor(context)),
                ),
              ],
            ),
          ),
        ...contacts.map((id) {
          final data = users[id]!;
          final String name = displayNameOf(data);
          final String username = (data['username'] as String?) ?? '';
          final bool online = canSee(data, 'online') && isOnlineNow(data);
          return ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 2),
            leading: GestureDetector(
              onTap: () => openProfile(id),
              child: UserAvatar(
                name: name,
                photo: visiblePhoto(data),
                radius: 24,
                showOnline: online,
              ),
            ),
            title: Row(
              children: [
                Flexible(
                  child: Text(
                    name,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                if (favorites.contains(id))
                  const Padding(
                    padding: EdgeInsets.only(left: 6),
                    child: Icon(Icons.star, size: 16, color: Colors.amber),
                  ),
              ],
            ),
            subtitle: Text(
              username.isNotEmpty
                  ? '@$username  ·  ${(data['status'] as String?) ?? 'Available'}'
                  : ((data['about'] as String?) ?? kDefaultAbout),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: subtleColor(context)),
            ),
            onTap: () => openChat(id),
            onLongPress: () => showContactOptions(id, name),
          );
        }),
      ],
    );
  }
}
