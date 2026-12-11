// The floor (Flutter 3.41) has no material_ui yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'liveops.dart';

/// Texts of the settings rows, in the app's language (from its ARB files).
class LiveOpsSettingsTexts {
  const LiveOpsSettingsTexts({
    required this.statistics,
    required this.statisticsHint,
    required this.rate,
    required this.contact,
    this.news,
  });

  /// "Anonymní statistiky".
  final String statistics;

  /// One line under it, e.g. "Anonymous usage counts, no identifier.
  /// olin.now/pulse".
  final String statisticsHint;

  /// "Ohodnotit appku".
  final String rate;

  /// "Napsat autorovi".
  final String contact;

  /// "Novinky"; null hides the row.
  final String? news;
}

/// The shared settings rows (LIVEOPS plan §7, §9): Anonymous statistics
/// switch, Rate the app (the store page, never the native dialog), Write to
/// the author, News. In a kids app, Rate and Write go through [parentGate].
///
/// The statistics switch belongs to `ol1n_telemetry`; pass its state and
/// setter (`Telemetry.isEnabled`, `Telemetry.setEnabled`). Hide it with
/// `statistics: null` in a build without measuring (`Telemetry.isConfigured`
/// is false) or in a kids app.
class LiveOpsSettingsRows extends StatefulWidget {
  const LiveOpsSettingsRows({
    super.key,
    required this.texts,
    required this.onContact,
    this.statistics,
    this.onStatisticsChanged,
    this.onNews,
    this.parentGate,
  });

  final LiveOpsSettingsTexts texts;
  final bool? statistics;
  final Future<void> Function(bool on)? onStatisticsChanged;

  /// Opens the e-mail (or contact page) of the author.
  final VoidCallback onContact;
  final VoidCallback? onNews;

  /// Required in a kids app; resolves true when the parent passed it.
  final Future<bool> Function(BuildContext context)? parentGate;

  @override
  State<LiveOpsSettingsRows> createState() => _LiveOpsSettingsRowsState();
}

class _LiveOpsSettingsRowsState extends State<LiveOpsSettingsRows> {
  late bool? _stats = widget.statistics;

  @override
  void didUpdateWidget(LiveOpsSettingsRows old) {
    super.didUpdateWidget(old);
    if (old.statistics != widget.statistics) _stats = widget.statistics;
  }

  Future<bool> _gate() async {
    final g = widget.parentGate;
    if (g != null) return g(context);
    return !Ol1nLiveOps.isKids;
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.texts;
    final stats = _stats;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (stats != null && widget.onStatisticsChanged != null)
          SwitchListTile(
            title: Text(t.statistics),
            subtitle: Text(t.statisticsHint),
            value: stats,
            onChanged: (on) async {
              setState(() => _stats = on);
              await widget.onStatisticsChanged!(on);
            },
          ),
        if (t.news != null && widget.onNews != null)
          ListTile(
            leading: const Icon(Icons.campaign_outlined),
            title: Text(t.news!),
            trailing: Ol1nLiveOps.isReady && Ol1nLiveOps.drops.hasNew
                ? const Badge(smallSize: 8)
                : null,
            onTap: widget.onNews,
          ),
        ListTile(
          leading: const Icon(Icons.star_outline),
          title: Text(t.rate),
          onTap: () async {
            if (await _gate()) await Ol1nLiveOps.review.openStorePage();
          },
        ),
        ListTile(
          leading: const Icon(Icons.mail_outline),
          title: Text(t.contact),
          onTap: () async {
            if (await _gate()) widget.onContact();
          },
        ),
      ],
    );
  }
}
