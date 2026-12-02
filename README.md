# MERSAD Rider app

Standalone Flutter iOS/Android mobile application extracted from the verified MERSAD source release. This repository contains only the rider product pages and platform projects; the company website is a separate repository. Authentication, DTOs, API state and scene rendering are a self-contained snapshot here, with no sibling-directory or Git package dependency.

## Run

Use Flutter stable with Dart3.13 or compatible. From this directory:

```sh
flutter pub get
flutter run --target lib/main.dart --dart-define=API_BASE=http://YOUR_MAC.local:8765
```

Replace `YOUR_MAC.local` with the backend Mac's actual mDNS hostname. The phone/browser and backend must be able to reach each other on the same network; `127.0.0.1` is the default for same-machine development only. Keep the API port/base URL aligned with the backend. No account secrets are included. Backend source: [mersad-backend](https://github.com/MohamedKasabgy/mersad-backend).

The sole bootstrap role is `rider`; routes for `manager` and developer datasets are rejected. BLE/phone GPS, offline upload queue, profile photo and the existing native iOS biometric/keychain implementation are preserved. iOS signing/team configuration is local to your development environment and is not included.

## Verify

```sh
flutter analyze --no-pub
flutter test --no-pub
flutter build ios --release --no-codesign --target lib/main.dart --dart-define=API_BASE=http://YOUR_MAC.local:8765
```

No original-device flash backups, signed app, account data, recordings or database are included. Build and tool outputs are ignored. Design assets and font licenses are included with their source provenance; ownership/redistribution of project artwork must be respected.

## Fresh standalone verification

After this repository was separated: **53 tests passed**, covering fixed product routing, role rejection, authentication lifecycle and shared contracts. Login and the own product page were rendered at 320, 375, 414, 768, 1024, 1280 and 1440 px. `flutter analyze --no-pub` reported no issues. An unsigned iOS release build passed; it is not signed or install-ready. Android was not built.

See `VERIFICATION.json`, `SOURCE_PROVENANCE.json` and `SOURCE_INVENTORY.json` for exact scope and hashes. Existing hardware/golden acceptance from the combined project is not presented as post-split testing. Local build/test logs live under ignored `.validation/`.

## Team Demo

Check out the `demo` branch of the [backend](https://github.com/MohamedKasabgy/mersad-backend/tree/demo)
and run its `./run-demo.sh` as documented. On the phone, use a host that is
reachable from the phone's network.

```sh
flutter run --dart-define=MERSAD_DEMO=true --dart-define=API_BASE=http://your-mac.local:8767
```

Choose one of the five rider logins from the backend's private
`data/demo/accounts.json`. Open **Trips → New demo trip → Generate Route →
Start Trip**. Let the simulation run for 25 seconds to capture the full
speed, braking, and stop sequence. Tap **End Trip** to finish. Each rider
can repeat the scenario independently. The Demo build uses a distinct
API namespace and a separate local session key.

Flutter uses the configured signing team for physical iPhones. This
build uses the app's configured bundle ID. If you need both builds on
the same phone, first assign the Demo build a distinct bundle ID in Xcode.
