# MacTile

Automatic window tiling for macOS, based on [NexTile](https://github.com/erikleblansch/NexTile). Open an app window and MacTile makes room. Close or minimize it and its neighbors reclaim the space. The controls live in a native status menu in the macOS menu bar.

## Install

MacTile targets **macOS 15 Sequoia, macOS 26 Tahoe, and macOS 27 Golden Gate**. The universal download supports Apple silicon and Intel on the macOS versions offered for that Mac. See [macOS compatibility runs](https://github.com/erikleblansch/MacTile/actions/workflows/macos.yml) for the actual OS versions, test results and packaged launch logs.

1. Download the universal ZIP from [GitHub Releases](https://github.com/erikleblansch/MacTile/releases/latest), extract it, and move `MacTile.app` into Applications.
2. Open MacTile and click its split-rectangle icon in the menu bar. The app runs as a menu bar utility.
3. Choose **Grant Accessibility Access…**. In **System Settings → Privacy & Security → Accessibility**, enable MacTile. If it is missing from the list, add it using the `+` button. This permission lets MacTile read and change window geometry.

The download has an ad-hoc signature. If Gatekeeper blocks the first launch, use **Privacy & Security → Open Anyway** for this app after verifying the download. The release includes the ZIP's SHA-256 checksum.

## Use MacTile

| Control | Action |
| --- | --- |
| Automatic Tiling | Enable or pause tiling |
| Window Gaps | Choose 0, 4, 8, 12, 16, 24 or 32 points |
| Split Direction | Split along the longest side, side by side or top to bottom |
| Float Focused Window | Toggle floating for the focused window. A checkmark indicates that this window is floating |
| Reflow Windows | Rebuild the layouts from currently visible windows |
| Restore Windows When Tiling Stops | Restore windows that are still in their managed positions when you pause or quit |
| New Window in [app] | Run the focused app's Command-N action. In Safari, this opens a new window that MacTile can tile |

Launch apps with macOS Spotlight (Command-Space). On macOS 27 with the integrated Siri Spotlight interface, select a running app result and press Return or double-click it to open another window. This works when Automatic Tiling is enabled, the app already has a window, and MacTile can identify a dedicated **New Window** command in the app's menu. Safari, Finder and Terminal offer such commands. MacTile lets Spotlight activate the app and adds a window only if the app kept the existing set of windows. This uses macOS Accessibility and input monitoring access.

Drag a tiled window's edge and release to resize the adjoining tile. Drop its title bar over another tile on the same display to split the destination.

Layouts are calculated per display for the currently visible Space. MacTile restores an arrangement when the same set of windows returns from another Space or Mission Control. With Automatic split direction, MacTile can rearrange a crowded layout into rows or columns when the current splits cannot fit another window. The number of tiles depends on the display area, gaps and apps' minimum window sizes.

MacTile reacts to window creation and focus notifications from apps that provide them. It also checks for visible window changes and periodically refreshes their Accessibility state. macOS apps control their initial window position. MacTile applies the tile as soon as the window is accessible. Terminal sizes its windows in whole character rows and columns. MacTile centers the window in its tile to distribute the small amount of space left by rounding. Dialogs, minimized windows, native full-screen windows and windows that cannot fit stay out of tiling. Custom window chrome, Stage Manager and third-party tilers can affect which windows macOS exposes.

MacTile leaves the system menu bar, clock and Mission Control controls intact. It does not need an account or a network connection.

## Build and verify

On macOS with Xcode and Swift 5.10 or later. Run the desktop smoke test in a test session because it opens and tiles fixture windows:

```sh
swift test
bash scripts/package.sh --universal
bash scripts/smoke-app.sh dist/MacTile-0.1.4-universal.zip dist/desktop-evidence
```

For a manual desktop check, launch the packaged app and grant Accessibility. Open two resizable windows, then check splitting, edge resizing, title-bar drag, minimizing and restoring. Toggle tiling off in the status menu and verify the original frame is restored. Run this with windows on each display and after switching Spaces. Check that the float menu item is marked only for the floating window. On macOS 27 with input monitoring enabled, open an additional Safari, Finder or Terminal window from Spotlight and check that it tiles. The hosted workflow tests layout geometry and packaged startup. Desktop automation depends on permissions available in the runner session.

## License

GPL-3.0-or-later. The split layout adapts [NexTile's layout by Erik Le Blansch](https://github.com/erikleblansch/NexTile/blob/53cd7009a148ed38af5c812ab1bc1bf134e79fcb/layout.js). See [LICENSE](LICENSE).
