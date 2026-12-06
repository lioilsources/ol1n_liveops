// The floor (Flutter 3.41) has no material_ui yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ol1n_liveops/ol1n_liveops.dart';

const kAppVersion = '1.0.0';

/// In a real app: an adapter over SharedPreferences or a file, the same one
/// that serves `TelemetryStore`, and `meter: Telemetry.track`.
final liveOpsStore = MemoryLiveOpsStore();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Ol1nLiveOps.init(LiveOpsConfig(
    app: 'example',
    appVersion: kAppVersion,
    appStoreId: '000000000',
    store: liveOpsStore,
    bundledCalendar: await rootBundle.loadString('assets/liveops.json'),
    meter: (event, props) => debugPrint('liveops: $event $props'),
  ));
  runApp(const ExampleApp());
}

class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) =>
      const MaterialApp(title: 'ol1n_liveops', home: HomeScreen());
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _stats = true;
  String _last = '';

  @override
  Widget build(BuildContext context) {
    final drops = Ol1nLiveOps.drops.visible;
    return Scaffold(
      appBar: AppBar(title: const Text('ol1n_liveops')),
      body: ListView(
        children: [
          for (final d in drops)
            Card(
              child: ListTile(
                title: Text(d.titleIn('en') ?? d.id),
                subtitle: Text(d.bodyIn('en') ?? ''),
                trailing: Ol1nLiveOps.drops.isNew(d.id)
                    ? const Badge(label: Text('New'))
                    : null,
                onTap: () => setState(() => Ol1nLiveOps.drops.opened(d.id, 'card')),
              ),
            ),
          ListTile(
            title: const Text('Do the main thing'),
            subtitle: Text(_last),
            onTap: () {
              Ol1nLiveOps.coreAction('thing_done');
              // After the success animation: maybe ask for a review.
              final v = Ol1nLiveOps.review.happyMoment('thing_done');
              setState(() => _last = 'review: ${v.name}');
            },
          ),
          const Divider(),
          LiveOpsSettingsRows(
            texts: const LiveOpsSettingsTexts(
              statistics: 'Anonymous statistics',
              statisticsHint: 'Usage counts, no identifier. olin.now/pulse',
              rate: 'Rate the app',
              contact: 'Write to the author',
              news: 'News',
            ),
            statistics: _stats,
            onStatisticsChanged: (on) async => setState(() => _stats = on),
            onContact: () {},
            onNews: () {},
          ),
        ],
      ),
    );
  }
}
