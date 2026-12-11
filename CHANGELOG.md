# Changelog

## 0.1.0

První verze podle plánu LIVEOPS §7–§9.

- `Ol1nLiveOps` (statické API): `init`, `coreAction`, `paywallView`,
  `paywallClosed`, `handleLink`.
- `LiveOpsReview`: `happyMoment`, `negativeSignal`, `openStorePage`;
  pravidla `ReviewRules` + čistá funkce `decideReview`.
- `DropCalendar`, `LiveOpsDrop`, `LiveOpsDrops`: zabalený + vzdálený
  kalendář, fáze podle data, `min_app_version`, odznak „Nové“, `parseDropLink`.
- `NotificationPolicy`, `LiveOpsNotifications`, rozhraní `LiveOpsNotifier`.
- `LiveOpsSettingsRows`: vypínač statistik, Novinky, Ohodnotit, Napsat autorovi.
- `LiveOpsStore` (`MemoryLiveOpsStore`), `LiveOpsMeter`.
