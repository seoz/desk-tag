<div align="center">

# DeskTag

### Finally give your Mac's "Desktop 1, Desktop 2, Desktop 3" real names—with instant switch banners and Mission Control labels, no system hacks required.

[![macOS 13+](https://img.shields.io/badge/macOS-13%2B-000000?style=for-the-badge&logo=apple&logoColor=white)](#get-started)
[![Native Swift](https://img.shields.io/badge/100%25%20Native-Swift-F05138?style=for-the-badge&logo=swift&logoColor=white)](#why-desktag)
[![Zero Hacks](https://img.shields.io/badge/SIP%20Friendly-No%20System%20Hacks-34C759?style=for-the-badge)](#faq)

<br />

<img src="docs/images/hero-switch-overlay.jpg" alt="DeskTag instant switch overlay on macOS" width="820" />

</div>

---

## Stop guessing what's on "Desktop 6."

If you keep 5, 8, or 12 Mac desktops open at once, you know the pain: swiping left and right trying to remember which blank *"Desktop 4"* has your work, your design files, or your personal tabs.

**DeskTag** gives every Mac desktop a real name and color tag—and shows it to you **the exact instant you switch**, right in your menu bar and inside **Mission Control**.

---

## What Makes DeskTag Effortless

### 1. Instant On-Screen Banner When You Switch
Swipe with your trackpad or press `⌃←` / `⌃→` and DeskTag immediately flashes your desktop's name right on screen—before the slide animation even finishes. It never steals your focus or blocks clicks, and fades away automatically.

### 2. Custom Names Right Inside Mission Control
Open Mission Control (`⌃↑` or three-finger swipe up) and see sleek frosted-glass pills with your custom names and color tags floating right over `Desktop 1`, `Desktop 2`, `Desktop 3`—**without disabling macOS security (SIP)**.

<div align="center">
  <img src="docs/images/mission-control-labels.jpg" alt="DeskTag labels inside macOS Mission Control" width="820" />
</div>

### 3. Rename Any Desktop in 2 Seconds
No buried settings or clunky pop-up dialogs.
- **Click the DeskTag icon** in your menu bar to see every desktop across all your monitors and type a new name directly inline.
- **Press `⌃⌥R` from anywhere** to pop open the rename box for your current desktop, type a name, hit `Return`, and you're done.

<div align="center">
  <img src="docs/images/menubar-popover.jpg" alt="DeskTag menu bar popover for instant renaming" width="760" />
</div>

### 4. Built to Match *Your* Mac
Make DeskTag look and feel like it shipped with macOS:
- **4 Overlay Themes**: System Glass, Dark Frosted, Light Frosted, and Minimal Pill
- **7 Screen Positions & 4 Sizes**: Put the banner dead-center, tucked neatly in a corner, subtle or bold
- **Color Tags**: Assign colors to desktops (e.g., Blue for Work, Purple for Design, Green for Personal)
- **Multi-Monitor Ready**: Independently tracks desktops on every external display and shows the banner right on the monitor you switched
- **Menu Bar Customization**: Show the desktop number, name, both, or just a clean icon
- **Launch at Login**: Set it once and forget it

---

## Get Started

> **Requirements:** macOS 13 (Ventura) or newer (Apple Silicon & Intel).

1. **Download & build the app:**
   ```bash
   git clone https://github.com/seoz/desk-tag.git
   cd desk-tag
   ./scripts/build_app.sh release
   ```
2. **Open DeskTag:**
   ```bash
   open build/DeskTag.app
   ```
3. *(Optional)* Drag `build/DeskTag.app` into your **Applications** folder if you'd like to turn on **Launch at Login** in Settings.

---

## Quick Tips

- **Rename the current desktop from anywhere:** Press `⌃⌥R`, type a name, press `Return`.
- **Enable Mission Control Labels:** Click the DeskTag menu bar icon → **Settings** → **Mission Control** → toggle on **Show custom desktop names in Mission Control** and grant Accessibility permission when prompted.
- **Change how the banner looks:** Click **Settings** → **Overlay** and hit **Preview Overlay** to test positions, sizes, and themes live.

---

## FAQ

**Does this require disabling SIP (System Integrity Protection)?**
No! DeskTag works on standard, out-of-the-box macOS with all Apple security features enabled.

**Does it collect any data or need an account?**
Never. DeskTag runs 100% locally on your Mac with zero accounts, zero tracking, and zero internet access.

**Why does Mission Control Labels ask for Accessibility permission?**
Only so DeskTag can see *where* the `Desktop 1, Desktop 2…` thumbnails appear on screen when you open Mission Control (and detect desktop switches the moment you press `⌃←` / `⌃→`). Core desktop naming, the menu bar indicator, and the switch banner work even without it.

**Will it slow down my Mac or drain my battery?**
No. DeskTag is written in 100% native Swift with no Electron or background bloat—it uses virtually zero CPU while idle.

---

<div align="center">

*Interested in how DeskTag works under the hood?* Check out [DESIGN.md](DESIGN.md).

**If DeskTag makes your Mac easier to navigate, give this repo a ⭐!**

</div>
