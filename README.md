<img src="docs/icon.png" width="96" alt="">

# Handful

Your recent screenshots, right on top of the message box in [T3 Code](https://github.com/pingdotgg/t3code). Pick a few, press Return, and they are in the chat.

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/strip-dark.png"><img src="docs/strip-light.png" alt="The strip with nine recent screenshots, three of them picked"></picture>

- **⌥S** opens the strip, also when T3 is full screen.
- **A S D F ...** picks, **Return** adds. **Double-click** adds one at once.
- **⌥⇧S** adds the newest screenshot without opening anything.
- Screenshots that only went to the clipboard are kept for 2 days, so the second one no longer replaces the first.
- Drag them to any folder or app. In other apps the strip is a loose card.

You can change both shortcuts: menu bar, Keyboard shortcuts.

![The strip on the message box in T3 Code](docs/in-t3.png)

## Install

You build it on your own Mac. That takes about a minute.

```sh
xcode-select --install      # only if you don't have Apple's command line tools yet
git clone https://github.com/dylanmo/handful.git
cd handful
./build.sh install
```

Handful is now in the Applications folder of your own account, and its icon is in the menu bar.

There is no ready-made download: macOS blocks apps that Apple has not checked, and this one has not been through that.

## The permission

Handful needs your OK to find T3's message box and to paste into it. Choose "Let Handful add to T3..." in its menu. It shows the steps for your version of macOS:

| macOS | Page in Privacy & Security |
|---|---|
| 15.4 to 26 | Accessibility |
| 27.0 to 27.2 | Device Control and Data Access |
| 27.3 and later | System & App Protection Override: +, Handful, Choose Apps, T3 Code, Always |

Without it the strip still works: it copies, and you paste.

If you build again, macOS may ask for the permission again. To avoid that, make a file `local.env` with your own certificate: `SIGN="Apple Development: ..."`.

## Privacy

- Nothing leaves your Mac. There is no network code in it.
- Your screenshot folder is only read. On the Desktop it looks at real screenshots only.
- It keeps pictures from the clipboard, never text. They are in `~/Library/Application Support/Handful` and go to the Trash after 2 days, unless you keep one.
- In T3 it reads where the message box is, not what you write.

## Good to know

- Made for one person's annoyance and tested on one Mac: Apple silicon, macOS 27.3, T3 Code 0.1.18. It should work from macOS 15.4, but that is not tested.
- Handful is not made by or connected to T3.
- Do you dictate? Some dictation apps use Esc to throw a recording away. Close the strip with ⌥S or ⌘W then.
- Built with Claude.

## Checks

`./build.sh && build/Handful.app/Contents/MacOS/Handful --selftest` needs no permission and does not touch your screenshots or clipboard.

`./livetest.sh <folder>` tests the installed app on the real T3. It takes over mouse, keyboard and clipboard for half a minute. With `APP=<path>` in front it tests another copy, for example a new build before you install it. `./build.sh install` runs the self-test first and installs nothing when a check fails.

## Remove it

Quit it from the menu bar, then delete `Handful.app` from `~/Applications` and the folder `~/Library/Application Support/Handful`.
