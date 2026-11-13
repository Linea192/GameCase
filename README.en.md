[中文](README.md) | **English**

# GameCase

> Import an IPA and its datapack, tap, and play

GameCase is a sideloaded game container designed specifically for ported iOS games. It is customized from the open-source project LiveContainer, with the general-purpose app container's side features stripped away, keeping only one thing: putting ported games into a game library — importing, covers, settings, launching and switching all happen inside the library.

Games run full-screen inside the container's own process, strictly one at a time. When you finish a game, return to the library from the in-game quick bar and open the next one; the previous game's process closes with it, leaving nothing in the background. No jailbreak — sideload and play.

## What it gets right

**Pick games like a console**
The library is modeled on the NX2Apple shell UI: in landscape, a cover-toned backdrop with a carousel of cards; in portrait, a large cover, recently played and play time, and a capsule Start button at the bottom. Opening GameCase doesn't face you with a list of files — you stand in front of your own game shelf.

**Boot and launch both have a transition**
Cold start has an opening animation: the icon and wordmark light up and dissolve into the library in about 1.5 seconds (it doesn't replay when you return from a game). Tap a game and its cover slowly pushes in full-screen as a launch overlay, leaving as soon as the game's first frame arrives; if you're tired of waiting, tap the screen or press any gamepad button to skip it.

**Games and datapacks are imported separately**
A ported game's IPA and its romfs datapack (romfs.img) each go through their own channel: a datapack is size-checked on import, then written into that game's container, so a game update only replaces the IPA and a datapack of several GB never needs re-downloading. All-in-one IPAs (game data baked into the IPA, no separate datapack) aren't blocked either: turn on the "No datapack needed" switch on that game's datapack import page, and the library stops reporting a missing datapack.

**Settings are the game's call**
Each game's settings come straight from its own launcher profile (dm/launcher.json): frame rate, display mode, upscaling, skins — whatever the game has is what's here, nothing more, nothing less. Changes in the library and in the game sync both ways and take effect at the next launch. The settings page is an NX-style full page: a large cover header with segmented controls.

**Install it, tap it, you're in the game**
Once a standalone game IPA is imported, tapping its cover goes straight into the game — no guest launcher page pops up. For a game where you want to keep the launcher page, turn on "Show game launcher page" on its settings page.

**Cloud saves: switch devices, keep playing**
Pick a cloud folder in Settings and saves sync automatically: GameCase, standalone builds, the NX2Apple shell and a computer all share the same cloud save format, so your progress carries over wherever you play. On conflict, the newer copy is kept and the older one is backed up automatically.

**Mods and cheats**
Mods are managed on each game's settings page — import once, and they take effect at launch:

1. Unzip the Mod pack and take the outermost `<title ID>` folder (it should contain a `romfs` folder);
2. On that game's settings page, in the Mods group, tap "Import Mod…" and select that folder to import it;
3. Keep it enabled, go back to the library and launch the game.

Two things to note: do not unzip the `.zs` files inside a Mod any further — the game reads them in exactly that form; and if a Mod ships a resource size table, it must match the game version (for example, Product.100 only matches game 1.0.0), or it may not take effect. Guest builds that scan a `mods` folder themselves, NX2-layout style, are covered too — at launch, GameCase wires your enabled Mods to the location those builds scan.

Cheats import Atmosphère-format files, toggled one by one; data-type edits genuinely take effect.

**Covers take care of themselves**
The IPA's own landscape art is used first; for games with official key art, a 1920×1080 cover is fetched automatically from the Nintendo eShop by game ID; you can also switch to your own image, or restore the default at any time.

**Container folders are named after the game**
Each game's data container folder is named after the game (`Data/Application/<game name>/`). When you place datapacks or manage saves by hand in the Files app, you can tell at a glance which folder belongs to which game.

**One tap back to the library; one game at a time, so it stays solid**
A half-hidden glass tongue clings to the top edge in-game; it can be dragged along the edge and remembers where you left it. Open it for the full quick bar and a one-tap return to the library (with a fade transition). Strictly one game at a time, no multitasking — all performance goes to the game that's running, which, for ported games, is what actually matters.

**Memory, in full**
System Game Mode is on by default: a game inside the container gets the same memory ceiling as a standalone install — no smaller share for living in a container.

**Gamepad: never touch the screen**
The gamepad page is a full diagram of the Switch Pro Controller: press a button and that button lights up, the analog depth of ZL/ZR is reflected live, and even the HOME button lights up. In the tester, a short press of B tests the B button itself — long-press B to leave the test page. In the library, X opens the focused game's settings, Y opens the gamepad page, A starts a game / confirms, and B goes back level by level (when an overlay is open, B only closes the overlay). In the settings page, the gamepad moves focus and adjusts values left and right. In a game, press the gamepad's HOME button to return to the library. Battery level shows a percentage when it can be read, and is hidden when it can't (such as some Joy-Con) — never faked.

**Certificates and JIT-free mode**
Import a developer certificate from the same team as the signing into the container settings, and games can run JIT-free.

**Interface language follows the system**
GameCase's interface follows your system language: Simplified Chinese, English, Português and 한국어; the bundled SideStore's interface is localized into Chinese.

## Screenshots

![Landscape game library](docs/media/library-landscape-v2.jpg)

The landscape library: a carousel of cover cards, with the selected game in the middle.

![Portrait library home](docs/media/library-portrait-v2.jpg)

The portrait library home: a large cover, the "Your Games" grid, "Recently Played" and the Start button at the bottom.

![Game settings page](docs/media/game-settings-v2.jpg)

The game settings page (Silksong): grouped sections, including frame rate, host mode, upscaling and game language.

## Playing in three steps

[![Video walkthrough: from download to playing](docs/media/video-poster.jpg)](https://github.com/Tiaoge-tou/GameCase/releases/download/media/gamecase-guide.mp4)

▶ Video walkthrough (about 4 minutes): from download to playing, step by step

1. Sideload GameCase, and import your certificate in the container settings;
2. Import the game IPA and its datapack (romfs.img);
3. Tap a cover, and play.

## Before you install

- **Signing certificate requirements**: GameCase must be signed and installed with a developer certificate (Development Certificate). Most certificates sold on the market are distribution certificates (Distribution Certificate) or enterprise certificates (Enterprise Certificate): signed with one of those, the app will show "Not signed with a development certificate" on open, and games will not launch properly. Before buying a certificate, make sure to confirm with the seller that it is a development certificate. You can sign with [LCSign](https://www.sign.lc) by importing your certificate, or sign and install for free with a personal Apple ID through [SideStore](https://sidestore.io) / [AltStore](https://altstore.io) (a personal signature is also a development certificate).
- **A brand-new app identity**: GameCase (`com.tiaoge.gamecase`) is a brand-new app in the system's eyes; it coexists with the old LiveContainer and neither affects the other. On first use you will need to import your certificate, game IPAs and datapacks once each; once everything checks out, you can delete the old container.
- **The signing identifier must match the certificate**: the identifier you set in your signing tool must match the certificate's App ID, otherwise you may hit problems such as the file picker not responding / never calling back, datapacks that can't be selected, and certificate imports failing. This repository's Releases provide unsigned IPAs — please sign and install them with your own developer certificate, and import them into your signing tool as a new project; do not reuse an old project whose identifier was changed by a third-party signing service.
- **Placing a datapack manually**: instead of importing in the app, you can also put `romfs.img` directly in the Files app, into the `GameCase → Data → Application → <game name> → Documents` folder (note: the Documents folder *inside* the game's container folder, not the container folder's root).
- **JIT-free mode**: import a certificate from the same team as the one that signed the container itself in the container settings; a mismatched team will be rejected.

## Using the SideStore edition

Releases also provide `GameCase+SideStore.ipa`: it bundles a complete SideStore, so the whole app takes only one free signing slot. Its purpose is **self-signing** — using your Apple ID on the phone itself to refresh and update GameCase, and to sign and install other apps, with no computer needed at any point.

### First-time setup

1. On GameCase's "Settings" page, tap "Open Built-in SideStore"; in its settings, sign in with your Apple ID and connect LocalDevVPN.
2. In the bundled SideStore's settings page, go to "Pairing File Management" (shown as 配对文件管理 in its Chinese UI), tap "Wireless Pairing" (无线配对), and keep LocalDevVPN connected — pairing completes on the phone and the pairing file is generated, no computer needed at any point. The pairing file only needs to be generated once; later refreshes all go through it.
3. Go to the "My Apps" page and tap "Refresh All" once.
4. Back on GameCase's "Settings" page, tap "Import Certificate from SideStore"; when the button turns into "Remove Certificate", the connection is established and JIT-free mode becomes available.

### Certificate requirements for JIT-free mode (important)

JIT-free mode only accepts a **development (Development) certificate**, and the certificate imported into GameCase must be from the **same team** as the certificate that signed GameCase itself. Both conditions are required:

- **Free Apple ID**: the personal-team development certificate generated by signing into the bundled SideStore works, provided GameCase itself was also signed with the same ID — first refresh the app itself in the bundled SideStore so it carries that ID's signature, then tap "Import Certificate from SideStore".
- **Paid developer certificate**: works, provided the app itself and the imported certificate are from the same team.
- **Distribution certificate**: an app signed with one cannot use JIT-free mode (it will say it was "not signed with a development certificate"); please sign with a development certificate instead, or use JIT mode.

### Sign-in fails with -80045

`This action cannot be completed at this time (-80045)` is the result of Apple tightening sign-in checks since October 2026 (the device identity submitted doesn't match the self-reported information); it has nothing to do with your account password. Change the settings once, and afterwards refreshes and registrations all use this configuration. GameCase's bundled SideStore shows a Chinese UI, so the steps below give the English names with the Chinese shown in parentheses:

1. "Settings" (设置) → "User Customization" (用户自定义): turn off "On-Device Anisette" (设备端 Anisette), and tap "Restart Now" (立即重启).
2. "Settings" → "Anisette Server" (Anisette 服务器): select SideStore (new), and turn off "Enable Automatic Rotation" (启用自动轮换).
3. "User Customization" → "Anisette Client Configuration" (Anisette 客户端配置) → "Remote Server Sync" (远程服务器同步) → "Save as Override" (另存为覆盖项), then "Save Override" (保存覆盖项). If sync fails, fill in the Client Info `<PC> <Windows;6.2(0,0);9200> <com.apple.AuthKit/1 (com.apple.iTunes/12.12.4.1)>` and User Agent `akd/1.0 CFNetwork/808.1.4` manually.
4. "User Customization" → "Reset adi.pb" (重置 adi.pb).
5. Sign in again; for two-factor verification, use the code that pops up on another Apple device — don't wait for an SMS.

### Day-to-day use

- **Returning to GameCase**: on the bundled SideStore's "My Apps" page, tap the exit (escape) icon in the top-left corner to return to the library (or use the app switcher). The OPEN button on News entries is not a way back — tapping it does nothing.
- **Refreshing**: when a free certificate is about to expire, open the bundled SideStore and tap "Refresh All" to refresh GameCase itself.
- **Updating**: installing the new GameCase IPA in the bundled SideStore updates it in place; your games and data are kept.

## Acknowledgements and open-source origins

GameCase stands on the following open-source work, with thanks:

- **[LiveContainer](https://github.com/LiveContainer/LiveContainer)** — this project's base (a launcher that runs iOS apps inside a container without installing them). Original author **Duy Tran ([khanhduytran0](https://github.com/khanhduytran0))**, lead maintainer **[hugeBlack](https://github.com/hugeBlack)**, and the LiveContainer organization and its many contributors. This project inherits its code and git history in full, and uses the same license, **GNU AGPL v3.0** (see `LICENSE` at the repository root). The upstream original README is preserved in full at [docs/livecontainer-readme.md](docs/livecontainer-readme.md).
- **[nxnative](https://github.com/seedds/nxnative)** (by **[seedds](https://github.com/seedds)**) — the toolchain and ecosystem behind the guest game ports: the ported game IPAs that run in GameCase are produced by nxnative (NSO rewriting, Horizon HLE, NVN→Metal).
- **[NX2Apple](https://github.com/LNPANDY/NX2Apple)** (by **[LNPANDY](https://github.com/LNPANDY)**) — a design reference: the model for the library interface; its shell's gamepad settings page (Controllers) was ported into GameCase, and its one-shell-many-games idea is also a reference for this project.

## Disclaimer

- GameCase itself **contains no game content whatsoever**. Game IPAs and datapacks (romfs.img) must be supplied by the user; please make sure your sources are lawful.
- The copyrights of the respective games belong to their original owners; this project is not affiliated with the original authors, teams or game companies named above.
- This project is released under GNU AGPL v3.0; if you distribute a modified version, please open-source it under AGPL-3.0 as well and keep the attributions above.

## Links

- Project: [Tiaoge-tou/GameCase](https://github.com/Tiaoge-tou/GameCase)
- Downloads (nightly): [Releases](https://github.com/Tiaoge-tou/GameCase/releases)
- Upstream base: [LiveContainer/LiveContainer](https://github.com/LiveContainer/LiveContainer)
- Upstream original README (archived): [docs/livecontainer-readme.md](docs/livecontainer-readme.md)
- License: [LICENSE](LICENSE)

## Summary

GameCase is a sideloaded game container for iOS, purpose-built for ported games. Based on LiveContainer, it keeps only what game ports need: import a game's IPA and its romfs datapack (romfs.img) separately, and the library handles covers, per-game settings (mirrored from each game's own launcher profile), cloud saves, mods and cheats. Games run full-screen inside the container, one at a time; a quick bar at the top edge takes you back to the library. No jailbreak required.

**Getting started**

1. Sideload GameCase and import your certificate in Settings.
2. Import the game IPA and its datapack.
3. Tap a cover and play. All-in-one IPAs (game data baked in) can turn on "No datapack needed" on the datapack page instead.

**Good to know**

- GameCase must be signed with a **development** certificate — distribution or enterprise certificates cannot launch games. A free Apple ID via SideStore/AltStore signs with a development certificate and works.
- JIT-free mode requires a development certificate from the **same team** as the one that signed GameCase itself.
- Mods: unzip the pack, then import the `<title ID>` folder (it contains a `romfs` folder) from that game's Settings page, in the Mods group ("Import Mod…"); keep it enabled and launch the game.
- The interface follows your system language: Simplified Chinese, English, Português and 한국어.

**SideStore edition**

`GameCase+SideStore.ipa` bundles a full SideStore, so the whole app takes a single free signing slot: refresh or update GameCase and sign other apps entirely on-device, no computer needed. If sign-in fails with error -80045, the section above lists the Anisette settings that fix it.
