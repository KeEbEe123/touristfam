import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({Key? key}) : super(key: key);

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  // Use the singleton
  final GoogleSignIn _googleSignIn = GoogleSignIn.instance;

  bool _initialized = false;
  bool _isSigningIn = false;

  // For holding the user after sign-in
  GoogleSignInAccount? _currentUser;

  @override
  void initState() {
    super.initState();
    _initializeGoogleSignIn();
  }

  Future<void> _initializeGoogleSignIn() async {
    try {
      await _googleSignIn.initialize(
        // optionally pass clientId or serverClientId depending on platform
        // clientId: 'YOUR_CLIENT_ID.apps.googleusercontent.com',
        // serverClientId: 'SERVER_CLIENT_ID',
      );
      // Optionally listen to authentication events
      _googleSignIn.authenticationEvents.listen((event) {
        // handle events if needed
        // e.g., update UI if user signs in / out elsewhere
      });
      // silent/lightweight auth attempt
      _googleSignIn.attemptLightweightAuthentication();
      setState(() {
        _initialized = true;
      });
    } catch (e) {
      debugPrint('Error initializing GoogleSignIn: $e');
      // handle initialization error
    }
  }

  Future<void> _handleSignIn() async {
    if (!_initialized) {
      await _initializeGoogleSignIn();
    }

    setState(() {
      _isSigningIn = true;
    });

    try {
      // v7 uses authenticate()
      final GoogleSignInAccount account = await _googleSignIn.authenticate(
        // optionally give a hint about scopes
        scopeHint: <String>['email'],
      );
      // If sign-in succeeds:
      setState(() {
        _currentUser = account;
      });
      // Navigate to onboarding/home
      Navigator.pushReplacementNamed(context, '/onboarding');
    } on GoogleSignInException catch (e) {
      debugPrint('Google Sign-In failed: ${e.code.name}, ${e.description}');
      // show error UI / snackbar etc.
    } catch (e) {
      debugPrint('Unexpected error during Google Sign-In: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isSigningIn = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    const Color customGreen = Color(0xFF597e52);

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircleAvatar(
                  radius: 40,
                  backgroundColor: customGreen,
                  child: Icon(Icons.shield, color: Colors.black, size: 40),
                ),
                const SizedBox(height: 32),
                const Text(
                  "Welcome",
                  style: TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.bold,
                    color: customGreen,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  "Create your tourist safety account",
                  style: TextStyle(fontSize: 16, color: customGreen),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 48),
                _isSigningIn
                    ? const CircularProgressIndicator(
                      valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                    )
                    : ElevatedButton.icon(
                      onPressed:
                          () => Navigator.pushReplacementNamed(
                            context,
                            '/onboarding',
                          ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: customGreen,
                        minimumSize: const Size.fromHeight(50),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      icon: const Icon(Icons.login, color: Colors.black),
                      label: const Text(
                        "Sign in with Google",
                        style: TextStyle(fontSize: 16, color: Colors.black),
                      ),
                    ),
                const SizedBox(height: 24),
                const Text(
                  "By continuing, you agree to our terms of service\nand privacy policy",
                  style: TextStyle(fontSize: 12, color: customGreen),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
