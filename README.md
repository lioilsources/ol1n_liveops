# ol1n_liveops

LiveOps pro Flutter appky ol1n (plán LIVEOPS §7–§9): žádost o hodnocení se
stejnými pravidly ve všech appkách, kalendář dropů se zamykáním podle data a
deep linky, politika lokálních notifikací a hotové řádky do Nastavení.

**Balíček sám nic neposílá.** Měření jde přes `ol1n_telemetry` appky
(`meter: Telemetry.track`), stav žije jen v zařízení. Jediná závislost je
`in_app_review`.

## Instalace

```yaml
dependencies:
  ol1n_liveops:
    git:
      url: https://github.com/lioilsources/ol1n_liveops.git
      ref: v0.1.0
```

Dolní mez stejná jako u `ol1n_telemetry`: Dart 3.11.0, Flutter 3.41.0.

## Rychlý start

```dart
await Ol1nLiveOps.init(LiveOpsConfig(
  app: 'papanek',                      // id z apps.yaml ve StoreMetrics = slug deep linku
  appVersion: kAppVersion,             // konstanta hlídaná testem proti pubspec.yaml
  appStoreId: '…',                     // číselné id v App Storu (stránka pro hodnocení)
  store: liveOpsStore,                 // stejný adaptér jako TelemetryStore
  kids: false,                         // kids: true z apps.yaml
  coreActionThreshold: 5,
  meter: Telemetry.track,              // jen se slovníkem TelemetryDictionary.liveOps(...)
  bundledCalendar: await rootBundle.loadString('assets/liveops.json'),
  notifier: myNotifier,                // volitelně, lokální notifikace
));

Ol1nLiveOps.coreAction('recipe_cooked');          // hlavní akce appky
Ol1nLiveOps.review.happyMoment('recipe_cooked');  // po animaci úspěchu
Ol1nLiveOps.review.negativeSignal('thumb_down');  // chyba, palec dolů, refund
Ol1nLiveOps.paywallView();
Ol1nLiveOps.paywallClosed();                      // zavřeno bez nákupu
Ol1nLiveOps.handleLink(uri, via: 'cpp');          // https://olin.now/<slug>/d/<drop>
```

Do slovníku měření appky patří:

```dart
common: {'tier': TelemetryLiveOps.tierProp},
events: {
  ...TelemetryDictionary.liveOps(
    coreActions: {'recipe_cooked'},
    moments: {'recipe_cooked'},
    drops: {'cukrovi-2026', 'velikonoce-2027'},
    notifications: true,
  ),
},
```

(`ol1n_telemetry` ≥ 0.2.0.) V dětské appce se přes balíček neměří nic.

## Žádost o hodnocení

`happyMoment` zavolá nativní dialog za 1,5 s jen tehdy, když platí všechno
najednou (čistá funkce `decideReview`, testy na každou hranu):

| Podmínka | Výchozí |
|---|---|
| dní s aktivitou | ≥ 3 |
| `coreAction` celkem | ≥ 5 (`coreActionThreshold`) |
| dní od instalace | ≥ 2 |
| délka relace (popředí) | ≥ 60 s |
| žádný `negativeSignal` | 14 dní |
| od poslední žádosti | ≥ 120 dní |
| žádostí za 365 dní | < 3 |
| po aktualizaci | až druhý aktivní den na nové verzi |
| po zavřeném paywallu | ne dřív než za 10 min |
| `kids: true` | jen s `parentZone: true` |

Odchod do pozadí, `negativeSignal` i `paywallClosed` čekající žádost zruší.
Řádek „Ohodnotit“ (`openStorePage`) otevírá vždy stránku ve storu, nikdy
dialog.

**Zakázáno v kódu i v review:** vlastní hvězdičkový dialog, předotázka „Líbí
se ti appka?“, odměna za hodnocení, tlačítko, které volá nativní dialog.

## Dropy

Kalendář `assets/liveops.json` se balí do každého releasu (obsah na 2
kvartály dopředu, zamčený datem). Volitelně se obnovuje z
`olin.now/liveops/<slug>.json` — appka stáhne soubor sama (statický GET, nic
se neodesílá) a předá ho `Ol1nLiveOps.drops.applyRemote(body, etag:)`.

```json
{"v": 1, "app": "papanek", "drops": [
  {"id": "velikonoce-2027", "kind": "content_pack",
   "start": "2027-03-08", "end": "2027-04-05", "preview_from": "2027-03-01",
   "min_app_version": "1.2.0", "product_id": "pack_velikonoce", "free_sampler": 5,
   "title": {"cs": "Velikonoční pečení"}, "body": {"cs": "…"}}
]}
```

- Fáze podle místního kalendářního dne: `hidden` → `preview` → `live` → `ended`.
- `needsUpdate(id)`: starší verze ukáže „Aktualizuj appku“ místo obsahu.
- `hasNew` / `isNew(id)` / `markSeen(id)`: odznak „Nové“; `drop_seen` jednou na drop.
- `opened(id, via)`: `drop_open` s `via` = `apple_event`, `cpp`, `play_promo`, `notif`, `card`, `web`.
- Vadná položka nebo cizí soubor se přeskočí, nikdy nespadne.

## Notifikace

Jen lokální, přes rozhraní `LiveOpsNotifier` (adaptér nad
`flutter_local_notifications` je v appce). O povolení se žádá až po první
`coreAction`, jednou; nejvýš jedna notifikace na drop a dvě za kalendářní
měsíc, v 10:00 v den startu. V dětské appce žádost jen z rodičovské zóny.

## Nastavení

`LiveOpsSettingsRows`: Anonymní statistiky (vypínač z `ol1n_telemetry`),
Novinky (s odznakem), Ohodnotit, Napsat autorovi. Texty dodává appka ze svých
ARB. V dětské appce jdou Ohodnotit a Napsat autorovi přes `parentGate`; bez
něj jsou zablokované.

## Co v 0.1.0 není

- Převzetí nákupu zahájeného ve storu (`PurchaseIntent`): `in_app_purchase`
  na StoreKit 2 ho neumí, vzor je nativní kód v MirrorBoothu
  (`AppDelegate.swift`). Přijde jako modul `store`.
- Widget celé obrazovky „Novinky“ a „Aktualizuj appku“ — appka si je skládá
  z `drops.visible`.

## Vývoj

```bash
flutter pub get && (cd example && flutter pub get)
flutter analyze
flutter test && (cd example && flutter test)
```
