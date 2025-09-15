import 'package:flutter/material.dart';
import 'package:tbd/screens/sos_screen.dart';
import 'home_screen.dart';
import 'id_screen.dart';
import 'profile_screen.dart';

class BottomNavMenu extends StatefulWidget {
  const BottomNavMenu({super.key});

  @override
  State<BottomNavMenu> createState() => _BottomNavMenuState();
}

class _BottomNavMenuState extends State<BottomNavMenu> {
  int _currentIndex = 0;

  final List<Widget> _pages = const [
    HomeScreen(),
    IdScreen(),
    ProfileScreen(),
    SosScreen(),
  ];

  // Palette to match your UI
  static const Color _barBg = Color(0xFF1A1D1A); // dark bar
  static const Color _mint = Color(
    0xFF597E52,
  ); // active icon/label (your green)
  static const Color _pageBg = Color(0xFF151515); // page background (optional)

  @override
  Widget build(BuildContext context) {
    final Color unselected = _mint.withOpacity(0.55);

    return Scaffold(
      backgroundColor: _pageBg,
      body: _pages[_currentIndex],

      // A subtle top shadow like the screenshot
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: _barBg,
          boxShadow: [
            BoxShadow(
              color: Colors.black54,
              blurRadius: 10,
              offset: Offset(0, -2),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: BottomNavigationBar(
            type: BottomNavigationBarType.fixed,
            backgroundColor: _barBg,
            elevation: 0,
            currentIndex: _currentIndex,
            onTap: (index) => setState(() => _currentIndex = index),

            // Mint green active; dim mint for others
            selectedItemColor: _mint,
            unselectedItemColor: unselected,
            showUnselectedLabels: true,

            // Compact labels like the mock
            selectedFontSize: 12,
            unselectedFontSize: 12,
            selectedLabelStyle: const TextStyle(fontWeight: FontWeight.w600),
            unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w500),

            // Slightly larger active icon for emphasis
            selectedIconTheme: const IconThemeData(size: 26),
            unselectedIconTheme: const IconThemeData(size: 24),

            items: const [
              BottomNavigationBarItem(
                icon: Icon(Icons.home_outlined),
                activeIcon: Icon(Icons.home),
                label: "Home",
              ),
              BottomNavigationBarItem(
                icon: Icon(Icons.badge_outlined),
                activeIcon: Icon(Icons.badge),
                label: "ID",
              ),
              BottomNavigationBarItem(
                icon: Icon(Icons.person_outline),
                activeIcon: Icon(Icons.person),
                label: "Profile",
              ),
              BottomNavigationBarItem(
                icon: Icon(
                  Icons.share_outlined,
                ), // if you prefer SOS icon, swap back below
                activeIcon: Icon(Icons.share),
                label: "Share",
              ),
              // If you want SOS as in your pages, use this item instead of Share:
              // BottomNavigationBarItem(
              //   icon: Icon(Icons.emergency_outlined),
              //   activeIcon: Icon(Icons.emergency),
              //   label: "SOS",
              // ),
            ],
          ),
        ),
      ),
    );
  }
}
