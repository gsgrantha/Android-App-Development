import 'package:chatbook/chat_page.dart';
import 'package:chatbook/navigation.dart';
import 'package:chatbook/profile_page.dart';
import 'package:chatbook/services.dart';
import 'package:chatbook/utils.dart';
import 'package:chatbook/widgets.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const List<String> _months = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];

/// Ekjon manusher puro profile (cover, photo, bio, details, mutual groups).
class UserProfilePage extends StatefulWidget {
  final String uid;

  const UserProfilePage({required this.uid, super.key});

  @override
  State<UserProfilePage> createState() => _UserProfilePageState();
}

class _UserProfilePageState extends State<UserProfilePage> {
  final String me = currentUid;

  CollectionReference<Map<String, dynamic>> get usersRef =>
      FirebaseFirestore.instance.collection('users');

  Future<void> guard(Future<void> Function() action) async {
    try {
      await action();
    } catch (error) {
      if (mounted) showSnack(context, error.toString());
    }
  }

  Future<void> editName(Map<String, dynamic> user) async {
    final controller = TextEditingController(text: contactAliases[widget.uid] ?? '');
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
                'Only you will see this name. Profile name: ${realNameOf(user)}',
                style: TextStyle(color: subtleColor(context), fontSize: 13),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: controller,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                  hintText: realNameOf(user),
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
            if (contactAliases.containsKey(widget.uid))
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
    await guard(() async {
      await setContactAlias(widget.uid, action == 'reset' ? '' : controller.text);
      if (mounted) showSnack(context, 'Contact name updated');
    });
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

  Future<void> toggleInList(String field, bool add) {
    return guard(() async {
      await usersRef.doc(me).set(
        {
          field: add
              ? FieldValue.arrayUnion([widget.uid])
              : FieldValue.arrayRemove([widget.uid]),
        },
        SetOptions(merge: true),
      );
    });
  }

  Future<void> sendRequest(String name) {
    return guard(() async {
      final existing = await FirebaseFirestore.instance
          .collection('contactRequests')
          .doc(requestId(widget.uid, me))
          .get();
      if (existing.exists) {
        await acceptContactRequest(widget.uid);
        if (mounted) showSnack(context, '$name is now your contact');
        return;
      }
      final sent = await FirebaseFirestore.instance
          .collection('contactRequests')
          .doc(requestId(me, widget.uid))
          .get();
      if (sent.exists) {
        if (mounted) showSnack(context, 'Request already sent');
        return;
      }
      await sendContactRequest(widget.uid);
      if (mounted) showSnack(context, 'Request sent to $name');
    });
  }

  Future<void> removeContact(String name) async {
    final bool? ok = await confirm('Remove $name?', 'This contact will be removed from your list.', 'Remove');
    if (ok != true) return;
    await guard(() => removeContactBothWays(widget.uid));
  }

  Future<void> report() async {
    final bool? ok = await confirm('Report this user?', 'The user will be reported for review.', 'Report');
    if (ok != true) return;
    await guard(() async {
      await reportToAdmin(type: 'user', reportedUid: widget.uid);
      if (mounted) showSnack(context, 'Reported. Thank you.');
    });
  }

  void openChat() {
    Navigator.push(context, MaterialPageRoute(builder: (context) {
      return ChatPage(otherUid: widget.uid);
    }));
  }

  String monthYear(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${_months[d.month - 1]} ${d.year}';
  }

  // ------------------------------------------------------------ UI

  Widget actionButton(IconData icon, String label, VoidCallback onTap, {bool active = false}) {
    return Expanded(
      child: Pressable(
        onTap: onTap,
        child: Column(
          children: [
            Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: active ? kGradient : null,
                color: active ? null : glassFillStrong(context),
                border: active ? null : Border.all(color: glassBorder(context)),
              ),
              child: Icon(icon, color: active ? Colors.white : kAccent),
            ),
            const SizedBox(height: 6),
            Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }

  Widget infoTile(IconData icon, String label, String value, {VoidCallback? onTap}) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Icon(icon, size: 22, color: kAccent),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: TextStyle(fontSize: 12, color: subtleColor(context))),
                  const SizedBox(height: 2),
                  Text(value, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget card(List<Widget> children) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      decoration: glassBox(context, radius: 22),
      clipBehavior: Clip.antiAlias,
      child: Column(children: children),
    );
  }

  Widget buildHeader(Map<String, dynamic> user, bool isMe, String status) {
    final String? photo = isMe ? (user['photo'] as String?) : visiblePhoto(user);
    final String cover = (isMe || canSee(user, 'photo')) ? ((user['cover'] as String?) ?? '') : '';
    final String name = displayNameOf(user);
    final String real = realNameOf(user);
    final String username = (user['username'] as String?) ?? '';

    return Column(
      children: [
        SizedBox(
          width: double.infinity,
          height: 262,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: 210,
                child: Container(
                  decoration: BoxDecoration(
                    gradient: cover.isEmpty ? kGradient : null,
                    borderRadius: const BorderRadius.only(
                      bottomLeft: Radius.circular(34),
                      bottomRight: Radius.circular(34),
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: cover.isEmpty
                      ? null
                      : Base64Image(data: cover, fit: BoxFit.cover),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: 210,
                child: Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(0x66000000), Color(0x00000000), Color(0x44000000)],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    ),
                    borderRadius: BorderRadius.only(
                      bottomLeft: Radius.circular(34),
                      bottomRight: Radius.circular(34),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 4,
                top: 0,
                child: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: IconButton(
                      style: IconButton.styleFrom(backgroundColor: const Color(0x55000000)),
                      icon: const Icon(Icons.arrow_back, color: Colors.white),
                      tooltip: 'Back',
                      onPressed: () => Navigator.maybePop(context),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: 142,
                child: Center(
                  child: FadeSlideIn(
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: solidSurface(context),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x668B5CF6),
                            blurRadius: 24,
                            spreadRadius: 1,
                          ),
                        ],
                      ),
                      child: UserAvatar(name: name, photo: photo, radius: 54),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        FadeSlideIn(
          delayMs: 80,
          child: Text(
            name,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
          ),
        ),
        if (name != real)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              'Profile name: $real',
              style: TextStyle(color: subtleColor(context), fontSize: 13),
            ),
          ),
        if (username.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text('@$username', style: TextStyle(color: subtleColor(context))),
          ),
        if (status.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              status,
              style: TextStyle(
                color: status == 'online' ? kOnline : subtleColor(context),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        const SizedBox(height: 18),
      ],
    );
  }

  Widget buildBody(Map<String, dynamic> user, Map<String, dynamic> mine) {
    final bool isMe = widget.uid == me;
    final contacts = ((mine['contacts'] as List?) ?? const []).map((e) => e.toString()).toList();
    final blocked = ((mine['blocked'] as List?) ?? const []).map((e) => e.toString()).toList();
    final favorites = ((mine['favorites'] as List?) ?? const []).map((e) => e.toString()).toList();
    final bool isContact = contacts.contains(widget.uid);
    final bool isBlocked = blocked.contains(widget.uid);
    final bool isFavorite = favorites.contains(widget.uid);
    final String name = displayNameOf(user);

    String status = '';
    if (!isMe) {
      if (canSee(user, 'online') && isOnlineNow(user)) {
        status = 'online';
      } else if (canSee(user, 'lastSeen') && user['lastSeen'] is num) {
        status = formatLastSeen((user['lastSeen'] as num).toInt());
      }
    }

    final String phone = (user['phone'] as String?) ?? '';
    final String email = (user['email'] as String?) ?? '';
    final String addaId = (user['addaId'] as String?) ?? '';
    final String about = (user['about'] as String?) ?? kDefaultAbout;
    final String userStatus = (user['status'] as String?) ?? '';
    final int created = (user['createdAt'] as num?)?.toInt() ?? 0;
    final bool showPrivate = isMe || isContact;

    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        buildHeader(user, isMe, status),
        FadeSlideIn(
          delayMs: 140,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
            child: isMe
                ? GradientButton(
                    label: 'Edit my profile',
                    onPressed: () {
                      Navigator.push(context, MaterialPageRoute(builder: (context) {
                        return const ProfilePage();
                      }));
                    },
                  )
                : Row(
                    children: [
                      actionButton(Icons.chat_bubble_rounded, 'Message', openChat, active: true),
                      actionButton(Icons.edit_outlined, 'Edit name', () => editName(user)),
                      actionButton(
                        isFavorite ? Icons.star_rounded : Icons.star_border_rounded,
                        isFavorite ? 'Favorited' : 'Favorite',
                        () => toggleInList('favorites', !isFavorite),
                      ),
                      actionButton(
                        Icons.block,
                        isBlocked ? 'Unblock' : 'Block',
                        () => toggleInList('blocked', !isBlocked),
                      ),
                    ],
                  ),
          ),
        ),
        FadeSlideIn(
          delayMs: 200,
          child: card([
            infoTile(Icons.info_outline, 'About', about),
            if (userStatus.isNotEmpty) ...[
              const Divider(indent: 54),
              infoTile(Icons.circle_outlined, 'Status', userStatus),
            ],
          ]),
        ),
        FadeSlideIn(
          delayMs: 260,
          child: card([
            if (((user['username'] as String?) ?? '').isNotEmpty) ...[
              infoTile(Icons.alternate_email, 'Username', '@${user['username']}'),
              const Divider(indent: 54),
            ],
            if (addaId.isNotEmpty)
              infoTile(
                Icons.qr_code_2,
                'Adda ID  (tap to copy)',
                addaId,
                onTap: () {
                  Clipboard.setData(ClipboardData(text: addaId));
                  showSnack(context, 'Adda ID copied');
                },
              ),
            const Divider(indent: 54),
            infoTile(
              Icons.phone_outlined,
              'Phone',
              showPrivate ? (phone.isEmpty ? 'Not added' : phone) : 'Visible to contacts only',
            ),
            const Divider(indent: 54),
            infoTile(
              Icons.email_outlined,
              'Email',
              showPrivate ? (email.isEmpty ? 'Not added' : email) : 'Visible to contacts only',
            ),
            if (created > 0) ...[
              const Divider(indent: 54),
              infoTile(Icons.event_outlined, 'Member since', monthYear(created)),
            ],
          ]),
        ),
        if (!isMe) buildMutualGroups(),
        if (!isMe)
          FadeSlideIn(
            delayMs: 320,
            child: card([
              if (!isContact)
                ListTile(
                  leading: const Icon(Icons.person_add_alt_1, color: kAccent),
                  title: const Text('Send contact request'),
                  onTap: () => sendRequest(name),
                )
              else
                ListTile(
                  leading: const Icon(Icons.person_remove, color: Colors.red),
                  title: const Text('Remove contact', style: TextStyle(color: Colors.red)),
                  onTap: () => removeContact(name),
                ),
              const Divider(indent: 16),
              ListTile(
                leading: const Icon(Icons.flag_outlined, color: Colors.red),
                title: const Text('Report user', style: TextStyle(color: Colors.red)),
                onTap: report,
              ),
            ]),
          ),
      ],
    );
  }

  Widget buildMutualGroups() {
    return FutureBuilder<QuerySnapshot<Map<String, dynamic>>>(
      future: FirebaseFirestore.instance
          .collection('chats')
          .where('participants', arrayContains: me)
          .get(),
      builder: (context, snap) {
        if (!snap.hasData) return const SizedBox.shrink();
        final groups = snap.data!.docs.where((d) {
          final data = d.data();
          if (data['isGroup'] != true) return false;
          final members = ((data['participants'] as List?) ?? const []).map((e) => e.toString());
          return members.contains(widget.uid);
        }).toList();
        if (groups.isEmpty) return const SizedBox.shrink();

        return card([
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Groups in common (${groups.length})',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                  color: subtleColor(context),
                ),
              ),
            ),
          ),
          ...groups.map((g) {
            final data = g.data();
            return ListTile(
              leading: UserAvatar(
                name: (data['groupName'] as String?) ?? 'Group',
                photo: data['groupPhoto'] as String?,
                radius: 20,
                isGroup: true,
              ),
              title: Text((data['groupName'] as String?) ?? 'Group'),
              onTap: () => openGroupChat(
                context,
                g.id,
                topicsEnabled: data['topicsEnabled'] == true,
              ),
            );
          }),
        ]);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: usersRef.doc(widget.uid).snapshots(),
        builder: (context, userSnap) {
          if (userSnap.hasError) {
            return Center(child: Text('Something went wrong:\n${userSnap.error}'));
          }
          if (!userSnap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final user = userSnap.data!.data();
          if (user == null) {
            return Center(
              child: Text('Profile not found', style: TextStyle(color: subtleColor(context))),
            );
          }
          return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: usersRef.doc(me).snapshots(),
            builder: (context, mySnap) {
              final mine = mySnap.data?.data() ?? {};
              return buildBody(user, mine);
            },
          );
        },
      ),
    );
  }
}
