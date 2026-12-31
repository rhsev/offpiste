# offpiste

Scrolls one chosen window while you work in another. The pointer and the
keyboard focus stay where they are. The chosen window scrolls with the trackpad,
the mouse wheel or two keys, depending on the settings.

offpiste is a menu bar app for macOS 27.3 and later. It needs the Accessibility
permission. Without it, a window opens at the start that leads to the right place in
System Settings and then explains the use.

With this permission offpiste sees mouse clicks and scrolling, and key presses
for about a second after a window was chosen with a click. It saves none of this and
sends nothing over the network.

## Use

Hold `⌃⌥⇧⌘` (hyper) and click the window that should scroll. The window does not
come forward and does not receive the click. A ring marks the spot.

| Click | Effect |
|---|---|
| hyper click on a window | chooses it and turns the redirect on |
| hyper click on another pane of the chosen window | scrolls that pane from now on |
| hyper right click anywhere | turns the redirect off |

No app receives these clicks. On a trackpad, a hyper right click is a click with
two fingers.

`⌃⌥S` chooses the window in front. The same shortcut turns the redirect off
again.

A click on the menu bar icon opens a menu. It shows the chosen window, turns the
redirect on or off and leads to the settings.

offpiste scrolls the pane that was clicked last in the chosen window, for
example the message list in Mail. After a click on the title bar or toolbar it
scrolls the middle of the window. With the pointer over the chosen window, the
trackpad and the wheel scroll the spot under the pointer.

`⌃⌥Page Up` and `⌃⌥Page Down` scroll the chosen window, too. While the redirect
is off, they scroll the front window. Holding a key keeps scrolling.

The window has to be on a visible space. It may be covered by other windows. If
it is closed or on a hidden space, everything scrolls normally and the icon
shows an exclamation mark.

The redirect is off after every start.

## What scrolls the chosen window

Two checkboxes in the settings decide it. Whatever is not ticked scrolls the
window under the pointer as usual.

| Setup | Trackpad | Mouse wheel |
|---|---|---|
| The mouse works, the trackpad scrolls (default) | on | off |
| The trackpad works, the mouse wheel scrolls | off | on |
| The trackpad works, the keys scroll | off | off |

The keys scroll the chosen window in every setup. With both boxes off, a hyper
click chooses the window for the keys only. A hyper right click releases it, and
the keys scroll the front window again. On a MacBook keyboard Page Up and Page
Down are `fn↑` and `fn↓`.

offpiste recognizes a trackpad by the beginning and end of its gestures. A Magic
Mouse probably counts as a trackpad for that reason, which has not been tested.
Programs that smooth the mouse wheel can blur the difference.

## Settings

The settings are in the menu of the menu bar icon. Changes take effect at
once.

- Open at login, off by default.
- What scrolls the chosen window, the trackpad by default.
- The modifiers for choosing a window with a click. At least two are needed.
- The shortcuts for turning the redirect on or off and for scrolling up and down.
- The distance per key press or knob step, 180 points by default.

The shortcuts in this text are the defaults.

## Apps

Tested on macOS 27.3 with Safari, Zen, Mail, Finder, Things, WezTerm, Strongbox
and the Claude app.

## Hyper key

offpiste reacts to the modifiers, whichever program sends them. A
Karabiner-Elements rule can put them on Caps Lock and send another key when Caps
Lock is tapped alone, often Escape or F19. Karabiner does not see the clicks of a
mouse it leaves alone and would send that key after a quick hyper click. offpiste
drops one Escape or F19 in the 1.2 seconds after such a click.

Hyperkey has a separate option for mouse clicks. While it is off, Caps Lock
works as hyper for keys only, and offpiste does not react to a click with Caps
Lock. Turn the option on in Hyperkey, or choose other modifiers for the click in
the offpiste settings.

## Keyboard knob

Set the two directions of the knob to `⌃⌥Page Up` and `⌃⌥Page Down`, in VIA or
in Karabiner-Elements. This Karabiner rule does it for a Keychron K11 Pro whose
knob sends the volume keys. The volume keys on the same keyboard scroll as well.

```json
{
  "description": "K11 Pro knob scrolls through offpiste",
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

offpiste uses a private CoreGraphics function and an undocumented event field.
This command scrolls the front Safari window down and back and reports whether
it moved:

```
/Applications/offpiste.app/Contents/MacOS/offpiste check
```
