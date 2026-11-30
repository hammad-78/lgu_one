import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lgu_one/portal/portal_notifications.dart';
import 'package:lgu_one/portal/portal_shell.dart';
import 'package:lgu_one/theme.dart';

/// A section root screen, like the admin screens: AppBar with the portal's
/// leading button, and a way to open an inner screen.
class _Section extends StatelessWidget {
  final String name;
  const _Section(this.name);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(leading: portalMenuButton(context), title: Text(name)),
    body: Column(
      children: [
        TextButton(
          onPressed: () => PortalScope.maybeOf(context)!.select(1),
          child: const Text('open jobs'),
        ),
        TextButton(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => Scaffold(
                appBar: AppBar(title: const Text('Editor')),
                body: const Text('editor body'),
              ),
            ),
          ),
          child: Text('open $name editor'),
        ),
      ],
    ),
  );
}

void main() {
  late List<MethodCall> calls;

  setUp(() {
    calls = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          calls.add(call);
          return null;
        });
  });

  /// What the app last told Android: does Flutter handle back?
  bool? frameworkHandlesBack() {
    final last = calls.lastWhere(
      (c) => c.method == 'SystemNavigator.setFrameworkHandlesBack',
      orElse: () => const MethodCall('none'),
    );
    return last.method == 'none' ? null : last.arguments as bool;
  }

  bool appClosed() => calls.any((c) => c.method == 'SystemNavigator.pop');

  Future<void> pumpPortal(WidgetTester tester) async {
    // A phone-sized screen, so the drawer layout is used.
    tester.view.physicalSize = const Size(400, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);

    await tester.pumpWidget(
      InheritedThemeController(
        controller: ThemeController(),
        child: MaterialApp(
          home: PortalShell(
            title: 'Admin console',
            userName: 'Admin',
            userEmail: 'admin@example.com',
            onSignOut: () async {},
            sectionForAlert: (type) => type == 'admin_job_alert' ? 1 : null,
            destinations: [
              PortalDestination(
                icon: Icons.dashboard,
                label: 'Overview',
                builder: (_) => const _Section('Overview'),
              ),
              PortalDestination(
                icon: Icons.work,
                label: 'Jobs',
                builder: (_) => const _Section('Jobs'),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> pressBack(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  testWidgets('Android is told the app handles back', (tester) async {
    await pumpPortal(tester);
    expect(frameworkHandlesBack(), isTrue);

    await tester.tap(find.text('open jobs'));
    await tester.pumpAndSettle();
    expect(frameworkHandlesBack(), isTrue);
  });

  testWidgets('Overview has the menu, other sections a back arrow', (
    tester,
  ) async {
    await pumpPortal(tester);
    expect(find.byTooltip('Menu'), findsOneWidget);
    expect(find.byType(BackButton), findsNothing);

    await tester.tap(find.text('open jobs'));
    await tester.pumpAndSettle();
    expect(find.text('Jobs'), findsOneWidget);
    expect(find.byType(BackButton), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Menu'), findsOneWidget);
  });

  testWidgets('device back steps back before leaving the app', (tester) async {
    await pumpPortal(tester);
    await tester.tap(find.text('open jobs'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('open Jobs editor'));
    await tester.pumpAndSettle();
    expect(find.text('editor body'), findsOneWidget);

    await pressBack(tester); // editor -> Jobs
    expect(find.text('editor body'), findsNothing);
    expect(find.text('open Jobs editor'), findsOneWidget);
    expect(appClosed(), isFalse);

    await pressBack(tester); // Jobs -> Overview
    expect(find.byTooltip('Menu'), findsOneWidget);
    expect(appClosed(), isFalse);

    await pressBack(tester); // Overview -> leave
    expect(appClosed(), isTrue);
  });

  testWidgets('device back closes the drawer first', (tester) async {
    await pumpPortal(tester);
    await tester.tap(find.byTooltip('Menu'));
    await tester.pumpAndSettle();
    expect(find.text('Sign out'), findsOneWidget);

    await pressBack(tester);
    expect(find.text('Sign out'), findsNothing);
    expect(appClosed(), isFalse);
  });

  testWidgets('a tapped alert opens its section', (tester) async {
    await pumpPortal(tester);
    expect(find.text('Overview'), findsOneWidget);

    PortalNotifications.openedType.value = 'admin_job_alert';
    await tester.pumpAndSettle();
    expect(find.text('Jobs'), findsOneWidget);
    expect(PortalNotifications.openedType.value, isNull);

    // An alert type with no section leaves the portal where it is.
    PortalNotifications.openedType.value = 'something_else';
    await tester.pumpAndSettle();
    expect(find.text('Jobs'), findsOneWidget);
  });

  testWidgets('an alert tapped before the portal opened is not lost', (
    tester,
  ) async {
    PortalNotifications.openedType.value = 'admin_job_alert';
    await pumpPortal(tester);
    expect(find.text('Jobs'), findsOneWidget);
  });
}
