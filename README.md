# farscroll

Scrolls a Safari window with the trackpad while the mouse works in another
app. The pointer and the keyboard focus stay where they are. The mouse wheel
keeps scrolling the window under the pointer.

farscroll is a menu bar app for macOS 14 and later. It needs the Accessibility
permission.

## Use

| Shortcut | Effect |
|---|---|
| `⌃⌥S` | Turns the redirect on or off. With a Safari window in front that is not the chosen one, it chooses that window and turns the redirect on. |
| `⌃⌥Page Up`, `⌃⌥Page Down` | Scroll the chosen window, or the front Safari window if none is chosen. They work with the redirect off, too. Holding a key keeps scrolling. |

The Safari window has to be on a visible space. It may be covered by other
windows. If it is closed or on a hidden space, the trackpad scrolls normally
and the menu bar icon shows an exclamation mark.

With the pointer over the chosen window, the trackpad scrolls the spot under
the pointer. From anywhere else it scrolls the middle of the window.

The redirect is off after every start.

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

## Speed

One key press or knob step scrolls 180 points. This command changes the value,
and it takes effect with the next step:

```
defaults write com.rhsev.farscroll step 240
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
