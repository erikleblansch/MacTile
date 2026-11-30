<p align="center"><img src=".github/assets/MacTile.png" width="120" height="120" alt="MacTile Vensterglas app icon"></p>
<h1 align="center">MacTile</h1>
<p align="center">Automatic window tiling for macOS.</p>
<p align="center">
  <a href="https://github.com/erikleblansch/MacTile/releases/latest/download/MacTile-universal.zip"><strong>Download for macOS</strong></a>
  · <a href="#install">Install</a>
  · <a href="#use-mactile">Use MacTile</a>
  · <a href="https://github.com/erikleblansch/MacTile/releases">Release notes</a>
</p>
<p align="center">
  <a href="https://github.com/erikleblansch/MacTile/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/erikleblansch/MacTile"></a>
  <a href="https://github.com/erikleblansch/MacTile/actions/workflows/macos.yml"><img alt="macOS compatibility checks" src="https://github.com/erikleblansch/MacTile/actions/workflows/macos.yml/badge.svg"></a>
  <a href="LICENSE"><img alt="GPL-3.0-or-later license" src="https://img.shields.io/badge/license-GPL--3.0--or--later-blue"></a>
</p>

Open a window and MacTile makes room for it. Close or minimize it and neighboring tiles use the freed space. Control gaps, split direction and floating windows from the macOS menu bar.

## Install

**Requirements** · macOS 15 or later. The universal app runs on Apple silicon and Intel Macs. See the [macOS compatibility checks](https://github.com/erikleblansch/MacTile/actions/workflows/macos.yml) for the tested combinations.

1. [Download MacTile-universal.zip](https://github.com/erikleblansch/MacTile/releases/latest/download/MacTile-universal.zip) and double-click the ZIP in Finder.
2. Drag **MacTile.app** into **Applications**, then open it from there. Look for its icon in the menu bar.
3. In the MacTile menu, choose **Grant Accessibility Access…**. Enable MacTile under **System Settings → Privacy & Security → Accessibility**. If it is missing, use the **+** button to add the copy in Applications.
4. Open two windows to try automatic tiling. Use the MacTile menu to adjust gaps or pause tiling.

The [release page](https://github.com/erikleblansch/MacTile/releases/latest) includes a SHA-256 checksum. After verifying the download, use **System Settings → Privacy & Security → Open Anyway** if macOS blocks the first launch. MacTile is ad-hoc signed.

**Updating** · Quit MacTile from its menu, replace the copy in Applications, then reopen it. macOS may ask you to enable Accessibility again. Spotlight reopening also needs **Input Monitoring** on supported macOS versions.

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

Layouts are calculated per display for the currently visible Space. MacTile waits briefly for windows that are still appearing and restores the saved arrangement when they return from another Space or Mission Control. With Automatic split direction, MacTile can rearrange a crowded layout into rows or columns when the current splits cannot fit another window. The number of tiles depends on the display area, gaps and apps' minimum window sizes.

MacTile reacts to window creation and focus notifications from apps that provide them. It also checks for visible window changes and periodically refreshes their Accessibility state. macOS apps control their initial window position. MacTile applies the tile as soon as the window is accessible. Terminal sizes its windows in whole character rows and columns. MacTile gives the space left by rounding to neighboring tiles when a split can move and aligns Terminal with the gap between tiles where possible. Dialogs, minimized windows, native full-screen windows and windows that cannot fit stay out of tiling. Custom window chrome, Stage Manager and third-party tilers can affect which windows macOS exposes.

MacTile leaves the system menu bar, clock and Mission Control controls intact. It does not need an account or a network connection.

## Build and verify

On macOS with Xcode and Swift 5.10 or later. Run the desktop smoke test in a test session because it opens and tiles fixture windows:

```sh
swift test
bash scripts/package.sh --universal
bash scripts/smoke-app.sh dist/MacTile-0.1.6-universal.zip dist/desktop-evidence
```

For a manual desktop check, launch the packaged app and grant Accessibility. Open two resizable windows, then check splitting, edge resizing, title-bar drag, minimizing and restoring. Toggle tiling off in the status menu and verify the original frame is restored. Run this with windows on each display and after switching Spaces. Check that the float menu item is marked only for the floating window. On macOS 27 with input monitoring enabled, open an additional Safari, Finder or Terminal window from Spotlight and check that it tiles. The hosted workflow tests layout geometry and packaged startup. Desktop automation depends on permissions available in the runner session.

## License

GPL-3.0-or-later. The split layout adapts [NexTile's layout by Erik Le Blansch](https://github.com/erikleblansch/NexTile/blob/53cd7009a148ed38af5c812ab1bc1bf134e79fcb/layout.js). See [LICENSE](LICENSE).
