<img src="icons/offpiste.svg" width="128" alt="">

# offpiste

offpiste is a menu bar app for the Mac that scrolls one window while you work in
another. It helps when you write about a web page or a PDF that is open next to your
text, or when you look something up while working on a layout. You can scroll there and
keep typing, without changing windows and finding your place again.

The article [Work in one window, scroll another](https://rhsev.com/work-in-one-window-scroll-another/)
shows it in a short video.

## Install

offpiste needs macOS 27.3 or later and a Mac with Apple silicon.

```bash
brew install --cask rhsev/tap/offpiste
open -a offpiste
```

Without Homebrew, download the ZIP from the
[latest release](https://github.com/rhsev/offpiste/releases/latest), unpack it and
move `offpiste.app` to `/Applications`. The app is signed with a Developer ID and
notarized by Apple.

At the first start a window leads to the Accessibility permission in System Settings.

## Use

| Action | Effect |
|---|---|
| `⌃⌥⇧⌘` click on a window | chooses it, a ring marks the spot |
| two fingers on the trackpad | scroll the chosen window, one finger still moves the pointer |
| `⌃⌥Page Up`, `⌃⌥Page Down` | scroll the chosen window |
| `⌃⌥⇧⌘` right click anywhere | turns it off |
| `⌃⌥S` | chooses the window in front, or turns it off |

The chosen window stays in the background and does not receive the click. The mouse
wheel scrolls the window under the pointer as usual.

If a window has several panes, offpiste scrolls the one you clicked. The chosen
window may be covered by other windows.

## Accessibility permission

macOS requires this permission before an app may pass scrolling on to other windows.
With it, offpiste sees mouse clicks and scrolling, and key presses for about a
second after a `⌃⌥⇧⌘` click. It saves none of this and sends nothing over the network.

## Settings

The settings are in the menu of the menu bar icon.

- Open at login.
- Scroll the chosen window with the trackpad, the mouse wheel, both or neither.
  The shortcuts always scroll it.
- The keys to hold for choosing a window with a click.
- The shortcuts.
- The distance per key press.

On a MacBook without a mouse, turn off both the trackpad and the mouse wheel. The
trackpad then works as usual and the shortcuts scroll the chosen window. Page Up and
Page Down are `fn↑` and `fn↓` there.

## Details

- While offpiste is off, the two scroll shortcuts scroll the window in front.
- If the chosen window is closed or on a hidden space, everything scrolls normally
  and the icon shows an exclamation mark.
- In Preview's Single Page view, scroll to the end of a page and swipe once more to
  turn it. If the page fits its window, each swipe or key press turns one page.
- After a click on a title bar or toolbar, offpiste scrolls the middle of the window.
- Caps Lock can send `⌃⌥⇧⌘` with Karabiner-Elements or Hyperkey. Hyperkey has a
  separate option for mouse clicks, which has to be on.
- Some Karabiner-Elements rules send Escape or F19 when Caps Lock is tapped alone,
  and also after a quick click. offpiste drops one such key press in the 1.2 seconds
  after the click.
- A keyboard knob can send the scroll shortcuts. [KNOB.md](KNOB.md) has an example.
- Tested with Safari, Zen, Mail, Preview, Finder and a few others. A Magic Mouse has not been tested.

## Build

`scripts/mkapp.sh` builds the app, installs it to `/Applications` and starts it. With
`--no-install` it only builds.

offpiste uses a private CoreGraphics function and an undocumented event field, which a
macOS update can change. This command scrolls the front Safari window down and back
and reports whether it moved:

```bash
/Applications/offpiste.app/Contents/MacOS/offpiste check
```

## License

MIT, see [LICENSE](LICENSE).
