import 'package:chatbook/utils.dart';
import 'package:chatbook/widgets.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

class RegistrationPage extends StatefulWidget {
  const RegistrationPage({super.key});

  @override
  State<RegistrationPage> createState() => _RegistrationPageState();
}

class _RegistrationPageState extends State<RegistrationPage> {
  final TextEditingController nameController = TextEditingController();
  final TextEditingController usernameController = TextEditingController();
  final TextEditingController phoneController = TextEditingController();
  final TextEditingController emailController = TextEditingController();
  final TextEditingController passController = TextEditingController();
  bool loading = false;
  bool hidePassword = true;

  @override
  void dispose() {
    nameController.dispose();
    usernameController.dispose();
    phoneController.dispose();
    emailController.dispose();
    passController.dispose();
    super.dispose();
  }

  Future<void> register() async {
    final String name = nameController.text.trim();
    final String username =
        usernameController.text.trim().toLowerCase().replaceFirst('@', '');
    final String phone = phoneController.text.trim();
    final String email = emailController.text.trim();
    final String password = passController.text;

    if (name.isEmpty) {
      showSnack(context, 'Please enter your name');
      return;
    }
    if (!kUsernameRegex.hasMatch(username)) {
      showSnack(context,
          'Username must be 3-20 characters: letters, numbers or underscore');
      return;
    }
    if (!isValidPhone(phone)) {
      showSnack(context, 'Please enter a valid phone number');
      return;
    }
    if (email.isEmpty) {
      showSnack(context, 'Please enter your email address');
      return;
    }
    if (password.length < 6) {
      showSnack(context, 'Password must be at least 6 characters');
      return;
    }

    setState(() {
      loading = true;
    });

    try {
      final UserCredential cred = await FirebaseAuth.instance
          .createUserWithEmailAndPassword(email: email, password: password);
      final User user = cred.user!;

      try {
        await claimUsername(user.uid, username, null);
      } on AppException catch (error) {
        // Username nai, tai notun account ta muche dei
        await user.delete();
        if (!mounted) return;
        setState(() {
          loading = false;
        });
        showSnack(context, error.message);
        return;
      }

      try {
        await user.updateDisplayName(name);
        final int now = DateTime.now().millisecondsSinceEpoch;
        await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
          'uid': user.uid,
          'name': name,
          'username': username,
          'addaId': generateAddaId(),
          'phone': phone,
          'phoneKey': phoneKeyOf(phone),
          'email': email,
          'about': kDefaultAbout,
          'status': 'Available',
          'photo': '',
          'cover': '',
          'isOnline': true,
          'lastSeen': now,
          'createdAt': now,
        }, SetOptions(merge: true));
      } catch (_) {
        // Profile pore Home page nijei baniye nibe
      }

      try {
        await user.sendEmailVerification();
      } catch (_) {
        // verification email na gele pore Settings theke abar pathano jabe
      }

      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        loading = false;
      });
      showSnack(context, authErrorMessage(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      title: 'Create account',
      subtitle: 'Join $kAppName and start chatting',
      children: loading
          ? const [
              SizedBox(height: 80),
              Center(child: CircularProgressIndicator()),
            ]
          : [
              TextField(
                controller: nameController,
                textCapitalization: TextCapitalization.words,
                decoration: authDecoration('Your name', Icons.person_outline),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: usernameController,
                autocorrect: false,
                decoration: authDecoration('Username (e.g. grantha_s)', Icons.alternate_email),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: phoneController,
                keyboardType: TextInputType.phone,
                decoration: authDecoration(
                    'Phone number (e.g. 01712345678)', Icons.phone_outlined),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: emailController,
                keyboardType: TextInputType.emailAddress,
                decoration: authDecoration('Email', Icons.email_outlined),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: passController,
                obscureText: hidePassword,
                decoration: authDecoration(
                        'Password (6+ characters)', Icons.lock_outline)
                    .copyWith(
                  suffixIcon: IconButton(
                    icon: Icon(
                      hidePassword ? Icons.visibility_off : Icons.visibility,
                    ),
                    onPressed: () {
                      setState(() {
                        hidePassword = !hidePassword;
                      });
                    },
                  ),
                ),
              ),
              const SizedBox(height: 28),
              GradientButton(label: 'Create account', onPressed: register),
            ],
    );
  }
}
