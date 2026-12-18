import 'package:chatbook/register_page.dart';
import 'package:chatbook/utils.dart';
import 'package:chatbook/widgets.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final TextEditingController emailController = TextEditingController();
  final TextEditingController passController = TextEditingController();
  bool loading = false;
  bool hidePassword = true;

  @override
  void dispose() {
    emailController.dispose();
    passController.dispose();
    super.dispose();
  }

  Future<void> login() async {
    final String email = emailController.text.trim();
    final String password = passController.text;

    if (email.isEmpty || password.isEmpty) {
      showSnack(context, 'Please enter your email and password');
      return;
    }

    setState(() {
      loading = true;
    });

    try {
      await FirebaseAuth.instance
          .signInWithEmailAndPassword(email: email, password: password);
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

  Future<void> forgotPassword() async {
    final controller = TextEditingController(text: emailController.text.trim());
    final String? email = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Reset password'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                "Enter your account email. We'll send you a link to reset your password.",
                style: TextStyle(color: subtleColor(context), fontSize: 14),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: controller,
                autofocus: true,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  hintText: 'Email',
                  prefixIcon: Icon(Icons.email_outlined),
                ),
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
              child: const Text('Send link'),
            ),
          ],
        );
      },
    );
    if (email == null || email.isEmpty) return;
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
      if (mounted) showSnack(context, 'Reset link sent. Check your email (and spam folder).');
    } catch (error) {
      if (mounted) showSnack(context, authErrorMessage(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      title: 'Welcome back',
      subtitle: 'Log in to continue to $kAppName',
      children: loading
          ? const [
              SizedBox(height: 80),
              Center(child: CircularProgressIndicator()),
            ]
          : [
              TextField(
                controller: emailController,
                keyboardType: TextInputType.emailAddress,
                decoration: authDecoration('Email', Icons.email_outlined),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: passController,
                obscureText: hidePassword,
                decoration: authDecoration('Password', Icons.lock_outline).copyWith(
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
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: forgotPassword,
                  child: const Text('Forgot password?'),
                ),
              ),
              const SizedBox(height: 12),
              GradientButton(label: 'Log in', onPressed: login),
              const SizedBox(height: 26),
              Row(
                children: [
                  const Expanded(child: Divider()),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Text(
                      "Don't have an account?",
                      style: TextStyle(color: subtleColor(context), fontSize: 13),
                    ),
                  ),
                  const Expanded(child: Divider()),
                ],
              ),
              const SizedBox(height: 18),
              OutlinedButton(
                onPressed: () {
                  Navigator.push(context, MaterialPageRoute(builder: (context) {
                    return const RegistrationPage();
                  }));
                },
                child: const Text('Create account'),
              ),
            ],
    );
  }
}
