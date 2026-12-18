import 'dart:convert';

import 'package:chatbook/utils.dart';
import 'package:chatbook/widgets.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

const List<String> kStatuses = [
  'Available',
  'Busy',
  'At school',
  'At work',
  'In a meeting',
  'Battery about to die',
  'Sleeping',
];

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final User user = FirebaseAuth.instance.currentUser!;
  final TextEditingController nameController = TextEditingController();
  final TextEditingController usernameController = TextEditingController();
  final TextEditingController aboutController = TextEditingController();
  final TextEditingController phoneController = TextEditingController();
  String oldUsername = '';
  String status = 'Available';
  String photo = '';
  String cover = '';
  String addaId = '';
  bool loading = true;
  bool saving = false;

  @override
  void initState() {
    super.initState();
    loadProfile();
  }

  @override
  void dispose() {
    nameController.dispose();
    usernameController.dispose();
    aboutController.dispose();
    phoneController.dispose();
    super.dispose();
  }

  Future<void> loadProfile() async {
    try {
      final doc =
          await FirebaseFirestore.instance.collection('users').doc(user.uid).get();
      final Map<String, dynamic>? data = doc.data();
      nameController.text = displayNameOf(data ?? {'email': user.email});
      oldUsername = (data?['username'] as String?) ?? '';
      usernameController.text = oldUsername;
      aboutController.text = (data?['about'] as String?) ?? kDefaultAbout;
      phoneController.text = (data?['phone'] as String?) ?? '';
      status = (data?['status'] as String?) ?? 'Available';
      photo = (data?['photo'] as String?) ?? '';
      cover = (data?['cover'] as String?) ?? '';
      addaId = (data?['addaId'] as String?) ?? '';
    } catch (error) {
      if (mounted) showSnack(context, error.toString());
    }
    if (!mounted) return;
    setState(() {
      loading = false;
    });
  }

  Future<String?> pickImage({required double size, required int quality}) async {
    try {
      final XFile? file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: size,
        maxHeight: size,
        imageQuality: quality,
      );
      if (file == null) return null;
      return base64Encode(await file.readAsBytes());
    } catch (error) {
      if (mounted) showSnack(context, error.toString());
      return null;
    }
  }

  Future<void> pickPhoto() async {
    final String? data = await pickImage(size: 300, quality: 60);
    if (data != null && mounted) {
      setState(() {
        photo = data;
      });
    }
  }

  Future<void> pickCover() async {
    final String? data = await pickImage(size: 900, quality: 55);
    if (data != null && mounted) {
      setState(() {
        cover = data;
      });
    }
  }

  Future<void> save() async {
    final String name = nameController.text.trim();
    final String username =
        usernameController.text.trim().toLowerCase().replaceFirst('@', '');
    final String phone = phoneController.text.trim();

    if (name.isEmpty) {
      showSnack(context, 'Name cannot be empty');
      return;
    }
    if (!kUsernameRegex.hasMatch(username)) {
      showSnack(context,
          'Username must be 3-20 characters: letters, numbers or underscore');
      return;
    }
    if (phone.isNotEmpty && !isValidPhone(phone)) {
      showSnack(context, 'Please enter a valid phone number');
      return;
    }

    setState(() {
      saving = true;
    });
    try {
      if (username != oldUsername) {
        await claimUsername(user.uid, username, oldUsername);
        oldUsername = username;
      }
      await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
        'uid': user.uid,
        'email': user.email ?? '',
        'name': name,
        'about': aboutController.text.trim(),
        'status': status,
        'phone': phone,
        'phoneKey': phoneKeyOf(phone),
        'photo': photo,
        'cover': cover,
      }, SetOptions(merge: true));
      await user.updateDisplayName(name);
      if (!mounted) return;
      showSnack(context, 'Profile saved');
      Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        saving = false;
      });
      showSnack(context, error.toString());
    }
  }

  Widget buildHeader() {
    return SizedBox(
      width: double.infinity,
      height: 210,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            bottom: 50,
            child: Container(
              decoration: BoxDecoration(
                gradient: cover.isEmpty ? kGradient : null,
                borderRadius: const BorderRadius.only(
                  bottomLeft: Radius.circular(28),
                  bottomRight: Radius.circular(28),
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: cover.isEmpty
                  ? null
                  : Base64Image(data: cover, fit: BoxFit.cover),
            ),
          ),
          Positioned(
            right: 16,
            top: 12,
            child: CircleAvatar(
              backgroundColor: Colors.black45,
              child: IconButton(
                icon: const Icon(Icons.photo_camera, color: Colors.white),
                tooltip: 'Change cover photo',
                onPressed: pickCover,
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Center(
              child: Stack(
                children: [
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: solidSurface(context),
                    ),
                    child: UserAvatar(
                      name: nameController.text,
                      photo: photo,
                      radius: 54,
                    ),
                  ),
                  Positioned(
                    right: 4,
                    bottom: 4,
                    child: CircleAvatar(
                      radius: 18,
                      backgroundColor: kPrimary,
                      child: IconButton(
                        padding: EdgeInsets.zero,
                        icon: const Icon(Icons.camera_alt,
                            color: Colors.white, size: 18),
                        onPressed: pickPhoto,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Edit profile')),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              child: Column(
                children: [
                  buildHeader(),
                  if (addaId.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(
                        'Adda ID: $addaId',
                        style: TextStyle(
                          color: subtleColor(context),
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1,
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextField(
                          controller: nameController,
                          textCapitalization: TextCapitalization.words,
                          onChanged: (_) => setState(() {}),
                          decoration: authDecoration('Name', Icons.person_outline),
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: usernameController,
                          autocorrect: false,
                          decoration: authDecoration('Username', Icons.alternate_email),
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: aboutController,
                          maxLines: 2,
                          decoration: authDecoration('Bio / About', Icons.info_outline),
                        ),
                        const SizedBox(height: 14),
                        DropdownButtonFormField<String>(
                          initialValue: kStatuses.contains(status) ? status : kStatuses.first,
                          decoration: authDecoration('Status', Icons.circle_outlined),
                          items: kStatuses
                              .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                              .toList(),
                          onChanged: (value) {
                            if (value != null) {
                              setState(() {
                                status = value;
                              });
                            }
                          },
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: phoneController,
                          keyboardType: TextInputType.phone,
                          decoration: authDecoration('Phone number', Icons.phone_outlined),
                        ),
                        const SizedBox(height: 14),
                        ListTile(
                          leading: const Icon(Icons.email_outlined),
                          title: Text(user.email ?? ''),
                          subtitle: const Text('Email'),
                        ),
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed: saving ? null : save,
                          child: Text(saving ? 'Saving...' : 'Save'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
