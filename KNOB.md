# Keyboard knob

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
