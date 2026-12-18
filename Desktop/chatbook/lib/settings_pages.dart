import 'package:chatbook/chat_page.dart';
import 'package:chatbook/utils.dart';
import 'package:chatbook/widgets.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

DocumentReference<Map<String, dynamic>> _myRef() =>
    FirebaseFirestore.instance.collection('users').doc(currentUid);

Widget _section(BuildContext context, String title) {
  return Padding(
    padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
    child: Text(
      title,
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w700,
        color: subtleColor(context),
      ),
    ),
  );
}

/// Ekta user-er document live dekhay.
class _MyDocBuilder extends StatelessWidget {
  final Widget Function(BuildContext, Map<String, dynamic>) builder;

  const _MyDocBuilder({required this.builder});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _myRef().snapshots(),
      builder: (context, snap) {
        if (snap.hasError) {
          return Center(child: Text('Something went wrong:\n${snap.error}'));
        }
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        return builder(context, snap.data!.data() ?? {});
      },
    );
  }
}

// ================================================================ Privacy

class PrivacyPage extends StatelessWidget {
  const PrivacyPage({super.key});

  static const Map<String, String> _labels = {
    'everyone': 'Everyone',
    'contacts': 'My contacts',
    'nobody': 'Nobody',
  };

  Future<void> _setPrivacy(String key, Object value) {
    return _myRef().set({
      'privacy': {key: value},
    }, SetOptions(merge: true));
  }

  Widget _choiceTile(BuildContext context, String title, String key,
      Map<String, dynamic> privacy, IconData icon) {
    final String current = (privacy[key] as String?) ?? 'everyone';
    return ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(_labels[current] ?? 'Everyone'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () async {
        final String? choice = await showDialog<String>(
          context: context,
          builder: (dialogContext) {
            return SimpleDialog(
              title: Text(title),
              children: _labels.entries.map((e) {
                return SimpleDialogOption(
                  onPressed: () => Navigator.pop(dialogContext, e.key),
                  child: Row(
                    children: [
                      Icon(
                        current == e.key
                            ? Icons.radio_button_checked
                            : Icons.radio_button_off,
                        color: kPrimary,
                      ),
                      const SizedBox(width: 12),
                      Text(e.value, style: const TextStyle(fontSize: 16)),
                    ],
                  ),
                );
              }).toList(),
            );
          },
        );
        if (choice != null) {
          try {
            await _setPrivacy(key, choice);
          } catch (error) {
            if (context.mounted) showSnack(context, error.toString());
          }
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Privacy')),
      body: _MyDocBuilder(
        builder: (context, me) {
          final Map<String, dynamic> privacy =
              Map<String, dynamic>.from((me['privacy'] as Map?) ?? {});
          final int blocked = ((me['blocked'] as List?) ?? const []).length;
          return ListView(
            children: [
              _section(context, 'WHO CAN SEE MY PERSONAL INFO'),
              _choiceTile(context, 'Last seen', 'lastSeen', privacy, Icons.schedule),
              _choiceTile(context, 'Online status', 'online', privacy,
                  Icons.circle_outlined),
              _choiceTile(context, 'Profile photo', 'photo', privacy,
                  Icons.account_circle_outlined),
              _section(context, 'MESSAGES'),
              SwitchListTile(
                secondary: const Icon(Icons.done_all),
                title: const Text('Read receipts'),
                subtitle: const Text(
                  "If turned off, you won't send read receipts to others.",
                ),
                value: privacy['readReceipts'] != false,
                onChanged: (value) => _setPrivacy('readReceipts', value),
              ),
              _section(context, 'SAFETY'),
              ListTile(
                leading: const Icon(Icons.block),
                title: const Text('Blocked contacts'),
                subtitle: Text('$blocked blocked'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  Navigator.push(context, MaterialPageRoute(builder: (context) {
                    return const BlockedPage();
                  }));
                },
              ),
              Padding(
                padding: const EdgeInsets.all(20),
                child: Text(
                  'Privacy settings are applied inside the app. Block and report users any time from their chat menu.',
                  style: TextStyle(color: subtleColor(context), fontSize: 12),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

// ================================================================ Blocked

class BlockedPage extends StatelessWidget {
  const BlockedPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Blocked contacts')),
      body: _MyDocBuilder(
        builder: (context, me) {
          final blocked =
              ((me['blocked'] as List?) ?? const []).map((e) => e.toString()).toList();
          if (blocked.isEmpty) {
            return Center(
              child: Text(
                'No blocked contacts',
                style: TextStyle(color: subtleColor(context)),
              ),
            );
          }
          return ListView(
            children: blocked.map((uid) {
              return FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                future: FirebaseFirestore.instance.collection('users').doc(uid).get(),
                builder: (context, snap) {
                  final data = snap.data?.data();
                  final String name = displayNameOf(data);
                  return ListTile(
                    leading: UserAvatar(
                      name: name,
                      photo: data?['photo'] as String?,
                      radius: 22,
                    ),
                    title: Text(name),
                    trailing: TextButton(
                      onPressed: () {
                        _myRef().set({
                          'blocked': FieldValue.arrayRemove([uid]),
                        }, SetOptions(merge: true));
                      },
                      child: const Text('Unblock'),
                    ),
                  );
                },
              );
            }).toList(),
          );
        },
      ),
    );
  }
}

// ================================================================ Notifications

class NotificationSettingsPage extends StatelessWidget {
  const NotificationSettingsPage({super.key});

  Future<void> _set(String key, bool value) {
    return _myRef().set({
      'notifPrefs': {key: value},
    }, SetOptions(merge: true));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Notifications')),
      body: _MyDocBuilder(
        builder: (context, me) {
          final prefs = Map<String, dynamic>.from((me['notifPrefs'] as Map?) ?? {});
          bool on(String key) => prefs[key] != false;
          return ListView(
            children: [
              _section(context, 'IN-APP ALERTS'),
              SwitchListTile(
                secondary: const Icon(Icons.chat_bubble_outline),
                title: const Text('Message alerts'),
                subtitle: const Text('Show a banner for new messages'),
                value: on('banner'),
                onChanged: (v) => _set('banner', v),
              ),
              SwitchListTile(
                secondary: const Icon(Icons.group_outlined),
                title: const Text('Group alerts'),
                subtitle: const Text('Show a banner for group messages'),
                value: on('groups'),
                onChanged: (v) => _set('groups', v),
              ),
              SwitchListTile(
                secondary: const Icon(Icons.person_add_alt_outlined),
                title: const Text('Contact request alerts'),
                value: on('requests'),
                onChanged: (v) => _set('requests', v),
              ),
              SwitchListTile(
                secondary: const Icon(Icons.volume_up_outlined),
                title: const Text('Alert sound'),
                value: on('sound'),
                onChanged: (v) => _set('sound', v),
              ),
              Padding(
                padding: const EdgeInsets.all(20),
                child: Text(
                  'To mute a single chat or group, open it and choose Mute from the menu.\n\n'
                  'Alerts are shown while $kAppName is open. Notifications when the app is closed need a push notification server, which is not set up yet.',
                  style: TextStyle(color: subtleColor(context), fontSize: 13),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

// ================================================================ Wallpaper

class WallpaperPage extends StatelessWidget {
  const WallpaperPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Chat wallpaper')),
      body: _MyDocBuilder(
        builder: (context, me) {
          final int selected = (me['wallpaper'] as num?)?.toInt() ?? 0;
          return GridView.builder(
            padding: const EdgeInsets.all(16),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 0.62,
            ),
            itemCount: kWallpapers.length + 1,
            itemBuilder: (context, index) {
              final bool isSelected = index == selected;
              return GestureDetector(
                onTap: () {
                  _myRef().set({'wallpaper': index}, SetOptions(merge: true));
                },
                child: Container(
                  decoration: wallpaperDecoration(context, index).copyWith(
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: isSelected ? kPrimary : Colors.transparent,
                      width: 3,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: index == 0
                      ? Text(
                          'Default',
                          style: TextStyle(color: subtleColor(context)),
                        )
                      : (isSelected
                          ? const Icon(Icons.check_circle, color: Colors.white, size: 32)
                          : null),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

// ================================================================ Account

class AccountPage extends StatefulWidget {
  const AccountPage({super.key});

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  final User user = FirebaseAuth.instance.currentUser!;
  final TextEditingController currentController = TextEditingController();
  final TextEditingController newController = TextEditingController();
  final TextEditingController confirmController = TextEditingController();
  final TextEditingController deleteController = TextEditingController();
  bool busy = false;

  @override
  void dispose() {
    currentController.dispose();
    newController.dispose();
    confirmController.dispose();
    deleteController.dispose();
    super.dispose();
  }

  Future<void> reauth(String password) async {
    final cred = EmailAuthProvider.credential(email: user.email ?? '', password: password);
    await user.reauthenticateWithCredential(cred);
  }

  Future<void> resendVerification() async {
    try {
      await user.sendEmailVerification();
      if (mounted) showSnack(context, 'Verification email sent to ${user.email}');
    } catch (error) {
      if (mounted) showSnack(context, authErrorMessage(error));
    }
  }

  Future<void> refreshVerification() async {
    try {
      await user.reload();
      if (mounted) setState(() {});
    } catch (error) {
      if (mounted) showSnack(context, authErrorMessage(error));
    }
  }

  Future<void> changePassword() async {
    final String current = currentController.text;
    final String next = newController.text;
    if (current.isEmpty) {
      showSnack(context, 'Enter your current password');
      return;
    }
    if (next.length < 6) {
      showSnack(context, 'New password must be at least 6 characters');
      return;
    }
    if (next != confirmController.text) {
      showSnack(context, 'Passwords do not match');
      return;
    }
    setState(() => busy = true);
    try {
      await reauth(current);
      await user.updatePassword(next);
      currentController.clear();
      newController.clear();
      confirmController.clear();
      if (mounted) showSnack(context, 'Password changed');
    } catch (error) {
      if (mounted) showSnack(context, authErrorMessage(error));
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> deleteAccount() async {
    final String password = deleteController.text;
    if (password.isEmpty) {
      showSnack(context, 'Enter your password to confirm');
      return;
    }
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Delete account?'),
          content: const Text(
            'Your profile will be permanently deleted. This cannot be undone.',
          ),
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
    if (ok != true) return;

    setState(() => busy = true);
    try {
      await reauth(password);
      final db = FirebaseFirestore.instance;
      final snap = await db.collection('users').doc(user.uid).get();
      final String username = (snap.data()?['username'] as String?) ?? '';
      if (username.isNotEmpty) {
        await db.collection('usernames').doc(username).delete();
      }
      await db.collection('users').doc(user.uid).delete();
      await user.delete();
      if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
    } catch (error) {
      if (mounted) {
        setState(() => busy = false);
        showSnack(context, authErrorMessage(error));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool verified = user.emailVerified;
    return Scaffold(
      appBar: AppBar(title: const Text('Account')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          _section(context, 'EMAIL'),
          ListTile(
            leading: Icon(
              verified ? Icons.verified : Icons.mark_email_unread_outlined,
              color: verified ? kOnline : Colors.orange,
            ),
            title: Text(user.email ?? ''),
            subtitle: Text(verified ? 'Verified' : 'Not verified yet'),
          ),
          if (!verified)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 46)),
                      onPressed: resendVerification,
                      child: const Text('Resend email'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 46)),
                      onPressed: refreshVerification,
                      child: const Text("I've verified"),
                    ),
                  ),
                ],
              ),
            ),
          _section(context, 'CHANGE PASSWORD'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              children: [
                TextField(
                  controller: currentController,
                  obscureText: true,
                  decoration: authDecoration('Current password', Icons.lock_outline),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: newController,
                  obscureText: true,
                  decoration: authDecoration('New password', Icons.lock_reset),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: confirmController,
                  obscureText: true,
                  decoration: authDecoration('Confirm new password', Icons.lock_reset),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: busy ? null : changePassword,
                  child: const Text('Change password'),
                ),
              ],
            ),
          ),
          _section(context, 'DANGER ZONE'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              children: [
                TextField(
                  controller: deleteController,
                  obscureText: true,
                  decoration: authDecoration('Password (to confirm)', Icons.lock_outline),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.red,
                    side: const BorderSide(color: Colors.red),
                  ),
                  onPressed: busy ? null : deleteAccount,
                  icon: const Icon(Icons.delete_forever),
                  label: const Text('Delete my account'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ================================================================ Starred

class StarredPage extends StatelessWidget {
  const StarredPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Starred messages')),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _myRef().collection('starred').snapshots(),
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(child: Text('Something went wrong:\n${snap.error}'));
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final docs = snap.data!.docs.toList();
          docs.sort((a, b) => ((b.data()['starredAt'] as num?) ?? 0)
              .compareTo((a.data()['starredAt'] as num?) ?? 0));
          if (docs.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  'No starred messages.\nPress and hold a message, then tap Star.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: subtleColor(context)),
                ),
              ),
            );
          }
          return ListView.separated(
            itemCount: docs.length,
            separatorBuilder: (context, index) => const Divider(indent: 72),
            itemBuilder: (context, index) {
              final d = docs[index];
              final data = d.data();
              return ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFFFFF3C4),
                  child: Icon(Icons.star, color: Colors.amber),
                ),
                title: Text(
                  (data['preview'] as String?) ?? '',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  '${(data['senderName'] as String?) ?? ''}  ·  ${formatChatListTime((data['ts'] as num?)?.toInt() ?? 0)}',
                ),
                trailing: IconButton(
                  icon: const Icon(Icons.star_border),
                  tooltip: 'Remove star',
                  onPressed: () => d.reference.delete(),
                ),
                onTap: () {
                  final bool isGroup = data['isGroup'] == true;
                  final String topic = (data['topicId'] as String?) ?? '';
                  Navigator.push(context, MaterialPageRoute(builder: (context) {
                    return isGroup
                        ? ChatPage(
                            groupId: data['chatId'] as String,
                            topicId: topic.isEmpty ? null : topic,
                          )
                        : ChatPage(otherUid: data['otherUid'] as String);
                  }));
                },
              );
            },
          );
        },
      ),
    );
  }
}

// ================================================================ My QR

class MyQrPage extends StatelessWidget {
  const MyQrPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('My QR code')),
      body: _MyDocBuilder(
        builder: (context, me) {
          final String addaId = (me['addaId'] as String?) ?? '';
          final String username = (me['username'] as String?) ?? '';
          final String name = displayNameOf(me);
          if (addaId.isEmpty) {
            return const Center(child: Text('Your Adda ID is being created...'));
          }
          return Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  UserAvatar(name: name, photo: me['photo'] as String?, radius: 36),
                  const SizedBox(height: 12),
                  Text(
                    name,
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                  ),
                  if (username.isNotEmpty)
                    Text('@$username', style: TextStyle(color: subtleColor(context))),
                  const SizedBox(height: 24),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: QrImageView(
                      data: 'adda://user/$addaId',
                      version: QrVersions.auto,
                      size: 220,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'Adda ID',
                    style: TextStyle(color: subtleColor(context)),
                  ),
                  Text(
                    addaId,
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 3,
                    ),
                  ),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: addaId));
                      showSnack(context, 'Adda ID copied');
                    },
                    icon: const Icon(Icons.copy),
                    label: const Text('Copy Adda ID'),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Friends can add you with this Adda ID, your username or phone number.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: subtleColor(context), fontSize: 13),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

// ================================================================ Help / About

class HelpPage extends StatelessWidget {
  const HelpPage({super.key});

  @override
  Widget build(BuildContext context) {
    const faqs = [
      [
        'How do I add a friend?',
        'Go to Contacts, tap "Add new contact" and enter their phone number, username, Adda ID or email. They will get a request to accept.',
      ],
      [
        'How do I send a voice message?',
        'Open a chat. When the message box is empty, tap the microphone button, speak, then tap send.',
      ],
      [
        'How do I delete a message?',
        'Press and hold the message. Choose "Delete for me" or (for your own messages) "Delete for everyone".',
      ],
      [
        'What are disappearing messages?',
        'Open a chat menu and choose Disappearing messages. New messages will vanish after the time you pick.',
      ],
      [
        'How do Topics work in a group?',
        'A group admin can turn on Topics in Group info. The group then shows a General chat and separate topics. Anyone can create a topic; admins can edit, pin, close or delete topics.',
      ],
      [
        'How do I set a nickname or change a contact name?',
        'In a group, open Group info and tap "My nickname" (admins can long-press a member). To rename a contact, open their profile and tap "Edit name". Only you see the name you set.',
      ],
      [
        'Who can see my stories?',
        'Only your contacts. You can also hide a story from selected contacts when you post it. Stories disappear after 24 hours.',
      ],
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Help & support')),
      body: ListView(
        children: faqs.map((f) {
          return ExpansionTile(
            title: Text(f[0], style: const TextStyle(fontWeight: FontWeight.w600)),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            expandedAlignment: Alignment.centerLeft,
            children: [Text(f[1], style: TextStyle(color: subtleColor(context)))],
          );
        }).toList(),
      ),
    );
  }
}

class _Developer {
  final String name;
  final String studentId;
  final String email;
  final String photo;

  const _Developer({
    required this.name,
    required this.studentId,
    required this.email,
    required this.photo,
  });
}

const List<_Developer> _developers = [
  _Developer(
    name: 'Grantha Saha',
    studentId: '2305010',
    email: '2305010@uftb.ac.bd',
    photo: 'assets/images/developers/grantha_saha.jpg',
  ),
  _Developer(
    name: 'MD. Mahedi Rabbi Jim',
    studentId: '2305027',
    email: '2305027@uftb.ac.bd',
    photo: 'assets/images/developers/mahedi_rabbi_jim.jpg',
  ),
  _Developer(
    name: 'Sajib Das',
    studentId: '2305029',
    email: '2305029@uftb.ac.bd',
    photo: 'assets/images/developers/sajib_das.jpg',
  ),
];

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  static const List<List<Object>> _features = [
    [Icons.chat_bubble_outline, 'Private messaging'],
    [Icons.groups_outlined, 'Group conversations'],
    [Icons.photo_camera_outlined, 'Photo and voice message sharing'],
    [Icons.reply_all_outlined, 'Message replies and reactions'],
    [Icons.circle_outlined, 'Online status and last seen'],
    [Icons.contacts_outlined, 'Contact management'],
    [Icons.privacy_tip_outlined, 'Privacy settings'],
    [Icons.dark_mode_outlined, 'Light and dark themes'],
  ];

  Future<void> _sendMail(BuildContext context, String email) async {
    try {
      final bool opened = await launchUrl(Uri(scheme: 'mailto', path: email));
      if (opened) return;
    } catch (_) {
      // email app na thakle niche-r fallback kaj korbe
    }
    await Clipboard.setData(ClipboardData(text: email));
    if (context.mounted) showSnack(context, 'Email address copied: $email');
  }

  Widget _heading(BuildContext context, String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 28, 4, 12),
      child: Text(
        text,
        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
      ),
    );
  }

  Widget _hero(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(24, 32, 24, 28),
      decoration: BoxDecoration(
        gradient: kGradient,
        borderRadius: BorderRadius.circular(28),
        boxShadow: const [
          BoxShadow(
            color: Color(0x405B4BDB),
            blurRadius: 24,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(26),
            child: Image.asset('assets/images/logo.png', width: 88, height: 88),
          ),
          const SizedBox(height: 18),
          const Text(
            kAppName,
            style: TextStyle(
              fontSize: 38,
              fontWeight: FontWeight.w800,
              color: Colors.white,
              letterSpacing: 1,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Connect, Chat and Stay Together',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 16, color: Colors.white70),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
            decoration: BoxDecoration(
              color: const Color(0x33FFFFFF),
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Text(
              'Version 1.0.0',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Widget _featureTile(BuildContext context, IconData icon, String label, double width) {
    return Container(
      width: width,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: surfaceColor(context),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: tintColor(context),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 20, color: kPrimary),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Widget _developerCard(BuildContext context, _Developer dev) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: surfaceColor(context),
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 14,
            offset: Offset(0, 5),
          ),
        ],
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: Image.asset(
              dev.photo,
              width: 108,
              height: 136,
              fit: BoxFit.cover,
              alignment: Alignment.topCenter,
              errorBuilder: (context, error, stack) => Container(
                width: 108,
                height: 136,
                color: tintColor(context),
                child: const Icon(Icons.person, size: 48, color: kPrimary),
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  dev.name,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: tintColor(context),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.badge_outlined, size: 15, color: kPrimary),
                      const SizedBox(width: 6),
                      Text(
                        'Student ID: ${dev.studentId}',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: kPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => _sendMail(context, dev.email),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        const Icon(Icons.email_outlined, size: 16, color: kPrimary),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            dev.email,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              color: kPrimary,
                              decoration: TextDecoration.underline,
                              decorationColor: kPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final double tileWidth = (MediaQuery.of(context).size.width - 40 - 12) / 2;

    return Scaffold(
      appBar: AppBar(title: const Text('About $kAppName')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        children: [
          FadeSlideIn(child: _hero(context)),
          _heading(context, 'About $kAppName'),
          Text(
            '$kAppName – Connect, Chat and Stay Together',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          Text(
            '$kAppName is a modern real-time messaging application designed to make communication simple, fast, and convenient. It allows users to connect with friends, family, and other people through private and group conversations.',
            style: TextStyle(fontSize: 14.5, height: 1.5, color: subtleColor(context)),
          ),
          const SizedBox(height: 10),
          Text(
            'With $kAppName, users can exchange messages, share photos and voice messages, create group conversations, and stay connected with their contacts through a simple and user-friendly interface.',
            style: TextStyle(fontSize: 14.5, height: 1.5, color: subtleColor(context)),
          ),
          _heading(context, 'What You Can Do with $kAppName'),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: _features
                .map((f) => _featureTile(context, f[0] as IconData, f[1] as String, tileWidth))
                .toList(),
          ),
          _heading(context, 'Meet the Developers'),
          Row(
            children: [
              const Icon(Icons.school_outlined, size: 18, color: kPrimary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  kUniversity,
                  style: TextStyle(fontSize: 13.5, color: subtleColor(context)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ..._developers.map(
            (dev) => Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: FadeSlideIn(
                delayMs: 120 * _developers.indexOf(dev),
                child: _developerCard(context, dev),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Center(
            child: Text(
              '© 2026 $kAppName. All Rights Reserved.',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: subtleColor(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
