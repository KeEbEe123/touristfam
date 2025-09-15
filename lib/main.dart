import 'package:flutter/material.dart';
import 'package:tbd/screens/sos_screen.dart';
import 'screens/login_screen.dart';
import 'screens/onboarding_screen.dart';
import 'screens/bottom_nav_menu.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      initialRoute: '/login', // 🔹 login first
      routes: {
        '/login': (context) => LoginScreen(),
        '/onboarding': (context) => const OnboardingScreen(),
        '/home': (context) => const BottomNavMenu(),
        '/sos': (context) => const SosScreen(), // your bottom nav
      },
    );
  }
}
