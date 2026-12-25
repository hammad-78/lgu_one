import 'package:flutter/material.dart';
import 'package:flutter_card_swiper/flutter_card_swiper.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lgu_one/utils/pull_to_refresh.dart';

void main() {
  Widget app({
    required Future<void> Function() fetch,
    required VoidCallback onRefreshed,
  }) => MaterialApp(
    home: Scaffold(
      body: PullToRefresh(
        fetch: fetch,
        onRefreshed: onRefreshed,
        child: const RefreshableCenter(child: Text('Nothing here')),
      ),
    ),
  );

  testWidgets('pulling down a short page fetches, then refreshes', (
    tester,
  ) async {
    final calls = <String>[];
    await tester.pumpWidget(
      app(
        fetch: () async => calls.add('fetch'),
        onRefreshed: () => calls.add('refreshed'),
      ),
    );

    await tester.fling(find.text('Nothing here'), const Offset(0, 300), 1000);
    await tester.pumpAndSettle();

    expect(calls, ['fetch', 'refreshed']);
  });

  testWidgets('a failed fetch keeps the page and says so', (tester) async {
    var refreshed = false;
    await tester.pumpWidget(
      app(
        fetch: () async => throw Exception('offline'),
        onRefreshed: () => refreshed = true,
      ),
    );

    await tester.fling(find.text('Nothing here'), const Offset(0, 300), 1000);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    expect(refreshed, isFalse);
    expect(find.text('Nothing here'), findsOneWidget);
    expect(find.textContaining('Could not refresh'), findsOneWidget);

    // Let the message time out.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  // The Venture Hub deck: swipe cards filling a page that can be pulled.
  for (final lines in [1, 200]) {
    testWidgets('swipe cards still swipe and can be pulled ($lines lines)', (
      tester,
    ) async {
      var refreshed = 0;
      var swiped = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PullToRefresh(
              fetch: () async {},
              onRefreshed: () => refreshed++,
              includeNested: true,
              child: LayoutBuilder(
                builder: (context, constraints) => SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  child: SizedBox(
                    height: constraints.maxHeight,
                    child: CardSwiper(
                      cardsCount: 3,
                      allowedSwipeDirection:
                          const AllowedSwipeDirection.symmetric(
                            horizontal: true,
                          ),
                      onSwipe: (_, _, _) {
                        swiped++;
                        return true;
                      },
                      cardBuilder: (_, i, _, _) => Card(
                        child: SingleChildScrollView(
                          child: Text('card $i\n' * lines),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.flingFrom(const Offset(80, 60), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();
      expect(refreshed, 1);
      expect(swiped, 0);

      await tester.flingFrom(const Offset(80, 60), const Offset(500, 0), 1000);
      await tester.pumpAndSettle();
      expect(swiped, 1);
      expect(refreshed, 1);
    });
  }
}
