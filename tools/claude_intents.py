"""Select ClaudeAskCard's own hidden/absent Button states on iOS 16."""
import struct


# Do not change the generic Button, Link, or the common visibility helper.
# Check both original instructions and the receiving ABI before writing.
ORIGINAL = {
    0x1a0d54c: 0x97b876d9, 0x1a0d5c0: 0x7100041f, 0x1a0d5c4: 0x52800015,
    0x1a0d5c8: 0x540000a0, 0x1a0d5d8: 0x1a9f17f5, 0x1a0d5ec: 0x97b813e8,
    0x1a0d5f0: 0x97b8e006, 0xad1b68: 0xaa1503e0, 0xeba98: 0xaa0003fc,
    0xebb08: 0x94e0e0e0, 0xebb4c: 0x94e0dedd, 0xebb94: 0x94e0df5e,
    0x1b20254: 0x7100041f, 0x1b20258: 0x540005a0, 0x1b20270: 0x540004e1,
    0x1b202c8: 0x97b476d9, 0x1b20308: 0x52800018, 0x1b2030c: 0x528f44c0,
    0x1b20310: 0x97b43980, 0x1b2031c: 0x97b4d2e1, 0xc03620: 0xaa1803e1,
    0x30e3a00: 0xf9401d04,
}
HIDDEN = {
    # x21 = true on either path into +eba70: opacity 0, no hits, AX hidden.
    0x1a0d5c4: 0x52800035, 0x1a0d5d8: 0x52800035,
    # Take the existing .none branch BEFORE building the intent or label.
    # x24 = tag 1, passed as x1 to storeEnumTagSinglePayload at +1b2031c.
    0x1b20254: 0x52800038, 0x1b20258: 0x1400002d,
}


def hide_ask_buttons(data, log):
    for offset, expected in ORIGINAL.items():
        if struct.unpack_from("<I", data, offset)[0] != expected:
            raise ValueError(f"Claude intent card layout changed at +{offset:x}")
    for offset, replacement in HIDDEN.items():
        struct.pack_into("<I", data, offset, replacement)
    log.append("ClaudeAskCard: hide the intent button or emit Optional.none at two sites")
