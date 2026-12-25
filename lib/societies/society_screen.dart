import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:lgu_one/utils/pull_to_refresh.dart';
import 'package:lgu_one/utils/web_layout.dart';
import 'society_card.dart';
import 'model.dart';

class SocietiesScreen extends StatefulWidget {
  const SocietiesScreen({super.key});

  @override
  State<SocietiesScreen> createState() => _SocietiesScreenState();
}

class _SocietiesScreenState extends State<SocietiesScreen> {
  final Query<Map<String, dynamic>> _query = FirebaseFirestore.instance
      .collection('societies')
      .orderBy('name');
  late Stream<QuerySnapshot<Map<String, dynamic>>> _stream = _query.snapshots();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text("LGU Societies")),

      body: PullToRefresh(
        fetch: () => fetchFresh(_query),
        onRefreshed: () => setState(() => _stream = _query.snapshots()),
        child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _stream,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return RefreshableCenter(
                child: Text('Unable to load societies: ${snapshot.error}'),
              );
            }
            if (snapshot.connectionState == ConnectionState.waiting &&
                !snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }

            final societies =
                snapshot.data?.docs.map(Society.fromDocument).toList() ??
                <Society>[];

            if (isWideWeb(context)) {
              return WebScrollPage(
                maxWidth: 1040,
                physics: const AlwaysScrollableScrollPhysics(),
                header: WebPageHeader(
                  icon: Icon(Icons.groups, color: theme.colorScheme.primary),
                  title: "Discover & Join Societies",
                  subtitle:
                      "Join student communities, events & opportunities at LGU",
                ),
                child: societies.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.all(32),
                        child: Center(
                          child: Text('No societies available yet.'),
                        ),
                      )
                    : GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        gridDelegate:
                            const SliverGridDelegateWithMaxCrossAxisExtent(
                              maxCrossAxisExtent: 500,
                              mainAxisExtent: 124,
                              crossAxisSpacing: 16,
                              mainAxisSpacing: 16,
                            ),
                        itemCount: societies.length,
                        itemBuilder: (context, i) => SocietyCard(
                          society: societies[i],
                          margin: EdgeInsets.zero,
                        ),
                      ),
              );
            }

            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        "Discover & Join Societies",
                        style: theme.textTheme.headlineMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        "Join student communities, events & opportunities at LGU",
                        style: theme.textTheme.bodyMedium,
                      ),
                    ],
                  ),
                ),
                if (societies.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: Text('No societies available yet.')),
                  )
                else
                  ...societies.map((society) => SocietyCard(society: society)),
              ],
            );
          },
        ),
      ),
    );
  }
}
