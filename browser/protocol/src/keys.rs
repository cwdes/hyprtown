//! Godot keys as Chromium wants them on Linux. A CEF key event carries a Windows virtual-key
//! code (the page's legacy `keyCode`, and what Chromium's shortcuts match), a native key code
//! (on Linux an XKB keycode, evdev + 8: the physical key, which becomes the page's `code`, so
//! WASD stay WASD in a game on any layout) and the character typed.
//!
//! Godot numbers keys in its `Key` enum: printable keys by their Latin character, the rest from
//! `KEY_SPECIAL` (1 << 22) up. The values below are Godot 4's.

pub const SPECIAL: i64 = 1 << 22;

pub mod godot {
    use super::SPECIAL;
    pub const ESCAPE: i64 = SPECIAL + 1;
    pub const TAB: i64 = SPECIAL + 2;
    pub const BACKTAB: i64 = SPECIAL + 3;
    pub const BACKSPACE: i64 = SPECIAL + 4;
    pub const ENTER: i64 = SPECIAL + 5;
    pub const KP_ENTER: i64 = SPECIAL + 6;
    pub const INSERT: i64 = SPECIAL + 7;
    pub const DELETE: i64 = SPECIAL + 8;
    pub const PAUSE: i64 = SPECIAL + 9;
    pub const PRINT: i64 = SPECIAL + 10;
    pub const SYSREQ: i64 = SPECIAL + 11;
    pub const CLEAR: i64 = SPECIAL + 12;
    pub const HOME: i64 = SPECIAL + 13;
    pub const END: i64 = SPECIAL + 14;
    pub const LEFT: i64 = SPECIAL + 15;
    pub const UP: i64 = SPECIAL + 16;
    pub const RIGHT: i64 = SPECIAL + 17;
    pub const DOWN: i64 = SPECIAL + 18;
    pub const PAGEUP: i64 = SPECIAL + 19;
    pub const PAGEDOWN: i64 = SPECIAL + 20;
    pub const SHIFT: i64 = SPECIAL + 21;
    pub const CTRL: i64 = SPECIAL + 22;
    pub const META: i64 = SPECIAL + 23;
    pub const ALT: i64 = SPECIAL + 24;
    pub const CAPSLOCK: i64 = SPECIAL + 25;
    pub const NUMLOCK: i64 = SPECIAL + 26;
    pub const SCROLLLOCK: i64 = SPECIAL + 27;
    pub const F1: i64 = SPECIAL + 28;
    pub const F24: i64 = SPECIAL + 51;
    pub const MENU: i64 = SPECIAL + 66;
    pub const BACK: i64 = SPECIAL + 72;
    pub const FORWARD: i64 = SPECIAL + 73;
    pub const STOP: i64 = SPECIAL + 74;
    pub const REFRESH: i64 = SPECIAL + 75;
    pub const VOLUMEDOWN: i64 = SPECIAL + 76;
    pub const VOLUMEMUTE: i64 = SPECIAL + 77;
    pub const VOLUMEUP: i64 = SPECIAL + 78;
    pub const MEDIAPLAY: i64 = SPECIAL + 84;
    pub const MEDIASTOP: i64 = SPECIAL + 85;
    pub const MEDIAPREVIOUS: i64 = SPECIAL + 86;
    pub const MEDIANEXT: i64 = SPECIAL + 87;
    pub const KP_MULTIPLY: i64 = SPECIAL + 129;
    pub const KP_DIVIDE: i64 = SPECIAL + 130;
    pub const KP_SUBTRACT: i64 = SPECIAL + 131;
    pub const KP_PERIOD: i64 = SPECIAL + 132;
    pub const KP_ADD: i64 = SPECIAL + 133;
    pub const KP_0: i64 = SPECIAL + 134;
    pub const KP_9: i64 = SPECIAL + 143;
    pub const SPACE: i64 = 32;
    /// `KeyLocation`: which of a pair (Shift, Ctrl...) was pressed.
    pub const LOCATION_LEFT: i64 = 1;
    pub const LOCATION_RIGHT: i64 = 2;
}

/// The Windows virtual-key code for a Godot key (its layout key, `keycode`), or 0.
pub fn windows_code(key: i64, location: i64) -> i32 {
    use godot::*;
    let right = location == LOCATION_RIGHT;
    match key {
        0x41..=0x5A => key as i32,               // A-Z
        0x61..=0x7A => (key - 0x20) as i32,      // a-z, should a layout report them so
        0x30..=0x39 => key as i32,               // 0-9
        SPACE => 0x20,
        // Punctuation (US positions; Chromium maps them back per layout).
        59 | 58 => 0xBA,  // ; :
        61 | 43 => 0xBB,  // = +
        44 | 60 => 0xBC,  // , <
        45 | 95 => 0xBD,  // - _
        46 | 62 => 0xBE,  // . >
        47 | 63 => 0xBF,  // / ?
        96 | 126 => 0xC0, // ` ~
        91 | 123 => 0xDB, // [ {
        92 | 124 => 0xDC, // \ |
        93 | 125 => 0xDD, // ] }
        39 | 34 => 0xDE,  // ' "
        167 | 165 => 0xE2,
        ESCAPE => 0x1B,
        TAB | BACKTAB => 0x09,
        BACKSPACE => 0x08,
        ENTER | KP_ENTER => 0x0D,
        INSERT => 0x2D,
        DELETE => 0x2E,
        PAUSE => 0x13,
        PRINT => 0x2C,
        CLEAR => 0x0C,
        HOME => 0x24,
        END => 0x23,
        LEFT => 0x25,
        UP => 0x26,
        RIGHT => 0x27,
        DOWN => 0x28,
        PAGEUP => 0x21,
        PAGEDOWN => 0x22,
        SHIFT => if right { 0xA1 } else { 0xA0 },
        CTRL => if right { 0xA3 } else { 0xA2 },
        ALT => if right { 0xA5 } else { 0xA4 },
        META => if right { 0x5C } else { 0x5B },
        CAPSLOCK => 0x14,
        NUMLOCK => 0x90,
        SCROLLLOCK => 0x91,
        F1..=F24 => 0x70 + (key - F1) as i32,
        MENU => 0x5D,
        BACK => 0xA6,
        FORWARD => 0xA7,
        REFRESH => 0xA8,
        STOP => 0xA9,
        VOLUMEMUTE => 0xAD,
        VOLUMEDOWN => 0xAE,
        VOLUMEUP => 0xAF,
        MEDIANEXT => 0xB0,
        MEDIAPREVIOUS => 0xB1,
        MEDIASTOP => 0xB2,
        MEDIAPLAY => 0xB3,
        KP_0..=KP_9 => 0x60 + (key - KP_0) as i32,
        KP_MULTIPLY => 0x6A,
        KP_ADD => 0x6B,
        KP_SUBTRACT => 0x6D,
        KP_PERIOD => 0x6E,
        KP_DIVIDE => 0x6F,
        _ => 0,
    }
}

/// The Linux evdev scan code of a Godot physical key (`physical_keycode`, named after the US
/// layout's key in that place), or 0.
pub fn evdev_code(key: i64, location: i64) -> i32 {
    use godot::*;
    let right = location == LOCATION_RIGHT;
    const LETTERS: [i32; 26] = [
        30, 48, 46, 32, 18, 33, 34, 35, 23, 36, 37, 38, 50, 49, 24, 25, 16, 19, 31, 20, 22, 47, 17, 45, 21, 44,
    ];
    match key {
        0x41..=0x5A => LETTERS[(key - 0x41) as usize],
        0x31..=0x39 => (key - 0x31 + 2) as i32, // 1-9
        0x30 => 11,
        ESCAPE => 1,
        45 => 12,  // -
        61 => 13,  // =
        BACKSPACE => 14,
        TAB | BACKTAB => 15,
        91 => 26,  // [
        93 => 27,  // ]
        ENTER => 28,
        CTRL => if right { 97 } else { 29 },
        59 => 39,  // ;
        39 => 40,  // '
        96 => 41,  // `
        SHIFT => if right { 54 } else { 42 },
        92 => 43,  // backslash
        44 => 51,  // ,
        46 => 52,  // .
        47 => 53,  // /
        KP_MULTIPLY => 55,
        ALT => if right { 100 } else { 56 },
        SPACE => 57,
        CAPSLOCK => 58,
        F1..=F24 => {
            let n = (key - F1) as i32;
            match n {
                0..=9 => 59 + n,
                10 => 87,
                11 => 88,
                _ => 183 + (n - 12),
            }
        }
        NUMLOCK => 69,
        SCROLLLOCK => 70,
        KP_SUBTRACT => 74,
        KP_ADD => 78,
        KP_PERIOD => 83,
        KP_ENTER => 96,
        KP_DIVIDE => 98,
        PRINT | SYSREQ => 99,
        HOME => 102,
        UP => 103,
        PAGEUP => 104,
        LEFT => 105,
        RIGHT => 106,
        END => 107,
        DOWN => 108,
        PAGEDOWN => 109,
        INSERT => 110,
        DELETE => 111,
        VOLUMEMUTE => 113,
        VOLUMEDOWN => 114,
        VOLUMEUP => 115,
        PAUSE => 119,
        META => if right { 126 } else { 125 },
        MENU => 127,
        BACK => 158,
        FORWARD => 159,
        MEDIANEXT => 163,
        MEDIAPLAY => 164,
        MEDIAPREVIOUS => 165,
        MEDIASTOP => 166,
        REFRESH => 173,
        KP_0..=KP_9 => [82, 79, 80, 81, 75, 76, 77, 71, 72, 73][(key - KP_0) as usize],
        167 | 165 => 86, // the key left of Z on ISO keyboards
        _ => 0,
    }
}

/// The XKB keycode CEF takes as `native_key_code` on Linux, or 0 when the key is unknown.
pub fn native_code(physical_key: i64, location: i64) -> i32 {
    match evdev_code(physical_key, location) {
        0 => 0,
        code => code + 8,
    }
}

/// Whether the key is on the number pad (CEF's IS_KEY_PAD flag).
pub fn is_keypad(physical_key: i64) -> bool {
    use godot::*;
    matches!(physical_key, KP_0..=KP_9 | KP_MULTIPLY | KP_DIVIDE | KP_SUBTRACT | KP_PERIOD | KP_ADD | KP_ENTER)
}

/// The character a key press types into a page, as CEF's CHAR event wants it (UTF-16), or None
/// when the press types nothing: no character, a control combination (Ctrl+C is a shortcut, not
/// text), or a key whose meaning is its keydown (arrows, Tab, Backspace). Enter types a carriage
/// return, as on every platform's Chromium.
pub fn typed_character(unicode: u32, key: i64, ctrl: bool, alt: bool, meta: bool) -> Option<u16> {
    if key == godot::ENTER || key == godot::KP_ENTER {
        return if meta || (ctrl && !alt) { None } else { Some(13) };
    }
    // Ctrl+Alt together is AltGr on many layouts: it types.
    if meta || (ctrl && !alt) || (alt && !ctrl) {
        return None;
    }
    if unicode < 32 || unicode == 127 || unicode > 0xFFFF {
        return None;
    }
    Some(unicode as u16)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn wasd_and_arrows_have_their_physical_codes() {
        // XKB keycodes as `xev` shows them on a US keyboard.
        assert_eq!(native_code('W' as i64, 0), 25);
        assert_eq!(native_code('A' as i64, 0), 38);
        assert_eq!(native_code('S' as i64, 0), 39);
        assert_eq!(native_code('D' as i64, 0), 40);
        assert_eq!(native_code(godot::SPACE, 0), 65);
        assert_eq!(native_code(godot::ESCAPE, 0), 9);
        assert_eq!(native_code(godot::LEFT, 0), 113);
        assert_eq!(native_code(godot::UP, 0), 111);
        assert_eq!(native_code(godot::RIGHT, 0), 114);
        assert_eq!(native_code(godot::DOWN, 0), 116);
        assert_eq!(native_code(godot::SHIFT, godot::LOCATION_LEFT), 50);
        assert_eq!(native_code(godot::SHIFT, godot::LOCATION_RIGHT), 62);
        assert_eq!(native_code(godot::CTRL, godot::LOCATION_LEFT), 37);
        assert_eq!(native_code(godot::ENTER, 0), 36);
        assert_eq!(native_code(godot::F1, 0), 67);
        assert_eq!(native_code(godot::F1 + 11, 0), 96); // F12
        assert_eq!(native_code('1' as i64, 0), 10);
        assert_eq!(native_code('0' as i64, 0), 19);
        assert_eq!(native_code(godot::KP_0 + 5, 0), 84);
    }

    #[test]
    fn every_letter_digit_and_named_key_maps() {
        for k in ('A' as i64)..=('Z' as i64) {
            assert!(native_code(k, 0) > 0 && windows_code(k, 0) == k as i32);
        }
        for k in ('0' as i64)..=('9' as i64) {
            assert!(native_code(k, 0) > 0 && windows_code(k, 0) == k as i32);
        }
        use godot::*;
        for k in [ESCAPE, TAB, BACKSPACE, ENTER, KP_ENTER, INSERT, DELETE, HOME, END, LEFT, UP, RIGHT, DOWN, PAGEUP, PAGEDOWN,
                  SHIFT, CTRL, ALT, META, CAPSLOCK, SPACE, F1, F1 + 11, MENU, KP_0, KP_9, KP_ADD] {
            assert!(native_code(k, 0) > 0, "native {k}");
            assert!(windows_code(k, 0) > 0, "windows {k}");
        }
        // Each physical key has its own code.
        let mut seen = std::collections::HashSet::new();
        let keys: Vec<i64> = (('A' as i64)..=('Z' as i64)).chain(('0' as i64)..=('9' as i64)).chain([45, 61, 91, 93, 59, 39, 96, 92, 44, 46, 47]).collect();
        for k in keys {
            assert!(seen.insert(evdev_code(k, 0)), "duplicate code for {k}");
        }
    }

    #[test]
    fn windows_codes_follow_chromium() {
        assert_eq!(windows_code(godot::ESCAPE, 0), 0x1B);
        assert_eq!(windows_code(godot::ENTER, 0), 0x0D);
        assert_eq!(windows_code(godot::F1 + 4, 0), 0x74); // F5
        assert_eq!(windows_code(59, 0), 0xBA);
        assert_eq!(windows_code(godot::SHIFT, godot::LOCATION_RIGHT), 0xA1);
        assert_eq!(windows_code(12345678, 0), 0);
    }

    #[test]
    fn characters_are_typed_only_when_they_are_text() {
        assert_eq!(typed_character('a' as u32, 'A' as i64, false, false, false), Some('a' as u16));
        assert_eq!(typed_character('A' as u32, 'A' as i64, false, false, false), Some('A' as u16));
        assert_eq!(typed_character('é' as u32, 'E' as i64, false, false, false), Some('é' as u16));
        assert_eq!(typed_character('c' as u32, 'C' as i64, true, false, false), None);
        assert_eq!(typed_character('@' as u32, 'Q' as i64, true, true, false), Some('@' as u16)); // AltGr
        assert_eq!(typed_character(0, godot::ENTER, false, false, false), Some(13));
        assert_eq!(typed_character(0, godot::LEFT, false, false, false), None);
        assert_eq!(typed_character(9, godot::TAB, false, false, false), None);
        assert_eq!(typed_character(0x1F600, 0, false, false, false), None);
    }
}
