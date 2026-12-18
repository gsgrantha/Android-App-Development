import 'dart:async';

import 'package:chatbook/chat_page.dart';
import 'package:chatbook/contacts_page.dart';
import 'package:chatbook/create_group_page.dart';
import 'package:chatbook/navigation.dart';
import 'package:chatbook/profile_page.dart';
import 'package:chatbook/settings_pages.dart';
import 'package:chatbook/stories_page.dart';
import 'package:chatbook/utils.dart';
import 'package:chatbook/widgets.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  final String myUid = FirebaseAuth.instance.currentUser!.uid;
  final int appStart = DateTime.now().millisecondsSinceEpoch;

  Timer? heartbeat;
  bool inForeground = true;

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? usersSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? chatsSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? requestsSub;

  Map<String, Map<String, dynamic>> users = {};
  List<MsgDoc> chats = [];
  List<String> incomingRequests = [];
  bool chatsLoaded = false;
  String? error;
  bool firstChatsSnapshot = true;
  bool firstRequestsSnapshot = true;
  bool themeLoaded = false;
  bool emailBannerHidden = false;
  final Map<String, int> lastTimes = {};

  int tab = 0;
  String searchText = '';
  String filter = 'all';

  Map<String, dynamic>? get me => users[myUid];

  List<String> listOf(String field) {
    return ((me?[field] as List?) ?? const []).map((e) => e.toString()).toList();
  }

  bool pref(String key) {
    final prefs = me?['notifPrefs'] as Map?;
    return prefs?[key] != false;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    setOnline(true);

    Future.delayed(const Duration(seconds: 3), () {
      final User? user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        ensureUserProfile(user).catchError((_) {});
      }
    });

    heartbeat = Timer.periodic(const Duration(seconds: 60), (_) {
      if (inForeground) setOnline(true);
    });

    final db = FirebaseFirestore.instance;

    usersSub = db.collection('users').snapshots().listen(
      (snap) {
        if (!mounted) return;
        final Map<String, Map<String, dynamic>> map = {};
        for (final d in snap.docs) {
          map[d.id] = d.data();
        }
        if (!themeLoaded && map[myUid] != null) {
          themeLoaded = true;
          final dark = map[myUid]!['darkMode'];
          if (dark is bool) {
            themeModeNotifier.value = dark ? ThemeMode.dark : ThemeMode.light;
          }
        }
        updateContactAliases(map[myUid]);
        setState(() {
          users = map;
        });
      },
      onError: (_) {},
    );

    chatsSub = db
        .collection('chats')
        .where('participants', arrayContains: myUid)
        .snapshots()
        .listen(
      onChats,
      onError: (e) {
        if (!mounted) return;
        setState(() {
          error = e.toString();
          chatsLoaded = true;
        });
      },
    );

    requestsSub = db
        .collection('contactRequests')
        .where('to', isEqualTo: myUid)
        .snapshots()
        .listen(
      onRequests,
      onError: (_) {},
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    heartbeat?.cancel();
    usersSub?.cancel();
    chatsSub?.cancel();
    requestsSub?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    inForeground = state == AppLifecycleState.resumed;
    setOnline(inForeground);
  }

  void setOnline(bool online) {
    final User? user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    FirebaseFirestore.instance.collection('users').doc(user.uid).set({
      'isOnline': online,
      'lastSeen': DateTime.now().millisecondsSinceEpoch,
    }, SetOptions(merge: true)).catchError((_) {});
  }

  int timeOf(Map<String, dynamic> data) {
    return (data['lastMessageTime'] as num?)?.toInt() ?? 0;
  }

  // ------------------------------------------------------------ listeners

  void onRequests(QuerySnapshot<Map<String, dynamic>> snap) {
    if (!mounted) return;
    final list = snap.docs
        .where((d) => d.data()['status'] == 'pending')
        .map((d) => (d.data()['from'] as String?) ?? '')
        .where((id) => id.isNotEmpty)
        .toList();

    if (!firstRequestsSnapshot && pref('requests')) {
      for (final change in snap.docChanges) {
        if (change.type != DocumentChangeType.added) continue;
        final String from = (change.doc.data()?['from'] as String?) ?? '';
        showBanner(
          title: 'New contact request',
          body: '${displayNameOf(users[from])} wants to connect with you',
          onOpen: () {
            setState(() {
              tab = 2;
            });
          },
        );
      }
    }
    firstRequestsSnapshot = false;

    setState(() {
      incomingRequests = list;
    });
  }

  void onChats(QuerySnapshot<Map<String, dynamic>> snap) {
    if (!mounted) return;

    if (firstChatsSnapshot) {
      firstChatsSnapshot = false;
      for (final d in snap.docs) {
        lastTimes[d.id] = timeOf(d.data());
      }
    } else {
      for (final change in snap.docChanges) {
        if (change.type == DocumentChangeType.removed) continue;
        final data = change.doc.data();
        if (data == null) continue;
        maybeNotify(change.doc.id, data);
      }
    }

    markDelivered(snap.docs);

    setState(() {
      chats = snap.docs;
      chatsLoaded = true;
      error = null;
    });
  }

  /// Notun message amar phone-e pouchhe gele chat-e "delivered" likhe rakhe.
  void markDelivered(List<MsgDoc> docs) {
    final batch = FirebaseFirestore.instance.batch();
    int count = 0;
    for (final d in docs) {
      final data = d.data();
      final sender = data['lastSenderId'];
      if (sender == null || sender == myUid || sender == 'system') continue;
      final int time = timeOf(data);
      final int delivered = ((data['delivered'] as Map?)?[myUid] as num?)?.toInt() ?? 0;
      if (time > delivered) {
        batch.set(
          d.reference,
          {
            'delivered': {myUid: time},
          },
          SetOptions(merge: true),
        );
        count++;
      }
    }
    if (count > 0) {
      batch.commit().catchError((_) {});
    }
  }

  void showBanner({
    required String title,
    required String body,
    required VoidCallback onOpen,
  }) {
    if (!mounted) return;
    if (pref('sound')) {
      SystemSound.play(SystemSoundType.alert);
    }
    TopBanner.show(context, title: title, body: body, onTap: onOpen);
  }

  /// Onno chat-e notun message ashle ekta banner dekhay.
  void maybeNotify(String chatId, Map<String, dynamic> data) {
    final int time = timeOf(data);
    final int prev = lastTimes[chatId] ?? 0;
    lastTimes[chatId] = time;

    if (time <= prev || time < appStart) return;

    final String senderId = (data['lastSenderId'] as String?) ?? '';
    if (senderId == myUid || senderId == 'system' || senderId.isEmpty) return;
    if (AppState.openChatId == chatId) return;

    final bool isGroup = data['isGroup'] == true;
    if (!pref('banner')) return;
    if (isGroup && !pref('groups')) return;

    final bool muted = ((data['mutedBy'] as List?) ?? const []).contains(myUid);
    if (muted) return;
    if (listOf('blocked').contains(senderId)) return;

    final String preview = (data['lastMessage'] as String?) ?? '';
    final String title = isGroup
        ? ((data['groupName'] as String?) ?? 'Group')
        : displayNameOf(users[senderId]);
    final String body = isGroup
        ? '${(data['lastSenderName'] as String?) ?? ''}: $preview'
        : preview;

    showBanner(title: title, body: body, onOpen: () => openChat(chatId, data));
  }

  String otherUidOf(Map<String, dynamic> data) {
    final List<dynamic> participants = (data['participants'] as List?) ?? [];
    for (final p in participants) {
      if (p != myUid) return p.toString();
    }
    return myUid; // Saved messages
  }

  void openChat(String chatId, Map<String, dynamic> data) {
    if (data['isGroup'] == true) {
      openGroupChat(context, chatId, topicsEnabled: data['topicsEnabled'] == true);
      return;
    }
    final String other = otherUidOf(data);
    Navigator.push(context, MaterialPageRoute(builder: (context) {
      return ChatPage(otherUid: other);
    }));
  }

  // ------------------------------------------------------------ actions

  Future<void> toggleTheme() async {
    final bool toDark = !isDark(context);
    themeModeNotifier.value = toDark ? ThemeMode.dark : ThemeMode.light;
    try {
      await FirebaseFirestore.instance.collection('users').doc(myUid).set(
        {'darkMode': toDark},
        SetOptions(merge: true),
      );
    } catch (_) {
      // theme save na hole-o ekhon kaj korbe
    }
  }

  Future<void> logout() async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Log out?'),
          content: const Text('You will need to log in again to use $kAppName.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Log out', style: TextStyle(color: Colors.red)),
            ),
          ],
        );
      },
    );
    if (ok != true) return;

    try {
      final User? user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
          'isOnline': false,
          'lastSeen': DateTime.now().millisecondsSinceEpoch,
        }, SetOptions(merge: true));
      }
    } catch (_) {
      // offline status na likhte parle-o logout hobe
    }
    await FirebaseAuth.instance.signOut();
  }

  Future<void> setInUserList(String field, String value, bool add) {
    return FirebaseFirestore.instance.collection('users').doc(myUid).set(
      {
        field: add ? FieldValue.arrayUnion([value]) : FieldValue.arrayRemove([value]),
      },
      SetOptions(merge: true),
    );
  }

  void showChatOptions(String chatId, Map<String, dynamic> data) {
    final bool pinned = listOf('pinnedChats').contains(chatId);
    final bool archived = listOf('archivedChats').contains(chatId);
    final bool muted = ((data['mutedBy'] as List?) ?? const []).contains(myUid);

    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: Icon(pinned ? Icons.push_pin : Icons.push_pin_outlined),
                title: Text(pinned ? 'Unpin chat' : 'Pin chat'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  setInUserList('pinnedChats', chatId, !pinned);
                },
              ),
              ListTile(
                leading: Icon(archived ? Icons.unarchive_outlined : Icons.archive_outlined),
                title: Text(archived ? 'Unarchive' : 'Archive'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  setInUserList('archivedChats', chatId, !archived);
                },
              ),
              ListTile(
                leading: Icon(muted ? Icons.volume_up_outlined : Icons.volume_off_outlined),
                title: Text(muted ? 'Unmute' : 'Mute'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  FirebaseFirestore.instance.collection('chats').doc(chatId).set(
                    {
                      'mutedBy': muted
                          ? FieldValue.arrayRemove([myUid])
                          : FieldValue.arrayUnion([myUid]),
                    },
                    SetOptions(merge: true),
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }

  /// Chat-er nam (search-er jonno).
  String chatTitle(Map<String, dynamic> data) {
    if (data['isGroup'] == true) {
      return (data['groupName'] as String?) ?? 'Group';
    }
    final String other = otherUidOf(data);
    if (other == myUid) return 'Saved messages';
    return displayNameOf(users[other]);
  }

  bool get missingProfileInfo {
    final m = me;
    if (m == null) return false;
    return ((m['phoneKey'] as String?) ?? '').isEmpty ||
        ((m['username'] as String?) ?? '').isEmpty;
  }

  int get totalUnread {
    int total = 0;
    for (final d in chats) {
      final data = d.data();
      final bool muted = ((data['mutedBy'] as List?) ?? const []).contains(myUid);
      if (muted) continue;
      total += ((data['unread'] as Map?)?[myUid] as num?)?.toInt() ?? 0;
    }
    return total;
  }

  void push(Widget page) {
    Navigator.push(context, MaterialPageRoute(builder: (context) => page));
  }

  // ------------------------------------------------------------ UI

  @override
  Widget build(BuildContext context) {
    final int unread = totalUnread;
    final int requests = incomingRequests.length;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            ...buildBanners(),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 320),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeIn,
                transitionBuilder: (child, animation) {
                  return FadeTransition(
                    opacity: animation,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0.03, 0),
                        end: Offset.zero,
                      ).animate(animation),
                      child: child,
                    ),
                  );
                },
                child: KeyedSubtree(key: ValueKey<int>(tab), child: buildTab()),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: GlassNavBar(
        selected: tab,
        unread: unread,
        requests: requests,
        onSelect: (index) {
          setState(() {
            tab = index;
          });
        },
        onCenter: () {
          setState(() {
            tab = 2;
          });
        },
      ),
    );
  }

  List<Widget> buildBanners() {
    final User? user = FirebaseAuth.instance.currentUser;
    final List<Widget> banners = [];

    if (user != null && !user.emailVerified && !emailBannerHidden) {
      banners.add(bannerTile(
        icon: Icons.mark_email_unread_outlined,
        text: 'Please verify your email address',
        onTap: () => push(const AccountPage()),
        onClose: () {
          setState(() {
            emailBannerHidden = true;
          });
        },
      ));
    }
    if (missingProfileInfo) {
      banners.add(bannerTile(
        icon: Icons.person_outline,
        text: 'Add your username and phone number so friends can find you',
        onTap: () => push(const ProfilePage()),
      ));
    }
    return banners;
  }

  Widget bannerTile({
    required IconData icon,
    required String text,
    required VoidCallback onTap,
    VoidCallback? onClose,
  }) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      decoration: BoxDecoration(
        color: tintColor(context),
        borderRadius: BorderRadius.circular(14),
      ),
      child: ListTile(
        dense: true,
        leading: Icon(icon, color: kPrimary),
        title: Text(text, style: const TextStyle(fontWeight: FontWeight.w600)),
        trailing: onClose == null
            ? const Icon(Icons.chevron_right)
            : IconButton(icon: const Icon(Icons.close, size: 18), onPressed: onClose),
        onTap: onTap,
      ),
    );
  }

  Widget buildTab() {
    switch (tab) {
      case 1:
        return StoriesView(users: users, myUid: myUid);
      case 2:
        return ContactsView(users: users, myUid: myUid, requests: incomingRequests);
      case 3:
        return buildSettingsTab();
      default:
        return buildChatsTab();
    }
  }

  // ---------------------------------------------------- chats tab

  Widget buildChatsTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 8, 4),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Messages',
                  style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
                ),
              ),
              IconButton(
                tooltip: 'New group',
                icon: const Icon(Icons.group_add_outlined),
                onPressed: () => push(const CreateGroupPage()),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: TextField(
            onChanged: (value) {
              setState(() {
                searchText = value.trim().toLowerCase();
              });
            },
            decoration: const InputDecoration(
              hintText: 'Search chats',
              prefixIcon: Icon(Icons.search),
              contentPadding: EdgeInsets.symmetric(vertical: 0),
            ),
          ),
        ),
        buildFilterChips(),
        if (searchText.isEmpty && filter == 'all') activeNow(),
        Expanded(child: buildChatList()),
      ],
    );
  }

  Widget buildFilterChips() {
    const options = {
      'all': 'All',
      'unread': 'Unread',
      'groups': 'Groups',
      'favorites': 'Favorites',
      'archived': 'Archived',
    };
    return SizedBox(
      height: 52,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        children: options.entries.map((e) {
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: PillChip(
              label: e.value,
              selected: filter == e.key,
              onTap: () {
                setState(() {
                  filter = e.key;
                });
              },
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget activeNow() {
    final online = listOf('contacts')
        .where((id) => users[id] != null && canSee(users[id], 'online') && isOnlineNow(users[id]))
        .toList();
    if (online.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 8),
          child: Text(
            'Active now',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: subtleColor(context),
            ),
          ),
        ),
        SizedBox(
          height: 88,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: online.length,
            separatorBuilder: (context, index) => const SizedBox(width: 14),
            itemBuilder: (context, index) {
              final String id = online[index];
              final user = users[id];
              final String name = displayNameOf(user);
              return GestureDetector(
                onTap: () => push(ChatPage(otherUid: id)),
                child: SizedBox(
                  width: 64,
                  child: Column(
                    children: [
                      UserAvatar(
                        name: name,
                        photo: visiblePhoto(user),
                        radius: 28,
                        showOnline: true,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        name.split(' ').first,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 4),
      ],
    );
  }

  Widget buildChatList() {
    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('Something went wrong:\n$error'),
        ),
      );
    }
    if (!chatsLoaded) {
      return const Center(child: CircularProgressIndicator());
    }

    final pinned = listOf('pinnedChats');
    final archived = listOf('archivedChats');
    final favorites = listOf('favorites');

    final docs = chats.where((d) {
      final data = d.data();
      if (data['lastMessageTime'] == null) return false;

      final bool isArchived = archived.contains(d.id);
      if (filter == 'archived') {
        if (!isArchived) return false;
      } else if (isArchived) {
        return false;
      }

      if (filter == 'groups' && data['isGroup'] != true) return false;
      if (filter == 'unread') {
        final int u = ((data['unread'] as Map?)?[myUid] as num?)?.toInt() ?? 0;
        if (u <= 0) return false;
      }
      if (filter == 'favorites') {
        if (data['isGroup'] == true || !favorites.contains(otherUidOf(data))) return false;
      }

      if (searchText.isEmpty) return true;
      return chatTitle(data).toLowerCase().contains(searchText) ||
          ((data['lastMessage'] as String?) ?? '').toLowerCase().contains(searchText);
    }).toList();

    docs.sort((a, b) {
      final int pa = pinned.contains(a.id) ? 0 : 1;
      final int pb = pinned.contains(b.id) ? 0 : 1;
      if (pa != pb) return pa.compareTo(pb);
      return timeOf(b.data()).compareTo(timeOf(a.data()));
    });

    if (docs.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.forum_outlined, size: 64, color: subtleColor(context)),
              const SizedBox(height: 16),
              Text(
                filter == 'all' && searchText.isEmpty
                    ? 'No conversations yet'
                    : 'Nothing here',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Text(
                filter == 'all' && searchText.isEmpty
                    ? 'Tap the button below to pick a contact and say hi.'
                    : 'Try a different filter or search.',
                textAlign: TextAlign.center,
                style: TextStyle(color: subtleColor(context)),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      itemCount: docs.length,
      itemBuilder: (context, index) {
        final doc = docs[index];
        return _ChatTile(
          key: ValueKey(doc.id),
          index: index,
          myUid: myUid,
          data: doc.data(),
          users: users,
          pinned: pinned.contains(doc.id),
          onTap: () => openChat(doc.id, doc.data()),
          onLongPress: () => showChatOptions(doc.id, doc.data()),
        );
      },
    );
  }

  // ---------------------------------------------------- settings tab

  Widget settingsCard(List<Widget> children) {
    return Material(
      color: surfaceColor(context),
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: Column(children: children),
    );
  }

  Widget settingsTile(IconData icon, String title, VoidCallback onTap,
      {String? subtitle, Color? color}) {
    return ListTile(
      leading: Icon(icon, color: color),
      title: Text(title, style: TextStyle(color: color)),
      subtitle: subtitle == null ? null : Text(subtitle),
      trailing: color == null ? const Icon(Icons.chevron_right) : null,
      onTap: onTap,
    );
  }

  Widget buildSettingsTab() {
    final m = me;
    final String name = m != null ? displayNameOf(m) : myDisplayName();
    final String username = (m?['username'] as String?) ?? '';
    final String phone = (m?['phone'] as String?) ?? '';
    final String email = FirebaseAuth.instance.currentUser?.email ?? '';
    final String about = (m?['about'] as String?) ?? kDefaultAbout;
    const divider = Divider(indent: 16, endIndent: 16);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(4, 0, 4, 14),
          child: Text(
            'Settings',
            style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
          ),
        ),
        Material(
          color: surfaceColor(context),
          borderRadius: BorderRadius.circular(20),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => push(const ProfilePage()),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  UserAvatar(
                    name: name,
                    photo: m?['photo'] as String?,
                    radius: 32,
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          username.isNotEmpty
                              ? '@$username'
                              : (phone.isNotEmpty ? phone : email),
                          style: TextStyle(color: subtleColor(context)),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          about,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: subtleColor(context),
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 18),
        settingsCard([
          settingsTile(Icons.qr_code_2, 'My QR code & Adda ID',
              () => push(const MyQrPage())),
          divider,
          settingsTile(Icons.star_outline, 'Starred messages',
              () => push(const StarredPage())),
          divider,
          settingsTile(Icons.bookmark_outline, 'Saved messages',
              () => push(ChatPage(otherUid: myUid))),
          divider,
          settingsTile(Icons.group_add_outlined, 'New group',
              () => push(const CreateGroupPage())),
        ]),
        const SizedBox(height: 14),
        settingsCard([
          settingsTile(Icons.lock_outline, 'Account & security',
              () => push(const AccountPage())),
          divider,
          settingsTile(Icons.privacy_tip_outlined, 'Privacy',
              () => push(const PrivacyPage())),
          divider,
          settingsTile(Icons.notifications_none, 'Notifications',
              () => push(const NotificationSettingsPage())),
          divider,
          settingsTile(Icons.wallpaper_outlined, 'Chat wallpaper',
              () => push(const WallpaperPage())),
          divider,
          SwitchListTile(
            secondary: const Icon(Icons.dark_mode_outlined),
            title: const Text('Dark mode'),
            value: isDark(context),
            onChanged: (_) => toggleTheme(),
          ),
        ]),
        const SizedBox(height: 14),
        settingsCard([
          settingsTile(Icons.help_outline, 'Help & support', () => push(const HelpPage())),
          divider,
          settingsTile(Icons.info_outline, 'About $kAppName', () => push(const AboutPage())),
        ]),
        const SizedBox(height: 14),
        settingsCard([
          settingsTile(Icons.logout, 'Log out', logout, color: Colors.red),
        ]),
        const SizedBox(height: 28),
        Center(
          child: Text(
            '$kAppName  ·  v1.0.0',
            style: TextStyle(color: subtleColor(context), fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(height: 4),
        Center(
          child: Text(
            'Developed by $kCreditLine',
            textAlign: TextAlign.center,
            style: TextStyle(color: subtleColor(context), fontSize: 12),
          ),
        ),
      ],
    );
  }
}

class _ChatTile extends StatelessWidget {
  final int index;
  final String myUid;
  final Map<String, dynamic> data;
  final Map<String, Map<String, dynamic>> users;
  final bool pinned;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const _ChatTile({
    super.key,
    required this.index,
    required this.myUid,
    required this.data,
    required this.users,
    required this.pinned,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final bool isGroup = data['isGroup'] == true;

    String name;
    String? photo;
    bool online = false;
    bool saved = false;
    if (isGroup) {
      name = (data['groupName'] as String?) ?? 'Group';
      photo = data['groupPhoto'] as String?;
    } else {
      final List<dynamic> participants = (data['participants'] as List?) ?? [];
      String otherUid = myUid;
      for (final p in participants) {
        if (p != myUid) {
          otherUid = p.toString();
          break;
        }
      }
      if (otherUid == myUid) {
        saved = true;
        name = 'Saved messages';
      } else {
        final Map<String, dynamic>? user = users[otherUid];
        name = displayNameOf(user);
        photo = visiblePhoto(user);
        online = canSee(user, 'online') && isOnlineNow(user);
      }
    }

    final String lastMessage = (data['lastMessage'] as String?) ?? '';
    final String lastSenderId = (data['lastSenderId'] as String?) ?? '';
    final String lastSenderName = (data['lastSenderName'] as String?) ?? '';
    final String lastTopic = (data['lastTopic'] as String?) ?? '';
    final int time = (data['lastMessageTime'] as num?)?.toInt() ?? 0;
    final int unread = ((data['unread'] as Map?)?[myUid] as num?)?.toInt() ?? 0;
    final bool muted = ((data['mutedBy'] as List?) ?? const []).contains(myUid);

    String prefix = '';
    if (lastSenderId == myUid) {
      prefix = saved ? '' : 'You: ';
    } else if (isGroup && lastSenderId != 'system' && lastSenderName.isNotEmpty) {
      prefix = '$lastSenderName: ';
    }

    final Color onSurface = Theme.of(context).colorScheme.onSurface;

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
            decoration: glassBox(context, radius: 24, highlight: unread > 0 && !muted),
            child: Row(
              children: [
                saved
                    ? Container(
                        width: 56,
                        height: 56,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: kGradient,
                        ),
                        child: const Icon(Icons.bookmark, color: Colors.white),
                      )
                    : UserAvatar(
                        name: name,
                        photo: photo,
                        radius: 28,
                        isGroup: isGroup,
                        showOnline: online,
                      ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 16.5,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${lastTopic.isNotEmpty ? '# $lastTopic  ·  ' : ''}$prefix$lastMessage',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          color: unread > 0 ? onSurface : subtleColor(context),
                          fontWeight:
                              unread > 0 ? FontWeight.w600 : FontWeight.normal,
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
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (pinned)
                          Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: Icon(Icons.push_pin,
                                size: 13, color: subtleColor(context)),
                          ),
                        if (muted)
                          Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: Icon(Icons.volume_off,
                                size: 14, color: subtleColor(context)),
                          ),
                        Text(
                          formatChatListTime(time),
                          style: TextStyle(
                            fontSize: 12,
                            color: unread > 0 && !muted
                                ? kAccent
                                : subtleColor(context),
                            fontWeight:
                                unread > 0 ? FontWeight.w700 : FontWeight.normal,
                          ),
                        ),
                      ],
                    ),
                    if (unread > 0) ...[
                      const SizedBox(height: 6),
                      Container(
                        constraints: const BoxConstraints(minWidth: 22),
                        padding:
                            const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          gradient: muted ? null : kGradient,
                          color: muted ? Colors.grey : null,
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: muted
                              ? null
                              : const [
                                  BoxShadow(
                                    color: Color(0x668B5CF6),
                                    blurRadius: 10,
                                  ),
                                ],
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
}
