import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

const String kAppName = 'Adda';
const String kTagline = 'Chat. Share. Connect.';
const String kCreditLine = 'Grantha Saha  ·  MD. Mahedi Rabbi Jim  ·  Sajib Das';
const String kUniversity = 'University of Frontier Technology, Bangladesh (UFTB)';

const Color kPrimary = Color(0xFF8B5CF6);
const Color kAccent = Color(0xFFC084FC);
const Color kOnline = Color(0xFF22C55E);
const String kDefaultAbout = 'Hey there! I am using $kAppName.';

const Color kBgDark = Color(0xFF05040F);
const Color kBgLight = Color(0xFFF5F1FF);

const LinearGradient kGradient = LinearGradient(
  colors: [Color(0xFFC06CFF), Color(0xFF6C4DFF)],
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
);

typedef MsgDoc = QueryDocumentSnapshot<Map<String, dynamic>>;

/// Ekhon kon chat khola ache (banner dekhabe na).
class AppState {
  static String? openChatId;
}

/// Light / dark mode. Default dark (glass design-er jonno).
final ValueNotifier<ThemeMode> themeModeNotifier =
    ValueNotifier<ThemeMode>(ThemeMode.dark);

bool isDark(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark;

// ---- glass palette

/// Chat-er pichone kichu thakbe na, aurora background dekha jabe.
Color chatBackground(BuildContext context) => Colors.transparent;

Color glassFill(BuildContext context) =>
    isDark(context) ? const Color(0x14FFFFFF) : const Color(0xB3FFFFFF);

Color glassFillStrong(BuildContext context) =>
    isDark(context) ? const Color(0x26FFFFFF) : const Color(0xE6FFFFFF);

Color glassBorder(BuildContext context) =>
    isDark(context) ? const Color(0x24FFFFFF) : const Color(0x2A8B5CF6);

/// Opaque surface (avatar border, panel, etc).
Color solidSurface(BuildContext context) =>
    isDark(context) ? const Color(0xFF15112B) : Colors.white;

Color surfaceColor(BuildContext context) => glassFill(context);

Color receivedBubbleColor(BuildContext context) =>
    isDark(context) ? const Color(0x1FFFFFFF) : const Color(0xE6FFFFFF);

Color bubbleTextColor(BuildContext context, bool isMe) {
  if (isMe) return Colors.white;
  return isDark(context) ? Colors.white : const Color(0xFF1B1633);
}

Color bubbleSubColor(BuildContext context, bool isMe) {
  if (isMe) return Colors.white70;
  return isDark(context) ? Colors.white54 : Colors.black45;
}

Color inputBarColor(BuildContext context) => glassFill(context);

Color subtleColor(BuildContext context) =>
    isDark(context) ? Colors.white60 : const Color(0xFF6B6785);

/// Unread / selected row-er pichone halka violet tint.
Color tintColor(BuildContext context) =>
    isDark(context) ? const Color(0x338B5CF6) : const Color(0x1A8B5CF6);

/// Glass card-er decoration (blur chhara, list row-er jonno).
BoxDecoration glassBox(
  BuildContext context, {
  double radius = 22,
  bool highlight = false,
}) {
  return BoxDecoration(
    color: highlight ? tintColor(context) : glassFill(context),
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(
      color: highlight ? const Color(0x558B5CF6) : glassBorder(context),
    ),
  );
}

/// Online ache kina (isOnline true ar lastSeen 130 second-er moddhe).
bool isOnlineNow(Map<String, dynamic>? user) {
  if (user == null || user['isOnline'] != true) return false;
  final lastSeen = user['lastSeen'];
  if (lastSeen is! num) return false;
  return DateTime.now().millisecondsSinceEpoch - lastSeen.toInt() < 130000;
}

const List<String> kTopicEmojis = [
  '💬', '📢', '🎮', '🎵', '📚', '💡', '🎉', '⚽', '🍕', '✈️', '💼', '❤️',
];

const List<Color> kTopicColors = [
  Color(0xFF8B5CF6),
  Color(0xFFEC4899),
  Color(0xFF0EA5E9),
  Color(0xFF10B981),
  Color(0xFFF59E0B),
  Color(0xFFEF4444),
];

const List<Color> _senderColors = [
  Color(0xFFE53935),
  Color(0xFF8E24AA),
  Color(0xFF3949AB),
  Color(0xFF00897B),
  Color(0xFFEF6C00),
  Color(0xFF6D4C41),
  Color(0xFF1E88E5),
];

Color senderColor(String uid) {
  return _senderColors[uid.hashCode.abs() % _senderColors.length];
}

/// Value Map hole Map, na hole null (type cast crash theke bachay).
Map<dynamic, dynamic>? asMap(Object? value) => value is Map ? value : null;

/// Topic list-e pin kora ache kina. Purono topic-e `pinned: true` thakte pare.
bool isTopicPinned(Map<String, dynamic> data) =>
    data['isPinned'] == true || data['pinned'] == true;

/// Duijon user-er jonno ekta common chat id (sorted, tai duijon-er kache ek-i).
String chatIdFor(String a, String b) {
  final ids = [a, b]..sort();
  return '${ids[0]}_${ids[1]}';
}

/// Phone number-er shudhu digit gulo.
String phoneDigits(String input) => input.replaceAll(RegExp(r'[^0-9]'), '');

/// Country code ba 0 jai hok, shesh 10 digit diye match kora hoy.
/// (01712345678 ar +8801712345678 duto-i 1712345678 hoy)
String phoneKeyOf(String input) {
  final d = phoneDigits(input);
  return d.length > 10 ? d.substring(d.length - 10) : d;
}

bool isValidPhone(String input) => phoneDigits(input).length >= 7;

String _two(int n) => n.toString().padLeft(2, '0');

String formatClock(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  final hour = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final suffix = d.hour >= 12 ? 'PM' : 'AM';
  return '$hour:${_two(d.minute)} $suffix';
}

String formatDuration(int seconds) {
  return '${seconds ~/ 60}:${_two(seconds % 60)}';
}

bool isSameDay(DateTime a, DateTime b) {
  return a.year == b.year && a.month == b.month && a.day == b.day;
}

String _dateText(DateTime d) => '${_two(d.day)}/${_two(d.month)}/${d.year}';

String formatChatListTime(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  final now = DateTime.now();
  if (isSameDay(d, now)) return formatClock(ms);
  if (isSameDay(d, now.subtract(const Duration(days: 1)))) return 'Yesterday';
  return _dateText(d);
}

String formatDayLabel(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  final now = DateTime.now();
  if (isSameDay(d, now)) return 'Today';
  if (isSameDay(d, now.subtract(const Duration(days: 1)))) return 'Yesterday';
  return _dateText(d);
}

String formatLastSeen(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  final now = DateTime.now();
  if (isSameDay(d, now)) return 'last seen today at ${formatClock(ms)}';
  if (isSameDay(d, now.subtract(const Duration(days: 1)))) {
    return 'last seen yesterday at ${formatClock(ms)}';
  }
  return 'last seen ${_dateText(d)}';
}

void showSnack(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

/// Ami je contact-er nam nijer moto kore save korechi (uid -> nam).
final Map<String, String> contactAliases = {};

/// Amar user document theke contact-er save kora nam gulo load kore.
void updateContactAliases(Map<String, dynamic>? me) {
  contactAliases.clear();
  final raw = me?['contactNames'];
  if (raw is Map) {
    raw.forEach((key, value) {
      if (value is String && value.trim().isNotEmpty) {
        contactAliases[key.toString()] = value.trim();
      }
    });
  }
}

/// User-er profile-er asol nam (save kora nam chhara).
String realNameOf(Map<String, dynamic>? data) {
  final name = (data?['name'] as String?)?.trim() ?? '';
  if (name.isNotEmpty) return name;
  final email = (data?['email'] as String?) ?? '';
  if (email.contains('@')) return email.split('@').first;
  return 'User';
}

/// User-er nam. Ami save kora nam dile seta, na hole profile-er nam.
String displayNameOf(Map<String, dynamic>? data) {
  final uid = data?['uid'];
  if (uid is String) {
    final alias = contactAliases[uid];
    if (alias != null && alias.isNotEmpty) return alias;
  }
  final name = (data?['name'] as String?)?.trim() ?? '';
  if (name.isNotEmpty) return name;
  final email = (data?['email'] as String?) ?? '';
  if (email.contains('@')) return email.split('@').first;
  return 'User';
}

String myDisplayName() {
  final User? user = FirebaseAuth.instance.currentUser;
  final String name = user?.displayName?.trim() ?? '';
  if (name.isNotEmpty) return name;
  return (user?.email ?? 'User').split('@').first;
}

/// Chat list-e dekhanor jonno message-er choto roop.
String previewOf(Map<String, dynamic> data) {
  if (data['deleted'] == true) return 'This message was deleted';
  switch ((data['type'] as String?) ?? 'text') {
    case 'image':
      return '📷 Photo';
    case 'audio':
      return '🎤 Voice message';
    default:
      return (data['text'] as String?) ?? '';
  }
}

String authErrorMessage(Object error) {
  if (error is FirebaseAuthException) {
    switch (error.code) {
      case 'invalid-email':
        return 'The email address is not valid.';
      case 'user-not-found':
      case 'wrong-password':
      case 'invalid-credential':
        return 'Email or password is wrong.';
      case 'email-already-in-use':
        return 'This email is already registered. Please log in.';
      case 'weak-password':
        return 'Password must be at least 6 characters.';
      case 'network-request-failed':
        return 'No internet connection.';
      case 'operation-not-allowed':
        return 'Email/Password login is not enabled in Firebase Console.';
      default:
        return error.message ?? error.code;
    }
  }
  return error.toString();
}

InputDecoration authDecoration(String label, IconData icon) {
  return InputDecoration(
    labelText: label,
    prefixIcon: Icon(icon),
  );
}

/// Chat input / search bar-er jonno border chhara decoration.
InputDecoration plainDecoration(String hint) {
  return InputDecoration(
    hintText: hint,
    filled: false,
    border: InputBorder.none,
    enabledBorder: InputBorder.none,
    focusedBorder: InputBorder.none,
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
  );
}

/// User-er profile document na thakle banay (ar Adda ID na thakle ekta dey).
Future<void> ensureUserProfile(User user) async {
  final ref = FirebaseFirestore.instance.collection('users').doc(user.uid);
  final snap = await ref.get();
  final existing = snap.data();

  if (snap.exists && existing?['uid'] != null) {
    if ((existing?['addaId'] as String?)?.isNotEmpty != true) {
      await ref.set({'addaId': generateAddaId()}, SetOptions(merge: true));
    }
    return;
  }

  final now = DateTime.now().millisecondsSinceEpoch;
  final data = <String, dynamic>{
    'uid': user.uid,
    'email': user.email ?? '',
    'about': kDefaultAbout,
    'photo': '',
    'addaId': generateAddaId(),
    'isOnline': true,
    'lastSeen': now,
    'createdAt': now,
  };
  final name = user.displayName;
  if (name != null && name.trim().isNotEmpty) {
    data['name'] = name.trim();
  }
  await ref.set(data, SetOptions(merge: true));
}

/// Group-e "X added Y" dhoroner system message.
Future<void> addSystemMessage(
  DocumentReference<Map<String, dynamic>> chatRef,
  String text,
) async {
  final int now = DateTime.now().millisecondsSinceEpoch;
  await chatRef.set(
    {
      'lastMessage': text,
      'lastMessageTime': now,
      'lastSenderId': 'system',
      'lastSenderName': '',
    },
    SetOptions(merge: true),
  );
  await chatRef.collection('messages').add({
    'senderId': 'system',
    'type': 'system',
    'text': text,
    'ts': now,
    'seenBy': <String>[],
  });
}


// ---------------------------------------------------------------- misc helpers

class AppException implements Exception {
  final String message;
  AppException(this.message);

  @override
  String toString() => message;
}

String get currentUid => FirebaseAuth.instance.currentUser?.uid ?? '';

const String _idChars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

/// 8 character-er unique Adda ID (jemon K7M2QX9A).
String generateAddaId() {
  final random = Random();
  return List.generate(8, (_) => _idChars[random.nextInt(_idChars.length)]).join();
}

final RegExp kUsernameRegex = RegExp(r'^[a-z0-9_]{3,20}$');

/// Username unique rakhar jonno `usernames/{name}` document-e daabi kora hoy.
Future<void> claimUsername(String uid, String username, String? oldUsername) async {
  final db = FirebaseFirestore.instance;
  await db.runTransaction((tx) async {
    final ref = db.collection('usernames').doc(username);
    final snap = await tx.get(ref);
    if (snap.exists && snap.data()?['uid'] != uid) {
      throw AppException('This username is already taken');
    }
    tx.set(ref, {'uid': uid});
    if (oldUsername != null && oldUsername.isNotEmpty && oldUsername != username) {
      tx.delete(db.collection('usernames').doc(oldUsername));
    }
    tx.set(db.collection('users').doc(uid), {'username': username}, SetOptions(merge: true));
  });
}

// ---------------------------------------------------------------- privacy

/// [key]: 'lastSeen' | 'online' | 'photo'. Value: everyone / contacts / nobody.
bool canSee(Map<String, dynamic>? owner, String key) {
  if (owner == null) return true;
  final privacy = owner['privacy'] as Map?;
  final String value = (privacy?[key] as String?) ?? 'everyone';
  if (value == 'everyone') return true;
  if (value == 'nobody') return false;
  return ((owner['contacts'] as List?) ?? const []).contains(currentUid);
}

String? visiblePhoto(Map<String, dynamic>? user) {
  if (user == null) return null;
  if (user['uid'] == currentUid) return user['photo'] as String?;
  return canSee(user, 'photo') ? (user['photo'] as String?) : null;
}

bool readReceiptsOn(Map<String, dynamic>? me) {
  final privacy = me?['privacy'] as Map?;
  return privacy?['readReceipts'] != false;
}

// ---------------------------------------------------------------- wallpapers

const List<List<Color>> kWallpapers = [
  [Color(0xFFFDE68A), Color(0xFFFCA5A5)],
  [Color(0xFFA5F3FC), Color(0xFFC4B5FD)],
  [Color(0xFFBBF7D0), Color(0xFF93C5FD)],
  [Color(0xFFFBCFE8), Color(0xFFFDE68A)],
  [Color(0xFF1E293B), Color(0xFF4C1D95)],
  [Color(0xFF0F172A), Color(0xFF134E4A)],
];

/// 0 = default, 1.. = [kWallpapers].
BoxDecoration wallpaperDecoration(BuildContext context, int index) {
  if (index <= 0 || index > kWallpapers.length) {
    return const BoxDecoration();
  }
  return BoxDecoration(
    gradient: LinearGradient(
      colors: kWallpapers[index - 1],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    ),
  );
}

String formatDisappear(int seconds) {
  if (seconds <= 0) return 'Off';
  if (seconds < 3600) return '${seconds ~/ 60} minute';
  if (seconds < 86400) return '${seconds ~/ 3600} hour';
  return '${seconds ~/ 86400} day';
}
