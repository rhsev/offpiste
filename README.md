# farscroll

Scrolls one chosen window with the trackpad while the mouse works in another
app. The pointer and the keyboard focus stay where they are. The mouse wheel
keeps scrolling the window under the pointer.

farscroll is a menu bar app for macOS 27.3 and later. It needs the Accessibility
permission. Without it, a window opens at the start that leads to the right place in
System Settings and then explains the use.

With this permission farscroll sees mouse clicks and scrolling, and key presses
for about a second after a window was chosen with a click. It saves none of this and
sends nothing over the network.

## Use

Hold `⌃⌥⇧⌘` (hyper) and click the window that should scroll. The window does not
come forward and does not receive the click. A ring marks the spot.

| Hyper click on | Effect |
|---|---|
| a window | chooses it and turns the redirect on |
| another pane of the chosen window | scrolls that pane from now on |
| the same spot of the chosen window | turns the redirect off |

`⌃⌥S` or a click on the menu bar icon chooses the window in front. The same
shortcut or click turns the redirect off again.

farscroll scrolls the pane that was clicked last in the chosen window, for
example the message list in Mail. After a click on the title bar or toolbar it
scrolls the middle of the window. With the pointer over the chosen window, the
trackpad scrolls the spot under the pointer.

`⌃⌥Page Up` and `⌃⌥Page Down` scroll the chosen window, too. They work with the
redirect off, and they scroll the front window if none has been chosen. Holding
a key keeps scrolling.

A right click on the icon opens the menu, which shows the chosen window.

The window has to be on a visible space. It may be covered by other windows. If
it is closed or on a hidden space, the trackpad scrolls normally and the icon
shows an exclamation mark.

The redirect is off after every start.

## Settings

A right click on the menu bar icon leads to the settings. Changes take effect at
once.

- Open at login, off by default.
- The modifiers for choosing a window with a click. At least two are needed.
- The shortcuts for the trackpad redirect and for scrolling up and down.
- The distance per key press or knob step, 180 points by default.

The shortcuts in this text are the defaults.

## Apps

Tested on macOS 27.3 with Safari, Zen, Mail, Finder, Things, WezTerm, Strongbox
and the Claude app.

## Hyper key

farscroll reacts to the modifiers, whichever program sends them. A
Karabiner-Elements rule can put them on Caps Lock and send F19 when Caps Lock is
tapped alone. Karabiner does not see the clicks of a mouse it leaves alone and
would send F19 after a quick hyper click. farscroll drops F19 for 1.2 seconds
after such a click.

## Keyboard knob

Set the two directions of the knob to `⌃⌥Page Up` and `⌃⌥Page Down`, in VIA or
in Karabiner-Elements. This Karabiner rule does it for a Keychron K11 Pro whose
knob sends the volume keys. The volume keys on the same keyboard scroll as well.

```json
{
  "description": "K11 Pro knob scrolls through farscroll",
  "manipulators": [
    {
      "type": "basic",
      "from": { "consumer_key_code": "volume_increment" },
      "to": [{ "key_code": "page_down", "modifiers": ["left_control", "left_option"] }],
      "conditions": [{ "type": "device_if", "identifiers": [{ "vendor_id": 13364, "product_id": 697 }] }]
    },
    {
      "type": "basic",
      "from": { "consumer_key_code": "volume_decrement" },
      "to": [{ "key_code": "page_up", "modifiers": ["left_control", "left_option"] }],
      "conditions": [{ "type": "device_if", "identifiers": [{ "vendor_id": 13364, "product_id": 697 }] }]
    }
  ]
}
```

The volume keys sit on an interface of the K11 Pro that also reports as a mouse.
Karabiner-Elements leaves such devices alone by default. Turn on "Modify events"
for it in the Devices settings, or add this to the profile:

```json
"devices": [
  {
    "identifiers": {
      "is_keyboard": true, "is_pointing_device": true,
      "product_id": 697, "vendor_id": 13364
    },
    "ignore": false
  }
]
```

## Build

`scripts/mkapp.sh` builds the app, installs it to `/Applications` and starts it.
With `--no-install` it only builds.

## After a macOS update

farscroll uses a private CoreGraphics function and an undocumented event field.
This command scrolls the front Safari window down and back and reports whether
it moved:

```
/Applications/farscroll.app/Contents/MacOS/farscroll check
```
