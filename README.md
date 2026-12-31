<img src="docs/icon.png" width="96" alt="">

# Handful

A free Mac app that puts your recent screenshots right on top of the message box in [T3 Code](https://github.com/pingdotgg/t3code). Pick a few, press Return, and they are in the chat.

**Unofficial.** Made by one T3 Code user, not by T3 Tools.

On your phone now? Share this page with yourself and open it on your Mac.

![You press Option S, pick three screenshots with the letters A, D and F, press Return, and all three are in the chat](docs/handful.gif)

<sub>The strip is the real one. The screenshots and the chat window around it are drawn for this picture.</sub>

## Get it

**[Download Handful.dmg](https://github.com/dylanmo/handful/releases/latest/download/Handful.dmg)** (free, about 3 MB, macOS 15.4 or later)

1. Open the file and drag Handful to Applications.
2. Open Handful. Its icon shows up in the menu bar, and the first time its settings open.
3. Click **Let Handful Add…** next to T3 Code. It shows the steps for your Mac, and [here is why](#the-permission). You do this once.
4. Go to T3 Code and press **⌥S** (Option and S).

Or with Homebrew, which also gets you new versions with `brew upgrade`:

```sh
brew install --cask dylanmo/tap/handful
```

## Use it

| Keys | What happens |
|---|---|
| **⌥S** | opens the strip, and closes it again |
| **A S D F ...** | picks a screenshot, in the order you press. A is the newest one you have not used |
| **Return** | adds what you picked to the chat. Nothing picked? Then the newest, or the one you walked to with the arrows |
| **⇧ Return** | adds all new ones. New means: taken in the last half hour, after the last one you used |
| **Double-click** | adds that one at once, together with what you already picked |
| **⌥⇧S** | adds the newest one, without opening the strip. From another app it adds all new ones. It never adds one that you used already |
| **⌥X** | takes a screenshot and adds it to your open chat |
| **⌥⇧X** | takes a screenshot, then you choose the chat and press ⌘V |
| **Space** | looks closer. Drag over the large picture to draw boxes with a number, so you can write "2 is too small" |

- macOS saves a new screenshot only when the small picture in the corner is gone. Press ⌥⇧S before that and Handful adds nothing: it asks you to press again.
- The four shortcuts with ⌥ work in every app, and T3 Code comes to the front by itself. You can change them: menu bar, Settings, Shortcuts.
- With **⌥X** and **⌥⇧X** you drag over an area, or press Space for a whole window. **⌥X** uses the chat you had open last. **⌥⇧X** opens T3 Code's search (⌘K), so you can choose a chat or start a new one.
- **Do you use more than one AI app?** Inside one, a screenshot always goes into the chat that is open there. From any other app it goes to the one you used last. In Settings, Apps you can change that to always the same one, or to choose each time with 1, 2 or 3. With **⌥⇧X** you always choose.
- It also shows screenshots that you only copied, so three copies in a row are three pictures and not just the last one.
- Screenshots you used get small and lose their letter. So A is always the newest one you have not used.
- The boxes go on a copy. Your screenshot itself does not change.
- You can drag pictures from the strip to any folder or app. Outside T3 Code the strip is a small floating window.

## The permission

Handful needs your permission to find the message box in T3 Code and add your screenshots to it. It shows the steps for your version of macOS, and stays next to System Settings until it is allowed. You can find them again: menu bar, Settings, Permissions.

| macOS | Page in System Settings, Privacy & Security |
|---|---|
| 15.4 to 26 | Accessibility |
| 27.0 to 27.2 | Device Control and Data Access |
| 27.3 and later | System & App Protection Override: +, Handful, Choose Apps, T3 Code, Always |

<img src="docs/permission.png" width="424" alt="The card with the steps for macOS 27.3">

From macOS 27.3 you give it access to T3 Code only. Older versions have one switch for all apps together. Handful still adds only to the AI apps it knows. Everywhere else, and without your permission, it copies and you press ⌘V.

For **⌥X** and **⌥⇧X** macOS asks for one more permission the first time you use one of them: Screen & System Audio Recording. Handful then starts the Mac's own screenshot tool, and only when you press one of those two. You don't use them? Then you never need it.

## What it does with your pictures

- It sends nothing. There is no network code in it, so it also can't tell you about a new version. For that, click Watch, Custom, Releases at the top of this page.
- It reads the folder where your Mac saves screenshots and changes nothing in it. If that is the Desktop, it only looks at real screenshots. In any other folder the strip shows every picture, but ⌥⇧S adds only real screenshots.
- It saves pictures you copy. It skips copies that contain text or a link, and what a password app marks as secret. You can turn this off: Settings, Screenshots.
- Pictures you copy, and screenshots you take with ⌥X or ⌥⇧X, are stored in Handful's own folder: `~/Library/Application Support/Handful`. After 2 days they go to the Trash. You can make that 1 or 7 days. To keep one: right-click, Keep.
- To add a picture, it uses your clipboard for a moment and then puts back what was on it.
- In T3 Code it looks where the message box is, not at what you write.
- To see which screenshots you pasted yourself, it compares them with the pictures T3 Code keeps in `~/.t3/userdata/attachments`. It looks at the size first and only opens a picture of exactly the same size. It keeps nothing from there and changes nothing. With T3 Code turned off in Settings, Apps, it does not look there.
- It starts with your Mac, so it doesn't miss a screenshot. You can turn that off: Settings, General.

You don't have to believe me: the [code](Sources) is short.

## Good to know

- **Tested on one Mac:** Apple silicon, macOS 27.3, T3 Code 0.1.18. It is built for macOS 15.4 and later, and for Intel, but nobody has tried that yet. [Tell me](https://github.com/dylanmo/handful/issues) if it works for you.
- **T3 Code changes fast.** If an update hides the message box from Handful, the strip becomes a small floating window. It then copies your pictures and you press ⌘V, until there is a new version.
- **Do you dictate?** Some dictation apps use Esc to throw a recording away. Close the strip with ⌥S or ⌘W then.
- The code was written by Claude. I told it what I wanted.

## Something wrong?

[Open an issue](https://github.com/dylanmo/handful/issues/new/choose). It asks for a few lines that Handful writes itself, with only versions and settings in it. I do this next to my work, so an answer can take a week. Want it to do something else? You are free to copy it and change it.

## Remove it

Quit it from the menu bar. Then delete Handful from Applications, and the folders `~/Library/Application Support/Handful` and `~/Library/Caches/Handful`. With Homebrew: `brew uninstall --zap handful`.

<details>
<summary>Build it yourself</summary>

It takes about a minute and needs Apple's command line tools (`xcode-select --install`).

```sh
git clone https://github.com/dylanmo/handful.git
cd handful
./build.sh install
```

This puts Handful in the Applications folder of your own account and starts it. If you build again, macOS may ask for the permission again. To avoid that, make a file `local.env` with your own certificate: `SIGN="Apple Development: ..."`.

- `./build.sh && build/Handful.app/Contents/MacOS/Handful --selftest` runs the checks. It needs no permission and does not touch your screenshots or clipboard. `./build.sh install` does this first and installs nothing when a check fails.
- `./livetest.sh <folder>` tests the installed app on the real T3 Code. It takes over mouse, keyboard and clipboard for half a minute. With `APP=<path>` in front it tests another copy.
- `./release.sh --trial` makes the download, without the check by Apple.
- `./Demo/make.sh` draws the pictures on this page.

</details>

[MIT licence](LICENSE). T3 Code is a name of T3 Tools, Inc. This project has no connection with them.
