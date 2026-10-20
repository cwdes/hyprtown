//! Godot's input as CEF's: keys (with their physical codes, so games read `KeyW` on any
//! layout), the modifiers held, and click counting (CEF wants the 2 of a double click).

use agora_browser_protocol::{ToHost, flags, key_kind, keys};
use godot::classes::{Input, InputEventKey};
use godot::global::{Key, KeyLocation, MouseButtonMask};
use godot::prelude::*;
use std::time::{Duration, Instant};

/// The modifier keys and mouse buttons held now, as CEF flags.
pub fn modifiers_now() -> u32 {
    let input = Input::singleton();
    let mut m = 0;
    if input.is_key_pressed(Key::SHIFT) {
        m |= flags::SHIFT;
    }
    if input.is_key_pressed(Key::CTRL) {
        m |= flags::CONTROL;
    }
    if input.is_key_pressed(Key::ALT) {
        m |= flags::ALT;
    }
    if input.is_key_pressed(Key::META) {
        m |= flags::COMMAND;
    }
    let buttons = input.get_mouse_button_mask();
    if buttons.is_set(MouseButtonMask::LEFT) {
        m |= flags::LEFT_MOUSE;
    }
    if buttons.is_set(MouseButtonMask::MIDDLE) {
        m |= flags::MIDDLE_MOUSE;
    }
    if buttons.is_set(MouseButtonMask::RIGHT) {
        m |= flags::RIGHT_MOUSE;
    }
    m
}

/// The CEF key events for one Godot key event: a key down (and the character it types, if
/// any), or a key up. Empty for an event that is neither.
pub fn key_events(view: u32, event: &Gd<InputEventKey>) -> Vec<ToHost> {
    let pressed = event.is_pressed();
    let keycode = event.get_keycode().ord() as i64;
    let physical = event.get_physical_keycode().ord() as i64;
    let location = match event.get_location() {
        KeyLocation::LEFT => keys::godot::LOCATION_LEFT,
        KeyLocation::RIGHT => keys::godot::LOCATION_RIGHT,
        _ => 0,
    };
    let (shift, ctrl, alt, meta) = (event.is_shift_pressed(), event.is_ctrl_pressed(), event.is_alt_pressed(), event.is_meta_pressed());
    let mut modifiers = 0;
    if shift {
        modifiers |= flags::SHIFT;
    }
    if ctrl {
        modifiers |= flags::CONTROL;
    }
    if alt {
        modifiers |= flags::ALT;
    }
    if meta {
        modifiers |= flags::COMMAND;
    }
    if event.is_echo() {
        modifiers |= flags::IS_REPEAT;
    }
    if keys::is_keypad(physical) {
        modifiers |= flags::IS_KEY_PAD;
    }
    match location {
        keys::godot::LOCATION_LEFT => modifiers |= flags::IS_LEFT,
        keys::godot::LOCATION_RIGHT => modifiers |= flags::IS_RIGHT,
        _ => {}
    }
    // The layout's key for the legacy key code, the physical key when the layout's isn't Latin.
    let mut windows_code = keys::windows_code(if keycode != 0 { keycode } else { physical }, location);
    if windows_code == 0 {
        windows_code = keys::windows_code(physical, location);
    }
    let native_code = keys::native_code(if physical != 0 { physical } else { keycode }, location);
    let unicode = event.get_unicode() as u32;
    let unmodified = {
        let label = event.get_key_label().ord() as u32;
        if (32..0x10000).contains(&label) { char::from_u32(label).map(|c| c.to_lowercase().next().unwrap_or(c) as u16).unwrap_or(0) } else { 0 }
    };
    let mut out = Vec::new();
    if pressed {
        out.push(ToHost::Key { view, kind: key_kind::RAWKEYDOWN, modifiers, windows_code, native_code, character: unicode.min(0xFFFF) as u16, unmodified });
        if let Some(c) = keys::typed_character(unicode, keycode, ctrl, alt, meta) {
            out.push(ToHost::Key { view, kind: key_kind::CHAR, modifiers, windows_code, native_code, character: c, unmodified });
        } else if unicode > 0xFFFF && !ctrl && !meta {
            // Beyond the BMP (an emoji from a compose key): typed as text.
            if let Some(ch) = char::from_u32(unicode) {
                out.push(ToHost::Text { view, text: ch.to_string() });
            }
        }
    } else {
        out.push(ToHost::Key { view, kind: key_kind::KEYUP, modifiers, windows_code, native_code, character: 0, unmodified });
    }
    out
}

/// Counts clicks: a press within 0.5 s and 5 px of the last one, with the same button, is the
/// next of a double or triple click.
#[derive(Default)]
pub struct Clicks {
    last: Option<(Instant, i32, i32, u8)>,
    count: u8,
}

impl Clicks {
    pub fn press(&mut self, x: i32, y: i32, button: u8) -> u8 {
        let now = Instant::now();
        self.count = match self.last {
            Some((t, lx, ly, b)) if b == button && now - t < Duration::from_millis(500) && (lx - x).abs() <= 5 && (ly - y).abs() <= 5 => (self.count % 3) + 1,
            _ => 1,
        };
        self.last = Some((now, x, y, button));
        self.count
    }
    pub fn current(&self) -> u8 {
        self.count.max(1)
    }
}
