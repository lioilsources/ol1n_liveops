# ol1n_liveops — CLAUDE.md

Dart/Flutter package: review prompt, drop calendar, notification policy and
settings rows for ol1n apps (LIVEOPS plan §7–§9). Docs in Czech: `README.md`.

## Gate (before every push)
```bash
flutter analyze && flutter test && (cd example && flutter analyze && flutter test)
```

## Invariants
- The package never sends anything. Measuring only through the injected
  `LiveOpsMeter` (the app's `Telemetry.track`); nothing measured with `kids: true`.
- One dependency (`in_app_review`). No Firebase, no analytics SDK, no http client.
- Floor Dart 3.11.0 / Flutter 3.41.0, same as `ol1n_telemetry`.
- Review rules live in `decideReview` (pure) and are tested at every edge;
  never call the native dialog from a button.
- Event names must match `TelemetryDictionary.liveOps` in `ol1n_telemetry`.
- Public repo: no addresses, keys or local paths.
