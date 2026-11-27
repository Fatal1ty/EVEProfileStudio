<p align="center">
  <img src="Resources/AppIcon.svg" width="128" height="128" alt="EVE Profile Studio app icon">
</p>

<h1 align="center">EVE Profile Studio</h1>

<p align="center">
  Set up one pilot. Reuse that setup across your alts.<br>
  <sub>A native macOS settings manager for EVE Online.</sub>
</p>

<p align="center">
  <a href="#quick-start">Quick start</a> ·
  <a href="#screenshots">Screenshots</a> ·
  <a href="#features">Features</a> ·
  <a href="#build-from-source">Build from source</a> ·
  <a href="#recovery">Recovery</a>
</p>

<p align="center">
  <a href="#build-from-source"><img alt="macOS 14 or later" src="https://img.shields.io/badge/macOS-14%2B-1D2832?logo=apple"></a>
  <img alt="SwiftUI" src="https://img.shields.io/badge/SwiftUI-Native-F05138?logo=swift&amp;logoColor=white">
  <a href="#interface-language"><img alt="English and Russian" src="https://img.shields.io/badge/Language-EN%20%2F%20RU-247F78"></a>
  <a href="LICENSE"><img alt="MIT License" src="https://img.shields.io/badge/License-MIT-blue"></a>
</p>

Save the local account and character settings of any linked pilot as a named bundle, then apply it to another pilot, even on a different account. Keep a `MacBook` layout and an `External Display` layout side by side, without creating extra launcher profiles. EVE still launches with `Default`.

## Screenshots

The demo shows three pilots across two accounts. Click any screenshot to open the full-size image.

[![Bundle Library showing the MacBook and External Display layouts](docs/screenshots/Library.png)](docs/screenshots/Library.png)

| Character | History & Restore |
| :---: | :---: |
| [![Character view with bundle choices and shared account settings](docs/screenshots/Character.png)](docs/screenshots/Character.png) | [![History showing past transfers and their Restore buttons](docs/screenshots/History-and-Restore.png)](docs/screenshots/History-and-Restore.png) |

## Quick start

```mermaid
flowchart LR
    A["Source pilot"] -->|"Save from Default"| B["Named bundle"]
    B -->|"Apply to Default"| C["Destination pilot"]
    C -.->|"Back up existing files before writing"| D["History and Restore"]
```

1. **Connect `Default`.** Back up the whole `settings_Default` folder in Finder before the first real transfer ([CCP’s profile backup guide](https://support.eveonline.com/hc/en-us/articles/5885278408860-Profile-Manager)). Quit every EVE client, then quit the launcher with `⌘Q`. The app connects automatically if it finds exactly one matching folder. Otherwise, use **Connect Default…** to select it.
2. **Link your pilots.** Choose **Add Pilot** and take a pre-launch snapshot. Launch just one pilot with the `Default` profile, enter the game, then quit the game and launcher. Back in the app, choose **Compare** and confirm the suggested account and character files. Repeat for the destination pilot.
3. **Save a bundle.** Choose **Save from Default**, pick your configured pilot, and name the bundle. Saving a bundle does not change EVE’s files.
4. **Apply it to an alt.** Choose **Apply to Default…**, check the destination pilot and account in the preview, then apply. Launch the alt from the EVE launcher with `Default` and check the window layout, graphics, overview, and filters you care about.

> [!IMPORTANT]
> The account file is shared by all pilots on the destination account that use the same `Default` profile. Only the selected pilot’s character file changes.

## Features

| Feature | What it does |
| --- | --- |
| Named bundles | Keep independent snapshots of account and character settings for different displays or setups. |
| Cross-account transfer | Apply a bundle to any linked pilot without changing the launcher’s settings. |
| Pilot library | Identify characters by name and portrait, grouped under local account labels. No EVE login is needed in the app. |
| Transfer preview | See which pilot and account will change before writing any files. |
| Backup and restore | Back up the destination files on every transfer. Restoring them also backs up the current files first. |
| Demo mode | Try the workflow with sample accounts, bundled EVE portraits, and two ready-made layouts, without touching EVE files or making network requests. |

### Interface language

The app follows the first supported language in your macOS preferences and falls back to English. Use **EVE Profile Studio → Language** in the menu bar to choose **System Language**, **English**, or **Russian**. Your choice is remembered and the app interface updates without restarting. Standard macOS controls, such as the file picker, may still use the system language.

## Build from source

**Requires macOS 14 or later** and Xcode or Xcode Command Line Tools with Swift 5.9 or later. Run `xcode-select --install` if you need the tools ([Apple’s instructions](https://developer.apple.com/documentation/xcode/installing-the-command-line-tools)).

From the project directory:

```sh
./build-app.sh
open "dist/EVE Profile Studio.app"
```

The script runs the tests, builds for your Mac’s architecture, includes the app icon, and signs the app locally with an ad hoc signature. To try the app before connecting your EVE profile:

```sh
open -n "dist/EVE Profile Studio.app" --args --demo
```

The demo includes `Character 1` on `Account A` and two pilots on `Account B`: `Character 2` and `Character 3`. Select `MacBook` and target `Character 2` to see the warning about shared account settings, or try the `External Display` bundle. The demo uses in-game portraits bundled for offline use, with fictional pilot names and account labels.

You can also run `swift run EVEProfileStudio --demo` from the project directory. For development, run `swift test` on its own; the suite covers cross-account copies, unrelated file isolation, interrupted writes, recovery, and localization.

## Recovery

To undo a completed transfer, close EVE and the launcher, open **History & Restore**, and choose **Restore…** next to the operation you want to undo. The app backs up the current pair first, so you can undo the restore too.

<details>
<summary>Recover an interrupted write</summary>

If the app shows **A Write Was Interrupted**, keep EVE and its launcher closed and choose **Recover Files**. The journal keeps both versions of the destination pair. The app will not automatically overwrite files that another program has changed in the meantime.

If automatic recovery is blocked, choose **Export Backup…** to get the original `.dat` files and their destination path. To restore manually, back up the current files separately, copy the exported files into the original `settings_Default`, then choose **Recover Files** again to verify the result and clear the journal. Do not delete the app’s data folder during recovery.

</details>

<details>
<summary>Default folder or pilot files not found</summary>

Look under `~/Library/Application Support/CCP/EVE/` for the Tranquility directory, then select its `settings_Default` folder. A pilot must enter the game with `Default` at least once to create the files. If a comparison finds multiple candidates, repeat it with one pilot or select the pair manually if you know the IDs. Symbolic links to individual settings files are not supported.

</details>

## What changes

| File | Who it affects |
| --- | --- |
| `core_user_<accountID>.dat` | All pilots on the destination account that launch with this `Default`. |
| `core_char_<characterID>.dat` | The selected destination pilot only. |

The app copies the two files byte for byte under the target IDs, automating the [manual settings transfer](https://forums.eveonline.com/t/manually-copy-settings-between-characters-and-accounts/32704). It does not replace the whole `Default` folder, touch other profiles or accounts, or change shared files such as `prefs.ini`. It does not copy server-side settings or guarantee identical window placement at different display resolutions.

## Privacy

Settings, pilot-to-account links, bundles, and recovery data stay local. The app stores its library and history under `~/Library/Application Support/EVE Profile Studio/`. For names and portraits it sends a character ID to [EVE’s public ESI](https://developers.eveonline.com/blog/explore-eves-data-using-the-esi-ui) and the [EVE Image Server](https://developers.eveonline.com/docs/services/image-server/); it does not upload settings files or account IDs.

## License

EVE Profile Studio's code is available under the [MIT License](LICENSE). The included EVE portraits are game artwork supplied by the [EVE Image Server](https://developers.eveonline.com/docs/services/image-server/) and are not covered by the MIT license. See the [artwork notice](Sources/BundleCore/Resources/DemoPortraits/NOTICE.txt) for credits, the CCP copyright notice, and original image URLs.

This material is used with limited permission of CCP Games. No official affiliation or endorsement by CCP Games is stated or implied.
