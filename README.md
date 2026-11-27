# EVE Profile Studio

A local macOS 14+ utility built with SwiftUI and AppKit. Save the account and character settings files as a named bundle, then apply it to any linked pilot in `settings_Default`. Names like `MacBook`, `iPad`, and `KyuconG27P` label snapshots in the app, not new launcher profiles.

## Build and run on Mac

Extract the archive and open the project folder in Terminal. Install Xcode or Command Line Tools for Xcode with Swift 5.9 or later. If you need the tools, run `xcode-select --install` and wait for the installation to finish ([Apple instructions](https://developer.apple.com/documentation/xcode/installing-the-command-line-tools)).

```bash
./build-app.sh
open "dist/EVE Profile Studio.app"
```

The script runs the tests, builds the app for the architecture of the current Mac, includes the prebuilt app icon, and signs the bundle locally with an ad hoc signature. The editable icon artwork is `Resources/AppIcon.svg`. To try the app without touching any EVE files, start it in demo mode:

```bash
open -n "dist/EVE Profile Studio.app" --args --demo
```

The demo creates a separate temporary folder with fictional pilots and bundles. It makes no network requests. You can also run it from the project folder with `swift run EVEProfileStudio --demo`.

## Interface language

The app uses the first supported language in your macOS language preferences (English or Russian) and falls back to English. Choose **EVE Profile Studio → Language** in the macOS menu bar to switch to **English**, **Russian**, or **System Language**. The app remembers your choice and updates its interface without restarting. Controls supplied by macOS itself, such as the standard parts of the file picker, can still follow the system language.

## Your first transfer

1. Before using the app with real files, back up the entire `settings_Default` folder in Finder. See [CCP’s macOS profile backup instructions](https://support.eveonline.com/hc/en-us/articles/5885278408860-Profile-Manager).
2. Quit all EVE clients normally and quit the launcher with `⌘Q`. If exactly one `settings_Default` folder is found under `~/Library/Application Support/CCP/EVE/`, the app connects it automatically. Otherwise, choose **Connect Default…** and select the Tranquility folder’s `settings_Default` directory.
3. Choose **Add Pilot**. Take a pre-launch snapshot, then launch only Pilot A with `Default`, log in, and configure the game. Quit the game and launcher, return to the app, and choose **Compare**. Confirm the `core_user` and `core_char` pair. If there is no unique match, try again or select the files manually if you know their IDs. Repeat for Pilot B. If B’s files do not exist yet, sign in with `Default` once first.
4. In the library, choose **Save from Default**, select A, and name the bundle `MacBook`. Choose **Apply to Default…** on its card, select B, and check the transfer diagram. Launch B with `Default` and compare the window layout, graphics, overview, and relevant filters.
5. To restore B’s previous files, quit EVE and the launcher, open **History & Restore**, and choose **Restore…** next to the relevant operation. The current files are backed up before the restore as well.

## What changes

- `core_user_<accountID>.dat`: shared settings for every pilot on the destination account who launches with the same `Default` profile.
- `core_char_<characterID>.dat`: settings for the selected pilot only. The app copies files byte for byte under the destination IDs without interpreting the settings. This automates the [manual two-file transfer](https://forums.eveonline.com/t/manually-copy-settings-between-characters-and-accounts/32704).
- Other launcher profiles, files for unrelated accounts, shared `Default` files such as `prefs.ini`, and launcher settings are not rewritten. Identical files are left alone. The app does not store server-side settings or guarantee identical window positions across different display resolutions.

The library, history, and recovery journal live in `~/Library/Application Support/EVE Profile Studio/`. Network lookups send only a character ID to the [public ESI](https://developers.eveonline.com/blog/explore-eves-data-using-the-esi-ui) and the [EVE Image Server](https://developers.eveonline.com/docs/services/image-server/). Settings files, account links, and backups are not uploaded. If a name is unavailable, enter it in the Add Pilot flow; initials are used when a portrait is unavailable.

## Recover an interrupted transfer

Do not restart EVE until recovery is complete. If you see **A Write Was Interrupted**, keep EVE and the launcher closed and choose **Recover Files**. The journal holds both versions of the file pair. The app refuses to overwrite external changes automatically; in that case, use **Export Backup…** to get the original `.dat` files and destination path. If you restore manually, save a separate copy of the current files first, copy the exported files to the original `settings_Default` folder, then choose **Recover Files** again to verify the state and clear the journal. Do not delete the app data folder before recovery.

## Verification

Run `swift test` to check transfers between accounts, isolation of unrelated files, library persistence, partial-write recovery, rejection of damaged bundles and symbolic links, and localization. The file operations are tested against temporary profiles; UI and live process detection require macOS. Verify the first transfer in the game client before relying on it.
