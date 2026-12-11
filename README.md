# WallpaperVault

A native macOS app for storing wallpapers in themed **bundles** (folders), like Nature, Anime or Dark Minimal. Built with SwiftUI.

## Features
- Create, rename and delete bundles (each one is a real folder on disk)
- Drag and drop images or whole folders into a bundle
- Thumbnail grid
- Double-click a wallpaper to set it as your desktop picture
- Random wallpaper from the current bundle
- Dark app icon with a gradient outline

## Install
You need Apple's Command Line Tools (about 1 GB, no full Xcode). The installer prompts for them if they're missing.

```bash
bash install-app.sh
```

This compiles the app, installs it to `/Applications` (or `~/Applications`), and adds it to your Dock.

## Where are my wallpapers?
`~/Library/Application Support/WallpaperVault/Bundles/`. Use **Show in Finder** inside the app.

## Files
- `WallpaperVaultApp.swift` - the full app source
- `install-app.sh` - one-file installer (contains a copy of the source)

Requires macOS 13 or later.
