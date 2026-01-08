import 'package:flutter/material.dart';
import 'ui/home_screen.dart';
import 'ui/live_screen.dart';
import 'ui/summary_screen.dart';

void main() {
  runApp(const PocketCoachApp());
}

class PocketCoachApp extends StatelessWidget {
  const PocketCoachApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Pocket Coach',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
        useMaterial3: true,
      ),
      initialRoute: '/',
      routes: {
        '/': (context) => const HomeScreen(),
        '/live': (context) {
          final args = ModalRoute.of(context)!.settings.arguments as String;
          return LiveScreen(activityType: args);
        },
        '/summary': (context) {
          final args = ModalRoute.of(context)!.settings.arguments as Map<String, dynamic>;
          return SummaryScreen(sessionData: args);
        },
      },
    );
  }
}