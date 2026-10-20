//! What this program does as CEF's renderer process (the role CEF starts it in with
//! `--type=renderer`): one small, fixed shim in every page, for the pointer lock; and a word to
//! the browser process whenever a frame's focus moves onto or off something editable (a text
//! field has the keyboard: the game's own keys are typed there meanwhile).
//!
//! Chromium drawing off screen has no window to hold the pointer in, so a page's
//! `requestPointerLock()` is refused ("the root document of this element is not valid"). Browser
//! games need it for mouse look, so every page gets a stand-in before its own scripts run:
//! `requestPointerLock()` (after a click or key, as the real one requires) marks the element as
//! holding the pointer, fires `pointerlockchange`, and asks the game, through this process's
//! message to the browser process, to capture the mouse; the game then sends relative movement,
//! which reaches the page as mouse moves of a pointer that never meets the page's edge. Esc in the
//! game (or the page's own `exitPointerLock()`) gives it back. The shim is this file's text and
//! nothing else: no page and no contractor can change what is injected.

use cef::*;

/// The message the shim sends the browser process: one bool argument, locked or not.
pub const POINTER_LOCK_MESSAGE: &str = "agora.pointer_lock";

/// The message a frame sends the browser process when its focus moves: one bool argument, whether
/// what has the focus now is editable. Only this process's own code sends it (no page script can).
pub const EDITING_MESSAGE: &str = "agora.editing";

const NATIVE: &str = "__agoraPointerLock";

const SHIM: &str = r#"(() => {
  const send = window.__agoraPointerLock;
  try { delete window.__agoraPointerLock; } catch (e) {}
  if (typeof send !== "function" || window.__agoraPointerLockShim) return;
  Object.defineProperty(window, "__agoraPointerLockShim", { value: true });
  let held = null;
  const changed = (target) => {
    document.dispatchEvent(new Event("pointerlockchange", { bubbles: true }));
  };
  const lock = function (options) {
    const activated = !navigator.userActivation || navigator.userActivation.isActive;
    if (!this.isConnected || !activated) {
      document.dispatchEvent(new Event("pointerlockerror", { bubbles: true }));
      return Promise.reject(new DOMException("The pointer can only be held after a click or a key.", "NotAllowedError"));
    }
    held = this;
    send(true);
    changed(this);
    return Promise.resolve();
  };
  const unlock = function () {
    if (!held) return;
    held = null;
    send(false);
    changed(null);
  };
  Element.prototype.requestPointerLock = lock;
  Document.prototype.exitPointerLock = unlock;
  Object.defineProperty(Document.prototype, "pointerLockElement", { get() { return held; }, configurable: true });
  Object.defineProperty(window, "__agoraReleasePointer", { value: () => { if (held) unlock.call(document); } });
})();"#;

/// What the game's Esc runs in the frame holding the pointer.
pub const RELEASE: &str = "window.__agoraReleasePointer && window.__agoraReleasePointer();";

wrap_v8_handler! {
    pub struct PointerLockNative {}
    impl V8Handler {
        fn execute(&self, _name: Option<&CefString>, _object: Option<&mut V8Value>, arguments: Option<&[Option<V8Value>]>, _retval: Option<&mut Option<V8Value>>, _exception: Option<&mut CefString>) -> ::std::os::raw::c_int {
            let locked = arguments
                .and_then(|a| a.first())
                .and_then(|v| v.as_ref())
                .map(|v| v.is_bool() == 1 && v.bool_value() == 1)
                .unwrap_or(false);
            let Some(frame) = v8_context_get_current_context().and_then(|c| c.frame()) else { return 1 };
            if let Some(mut message) = process_message_create(Some(&POINTER_LOCK_MESSAGE.into())) {
                if let Some(args) = message.argument_list() {
                    args.set_bool(0, locked as i32);
                }
                frame.send_process_message(ProcessId::BROWSER, Some(&mut message));
            }
            1
        }
    }
}

wrap_render_process_handler! {
    pub struct AgoraRenderProcess {}
    impl RenderProcessHandler {
        fn on_context_created(&self, _browser: Option<&mut Browser>, _frame: Option<&mut Frame>, context: Option<&mut V8Context>) {
            let Some(context) = context else { return };
            let Some(global) = context.global() else { return };
            let mut handler = PointerLockNative::new();
            let Some(mut function) = v8_value_create_function(Some(&NATIVE.into()), Some(&mut handler)) else { return };
            global.set_value_bykey(Some(&NATIVE.into()), Some(&mut function), V8Propertyattribute::default());
            let mut retval = None;
            let mut exception = None;
            context.eval(Some(&SHIM.into()), Some(&"agora://pointer-lock".into()), 1, Some(&mut retval), Some(&mut exception));
        }

        fn on_focused_node_changed(&self, browser: Option<&mut Browser>, frame: Option<&mut Frame>, node: Option<&mut Domnode>) {
            let editable = node.map(|n| n.is_editable() == 1).unwrap_or(false);
            let frame = match frame {
                Some(f) => Some(f.clone()),
                None => browser.and_then(|b| b.main_frame()),
            };
            let Some(frame) = frame else { return };
            if let Some(mut message) = process_message_create(Some(&EDITING_MESSAGE.into())) {
                if let Some(args) = message.argument_list() {
                    args.set_bool(0, editable as i32);
                }
                frame.send_process_message(ProcessId::BROWSER, Some(&mut message));
            }
        }
    }
}
