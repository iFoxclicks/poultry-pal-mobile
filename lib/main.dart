import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:firebase_core/firebase_core.dart';
import 'firebase_options.dart';
import 'config.dart';
import 'theme.dart';
import 'services/auth_provider.dart';
import 'services/push_notification_service.dart';
import 'screens/splash_screen.dart';

// Lets PushNotificationService (a plain static service, not a widget) show
// an in-app banner for foreground push messages — browsers never show a
// system notification for a message that arrives while the tab is visible,
// so this is the only way foreground pushes become visible to the user.
final GlobalKey<ScaffoldMessengerState> rootScaffoldMessengerKey =
    GlobalKey<ScaffoldMessengerState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  PushNotificationService.listenForegroundMessages();
  runApp(const JagadeeshPoultryApp());
}

class JagadeeshPoultryApp extends StatelessWidget {
  const JagadeeshPoultryApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => AuthProvider(),
      child: MaterialApp(
        title: AppConfig.appName,
        debugShowCheckedModeBanner: false,
        scaffoldMessengerKey: rootScaffoldMessengerKey,
        theme: buildAppTheme(),
        locale: const Locale('en', 'GB'),
        home: const SplashScreen(),
      ),
    );
  }
}