# The Big Desktop Calendar

Your whole year, on your Mac's desktop. A giant wall calendar that lives behind your windows: every day of the year on one page, so the big things get planned first and the year doesn't slip by.

**[Download for Mac](https://github.com/zpphxd/big-desktop-calendar/releases/latest/download/Big-Desktop-Calendar.dmg)** · [Website](https://big-desktop-calendar.vercel.app) · free, open source, no account · macOS 14 Sonoma or later, Apple silicon and Intel

![The Big Desktop Calendar on a Mac desktop](site/assets/hero.jpg)

## Why

A paper wall calendar is the best way to see a year: the whole thing on one sheet, big plans first. But if you're on the road most weeks, a poster on a wall at home doesn't come with you. This one lives on your Mac, so it's in front of you wherever you are.

## What it does

- **The whole year, one page.** Twelve months by thirty-one days. Past days get crossed off, weekends are shaded, a progress bar shows what's left. Click a day to write on it; drag across days to block out a trip.
- **Stickers.** Color stickers that join into strips across neighboring days, with your handwriting shrunk to fit. Birthday stickers, holiday stickers that land on the right dates every year, Misogi seals, and round stickers for wins, workouts, adventures and good days.
- **Plan your year.** One Misogi (a hard challenge with an end date) that counts down, six mini adventures (one every other month), and a habit added each quarter that you tick off daily. Days you did them all get a gold star.
- **Hold Shift to peek.** Point at any day with Shift held: everything on it opens beside the day, even when another app is in front.
- **Countdowns.** Turn any day or sticker into one. The nearest sit at the top; the rest are a click (or a Shift-hover) away.
- **Times, places and notes.** Optional on anything, with Apple Maps address suggestions. Shown inside the day, never cluttering the grid.
- **A private journal behind every day.** Turn a day over to write. Opens with Touch ID or your Mac password, locks when you step away, encrypted on disk.
- **Looks.** A white poster in blue, tan, gray or pink, a paper planner, a Swiss grid, or dark glass over your wallpaper. Can follow light and dark mode.
- **Stays out of the way.** It sits behind your windows on every screen. ⌃⌥C lifts it over everything. Desktop files are a click away in a drawer, and a small widget puts the calendar back if you take it down.
- **Works with Apple Calendar** and imports `.ics` files.

## Privacy

Everything stays on your Mac, in `~/Library/Application Support/BigCalendar`. Nothing about you or your calendar is sent anywhere and there's no analytics. Once a day the app checks the website for a new version ([Sparkle](https://sparkle-project.org)); you can turn automatic updates off in Settings → General. Journal pages are encrypted (AES-GCM) with a key kept in your Keychain. Apple Calendar events go through Apple Calendar as usual, only if you connect it.

## Build from source

You need Xcode's command line tools (Swift 6) on macOS 14 or later.

```bash
./build.sh            # build for this Mac into build/
./build.sh install    # build and install to ~/Applications
```

The first build fetches [Sparkle](https://sparkle-project.org) 2.10.1 from its official release into `Vendor/` and checks its checksum. Without a Developer ID certificate the app is signed locally: it runs on your Mac, but the widget won't appear in the gallery.

## Releasing an update

Write what's new in `RELEASE_NOTES.md`, then:

```bash
./release.sh 1.2.0    # set the version, build for Apple silicon and Intel, notarize, sign the update
./release.sh publish  # put it on GitHub, then push site/appcast.xml; everyone's app updates itself
tools/downloads.sh    # downloads so far: installs from the website, and updates, per version
```

Releasing needs a Developer ID certificate, a `bigcal` notarytool keychain profile, and the Sparkle signing key in the Keychain (`Vendor/Sparkle/bin/generate_keys --account big-desktop-calendar`). Back the key up somewhere safe (`generate_keys --account big-desktop-calendar -x <file>`): updates can only be signed with it.

The website lives in `site/` (plain HTML and CSS) and deploys to Vercel as-is. The app icon is drawn by `tools/make-icon.swift`.

## License

MIT. See [LICENSE](LICENSE).
