import 'package:chatbook/login_page.dart';
import 'package:chatbook/register_page.dart';
import 'package:chatbook/utils.dart';
import 'package:chatbook/widgets.dart';
import 'package:flutter/material.dart';

class WelcomePage extends StatelessWidget {
  const WelcomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final Color onSurface = Theme.of(context).colorScheme.onSurface;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(flex: 3),
              const FadeSlideIn(
                durationMs: 700,
                child: Center(child: GlowingLogo(size: 118)),
              ),
              const SizedBox(height: 30),
              FadeSlideIn(
                delayMs: 200,
                durationMs: 600,
                child: Text(
                  kAppName,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 46,
                    fontWeight: FontWeight.w800,
                    color: onSurface,
                    letterSpacing: 1.2,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              FadeSlideIn(
                delayMs: 320,
                durationMs: 600,
                child: Text(
                  kTagline,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 18, color: subtleColor(context)),
                ),
              ),
              const Spacer(flex: 4),
              FadeSlideIn(
                delayMs: 480,
                child: GradientButton(
                  label: 'Log in',
                  onPressed: () {
                    Navigator.push(context, MaterialPageRoute(builder: (context) {
                      return const LoginPage();
                    }));
                  },
                ),
              ),
              const SizedBox(height: 14),
              FadeSlideIn(
                delayMs: 560,
                child: OutlinedButton(
                  onPressed: () {
                    Navigator.push(context, MaterialPageRoute(builder: (context) {
                      return const RegistrationPage();
                    }));
                  },
                  child: const Text('Create account'),
                ),
              ),
              const SizedBox(height: 22),
              FadeSlideIn(
                delayMs: 680,
                child: Column(
                  children: [
                    Text(
                      'Developed by',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 11, color: subtleColor(context)),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      kCreditLine,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        color: onSurface.withAlpha(190),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }
}
