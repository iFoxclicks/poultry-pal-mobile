import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:firebase_core/firebase_core.dart';
import 'firebase_options.dart';
import 'config.dart';
import 'theme.dart';
import 'services/auth_provider.dart';
import 'services/push_notification_service.dart';
import 'screens/splash_screen.dart';
import 'screens/drafts/drafts_screen.dart';
import 'screens/auth/login_screen.dart';
import 'services/api_client.dart';
import 'services/draft_queue.dart';
import 'widgets/draft_sync_banner.dart';

// Lets PushNotificationService (a plain static service, not a widget) show
// an in-app banner for foreground push messages — browsers never show a
// system notification for a message that arrives while the tab is visible,
// so this is the only way foreground pushes become visible to the user.
final GlobalKey<ScaffoldMessengerState> rootScaffoldMessengerKey =
    GlobalKey<ScaffoldMessengerState>();

// Lets the draft banner (which sits above the Navigator) open the Drafts screen.
final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  PushNotificationService.listenForegroundMessages();
  runApp(const JegadeeshPoultryApp());
}

class JegadeeshPoultryApp extends StatefulWidget {
  const JegadeeshPoultryApp({super.key});

  @override
  State<JegadeeshPoultryApp> createState() => _JegadeeshPoultryAppState();
}

class _JegadeeshPoultryAppState extends State<JegadeeshPoultryApp> {
  late final DraftLifecycle _draftLifecycle;

  @override
  void initState() {
    super.initState();
    _draftLifecycle = DraftLifecycle(); // re-send drafts when the app comes back
    DraftQueue.delivered.addListener(_onDelivered);
    ApiClient.onUnauthorized = _onSessionEnded;
  }

  void _onSessionEnded() {
    final context = rootNavigatorKey.currentContext;
    if (context == null) return;
    final auth = context.read<AuthProvider>();
    // Not signed in yet (startup / login), or already handled.
    if (!auth.isLoggedIn) return;
    auth.logout(); // clears the user immediately, so this runs only once
    rootNavigatorKey.currentState?.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (_) => false,
    );
    rootScaffoldMessengerKey.currentState?.showSnackBar(
      const SnackBar(content: Text('Your session has ended. Please sign in again.')),
    );
  }

  void _onDelivered() {
    rootScaffoldMessengerKey.currentState?.showSnackBar(
      const SnackBar(content: Text('Your saved drafts were sent. Pull to refresh the list.')),
    );
  }

  @override
  void dispose() {
    DraftQueue.delivered.removeListener(_onDelivered);
    _draftLifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => AuthProvider(),
      child: MaterialApp(
        title: AppConfig.appName,
        debugShowCheckedModeBanner: false,
        scaffoldMessengerKey: rootScaffoldMessengerKey,
        navigatorKey: rootNavigatorKey,
        builder: (context, child) => DraftShell(
          onView: () => rootNavigatorKey.currentState?.push(
            MaterialPageRoute(builder: (_) => const DraftsScreen()),
          ),
          onMessage: (m) => rootScaffoldMessengerKey.currentState
              ?.showSnackBar(SnackBar(content: Text(m))),
          child: child ?? const SizedBox.shrink(),
        ),
        theme: buildAppTheme(),
        locale: const Locale('en', 'GB'),
        home: const SplashScreen(),
      ),
    );
  }
}