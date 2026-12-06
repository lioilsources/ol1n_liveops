/// Where the package keeps its few local values (review state, drop calendar
/// cache, notification counters). All keys start with `liveops_` and all
/// values are strings. Nothing here ever leaves the device.
///
/// Same shape as `TelemetryStore` in `ol1n_telemetry`, so one adapter over
/// `SharedPreferences` (or a file) serves both. Implementations may throw;
/// the package swallows every failure and carries on with defaults.
abstract interface class LiveOpsStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> remove(String key);
}

/// Keeps everything in memory. For tests and examples.
class MemoryLiveOpsStore implements LiveOpsStore {
  MemoryLiveOpsStore([Map<String, String>? initial]) : values = {...?initial};

  final Map<String, String> values;

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> remove(String key) async => values.remove(key);
}

/// The measuring hook: the app passes `Telemetry.track` when its telemetry
/// dictionary includes `TelemetryDictionary.liveOps(...)`, otherwise nothing.
typedef LiveOpsMeter = void Function(String event, Map<String, Object> props);

/// The device's local calendar day, as days since 1970-01-01 (the same
/// numbering as `TelemetryCalendar.day` in `ol1n_telemetry`).
int liveOpsDay(DateTime t) =>
    DateTime.utc(t.year, t.month, t.day).millisecondsSinceEpoch ~/
    Duration.millisecondsPerDay;
