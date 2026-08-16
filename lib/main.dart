import 'package:flutter/material.dart';
import 'screens/login_screen.dart';
import 'screens/faculty_dashboard.dart';
import 'services/api_service.dart';

////////////////////////////////////////////////////////
/// MAIN ENTRY
////////////////////////////////////////////////////////

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  //////////////////////////////////////////////////////
  /// 🔁 SET DATABASE MODE HERE
  //////////////////////////////////////////////////////

  // 🌐 Use this for mobile / production
  //ApiService.isCloudMode = true;

  // 💻 Use this ONLY when testing local server
  //ApiService.isCloudMode = false;

  //////////////////////////////////////////////////////

  runApp(const MyApp());
}

////////////////////////////////////////////////////////
/// ROOT APP
////////////////////////////////////////////////////////

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: "Faculty Attendance System - iOS Test",
      debugShowCheckedModeBanner: false,

      //////////////////////////////////////////////////
      /// THEME
      //////////////////////////////////////////////////
      theme: ThemeData(
        useMaterial3: false,
        primaryColor: Colors.deepPurple,
        scaffoldBackgroundColor: const Color(0xFFF3F1F8),
      ),

      //////////////////////////////////////////////////
      /// BOOTSTRAP SCREEN
      //////////////////////////////////////////////////
      home: const AppBootstrap(),
    );
  }
}

////////////////////////////////////////////////////////
/// APP BOOTSTRAP (SESSION LOADER)
////////////////////////////////////////////////////////

class AppBootstrap extends StatefulWidget {
  const AppBootstrap({super.key});

  @override
  State<AppBootstrap> createState() => _AppBootstrapState();
}

class _AppBootstrapState extends State<AppBootstrap> {
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  //////////////////////////////////////////////////////
  /// INITIALIZE SESSION SAFELY
  //////////////////////////////////////////////////////

  Future<void> _initialize() async {
    try {
      await ApiService.loadSession();
    } catch (e) {
      debugPrint("Session load error: $e");
    }

    // 🔥 small delay improves stability on real devices
    await Future.delayed(const Duration(milliseconds: 300));

    if (!mounted) return;

    setState(() {
      _isLoading = false;
    });
  }

  //////////////////////////////////////////////////////
  /// BUILD
  //////////////////////////////////////////////////////

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(),
        ),
      );
    }

    // 🔥 SAFE LOGIN CHECK (VERY IMPORTANT)
    final loggedIn = ApiService.currentUser != null &&
        ApiService.currentUser!.trim().isNotEmpty;

    if (loggedIn) {
      return const FacultyDashboard();
    } else {
      return const LoginScreen();
    }
  }
}
