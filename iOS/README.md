# Claude Tasks for iPhone

An iPhone/iPad app plus Home Screen and Lock Screen widgets that show the Claude Code sessions
running on your Mac: **Needs you** (orange), **Working** (green), **Just finished** (blue, idle
under 15 minutes) and **Idle** (grey), the same groups as the Mac's floating panel.

Tapping a session row (in the app or the medium/large widget) opens
`https://claude.ai/code/<bridgeSessionId>`. Sessions without a `bridgeSessionId` open the app.

## How the data gets to the phone

Session data exists only on the Mac (`~/.claude/sessions/*.json`), so:

1. The Mac menu-bar app (`SessionStore.publishToWidget`, called only when the list changes, plus a
   10-minute heartbeat) writes the whole list as **one record in your CloudKit private database**
   (container `iCloud.local.claudetasksbar`, zone `ClaudeTasks`, record `current`).
   See `Sources/Shared/CloudSnapshot.swift` and `Sources/ClaudeTasksBar/CloudUploader.swift`.
2. The iPhone app fetches that record when it opens, every 30 s while on screen, and when a silent
   push from a CloudKit database subscription arrives. It caches it in the App Group container.
3. The widget fetches the record itself on each timeline refresh (iOS allows roughly every 15
   minutes) and falls back to the App Group cache when offline. The app also reloads the widget
   whenever it sees a change.

**Why CloudKit private database rather than an iCloud Drive file:** a single record fetched by id
needs no schema indexes, the widget extension can fetch it directly, a database subscription can
wake the phone on change, and there's no file-coordination or "file not downloaded yet" state to
deal with. The private database is readable only by your Apple ID. Nothing goes to a public
database, a web endpoint, or any third party. Session titles and folder paths stay in your iCloud.

**Without iCloud entitlements nothing happens on the Mac.** `CloudUploader` checks the running
app's code signature for the container entitlement before touching CloudKit (CloudKit would
otherwise crash the app), so the default ad-hoc `./build.sh` build behaves exactly as before.

## Requirements

- A **paid Apple Developer Program membership**. iCloud (CloudKit), App Groups and push
  notifications can't be used with a free Personal Team.
- Xcode 16 or later (the project uses folder-synchronised groups). iOS 17 or later on the phone.
- The same Apple ID signed in to iCloud on the Mac and the iPhone.

## Setup

### 1. Identifiers (developer.apple.com → Certificates, Identifiers & Profiles)

The project uses these ids. If any is already taken (ids are global), pick your own and change it
everywhere listed in the table.

| What | Id | Where it appears |
|---|---|---|
| iCloud container | `iCloud.local.claudetasksbar` | `Sources/Shared/CloudSnapshot.swift`, `iOS/Support/*.entitlements`, `build.sh` |
| App Group | `group.local.claudetasksbar` | `iOS/Common/SnapshotStore.swift`, `iOS/Support/*.entitlements` |
| iOS app | `local.claudetasksbar.ios` | project build settings |
| iOS widget | `local.claudetasksbar.ios.widget` | project build settings |
| Mac app | `local.claudetasksbar` | `build.sh` |

Capabilities each needs:

- **iOS app**: iCloud (CloudKit, container above), App Groups (group above), Push Notifications.
  Background Modes → Remote notifications is already set in `iOS/Support/App-Info.plist`.
- **iOS widget**: iCloud (CloudKit, same container), App Groups (same group).
- **Mac app**: iCloud (CloudKit, same container).

### 2. iPhone app: set the Team

1. Open `iOS/ClaudeTasks.xcodeproj`.
2. For **both** targets (`ClaudeTasks` and `ClaudeTasksWidget`) → *Signing & Capabilities* → pick
   your **Team**. With automatic signing Xcode registers the ids and group; in the iCloud capability, make sure
   the container `iCloud.local.claudetasksbar` is ticked (use **+** to create it if it isn't listed).
   (From the command line: `xcodebuild ... DEVELOPMENT_TEAM=ABCDE12345`.)
3. Run on your iPhone. Add the widget from the Home Screen (long-press → Edit → Add Widget →
   Claude Tasks) or the Lock Screen.

### 3. Mac app: turn on sync

The Mac app is built by `build.sh` without Xcode, so give it a provisioning profile by hand:

1. In the developer portal, enable iCloud → CloudKit with container `iCloud.local.claudetasksbar`
   on the App ID `local.claudetasksbar`, register this Mac as a device, and create a
   **macOS App Development** profile for that App ID. Download it.
2. Build with it (your Apple Development certificate must be in the keychain):

   ```bash
   MAC_PROFILE=~/Downloads/ClaudeTasksBar.provisionprofile TEAM_ID=ABCDE12345 ./build.sh install
   ```

   `build.sh` embeds the profile and signs the app with the CloudKit entitlements. Without
   `MAC_PROFILE` it builds exactly as before, with sync off.
3. Check Console.app for `ClaudeTasksBar:` messages if nothing arrives on the phone.

**Environments must match.** A development-signed Mac app writes to CloudKit's *Development*
environment, which is what a debug iPhone build from Xcode reads. If the iPhone app is a
TestFlight/App Store build (Production), build the Mac app with `CK_ENV=Production` (needs a
profile that allows it), and deploy the schema to Production in the CloudKit Console first.

## Building and trying it without an account

```bash
cd iOS
xcodebuild -project ClaudeTasks.xcodeproj -scheme ClaudeTasks \
  -destination 'platform=iOS Simulator,name=iPhone 16e' build
```

This builds for the Simulator with no Team. Without a signed-in iCloud account the app says so
instead of crashing. Debug builds accept a `-demo` launch argument that fills the app and the
widget with sample sessions (`xcrun simctl launch booted local.claudetasksbar.ios -demo`).

## Not verified

- **Real iCloud sync end to end** (Mac upload → CloudKit → phone, the silent push and the widget's
  own fetch) has not been run: it needs a paid account, signed builds and a device. Only the
  Simulator build, the app UI, the widget and the "not signed in to iCloud" path were checked.
- **Whether `https://claude.ai/code/<id>` opens the Claude iPhone app** is unverified. It depends
  on the Claude app claiming that path as a universal link. If it doesn't, the link opens in
  Safari. (Widget taps always open this app first, which then opens the link.)
- **How fresh the widget is**: iOS rations widget refreshes and silent pushes, so expect the
  widget to lag the Mac by minutes at times. The app is close to live while it's open.
