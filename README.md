# TV Remote for iPhone

A native SwiftUI remote for Vizio SmartCast TVs, targeting iOS 17 and later. The iPhone pairs with the TV over the home network and sends commands directly. The app uses the iPhone Keychain to save the TV token and certificate.

## Run in Xcode

1. Open `VizioRemote.xcodeproj` on a Mac with Xcode 16 or newer.
2. Select the shared **VizioRemote** scheme. Under **Signing & Capabilities**, select your team and change the placeholder bundle identifier to one registered to that team.
3. Run on an iPhone on the same Wi-Fi as the TV. Accept the Local Network prompt, tap the TV card, enter the TV’s IPv4 address from its network settings, then request and enter the four-digit PIN. **Try demo mode** on the TV connection screen works without a physical TV.

The app tries SmartCast ports 7345 and 9000. If standby disconnects the TV from Wi-Fi, the TV may need Quick Start enabled to accept a power command. If the TV changes IP address or replaces its certificate, confirm the new address and pair again.

## App Store submission

Use the Xcode version and iOS SDK currently required by App Store Connect. A publisher with an Apple Developer Program membership needs to create the app record for the chosen bundle ID, capture App Store screenshots, provide the required privacy and support information, and archive and upload the signed build. Choose the Free price in App Store Connect when preparing the release.

For App Review, mention that **TV connection → Try demo mode** exposes the remote without a TV. Live pairing requires a compatible Vizio SmartCast TV on the same network. The app has no backend, analytics, or account signup. Commands and the PIN go directly to the TV on the local network, and the app saves authentication data on the device.

Before submission, verify the app on an iPhone and a physical SmartCast TV, including initial Local Network permission, pairing, reconnect after relaunch, power, and input selection.

## Build and upload without a Mac

The included GitHub Actions workflow compiles the iPhone target on a hosted Mac when pushed to the `main` branch. The workflow checks the real iOS target with signing disabled. The signed upload uses a separate manual run.

1. Create the iOS app record in [App Store Connect](https://appstoreconnect.apple.com/) with a registered bundle ID on the publishing team.
2. Create a team API key in App Store Connect with the access required to create or manage signing resources and upload builds. Configure an `app-store` environment under the private repository’s **Settings → Environments**. Add `APPLE_BUNDLE_ID`, `APPLE_TEAM_ID`, `APPLE_API_KEY_ID`, and `APPLE_API_ISSUER_ID` as environment variables, and save the contents of the downloaded `.p8` file as the `APPLE_API_KEY_P8` environment secret. Enter the key directly in GitHub.
3. In GitHub, open **Actions → iPhone build → Run workflow** and enable the upload option. The workflow compiles the app, archives it with Xcode automatic signing and uploads to App Store Connect. Any missing enrollment, signing permissions, or app configuration will appear in that run’s log.
4. After Apple processes the upload, use TestFlight for device checks, then assign the processed build to the App Store version and submit it for review. Set the price to Free.

The workflow stops at upload. Set up the App Store listing and submit it in App Store Connect.

## Personal installation with a free Apple account

The **iPhone personal install** GitHub Actions workflow produces a device `.ipa` without App Store signing. Download it from the run’s artifacts and use [SideStore](https://docs.sidestore.io/docs/installation/prerequisites) to sign it with your free Apple account and install it on your own iPhone. SideStore needs a computer for its initial setup. After setup, refresh the signing from SideStore on the iPhone before Apple’s seven-day personal provisioning expires.
