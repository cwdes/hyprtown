//! Hyprtown's world browser: a GDExtension that shows pages from `agora-browser-host` (a CEF
//! browser in its own processes) on surfaces in the world.
//!
//! `BrowserEngine` (static methods) starts and stops the host and pumps its messages once a
//! frame; `BrowserView` is one page: its picture as an `ImageTexture`, its sound fed to a pair
//! of `AudioStreamPlayer3D`s (the screen's left and right edges), and the input the world sends
//! it. Nothing here decides what may be opened beyond the address rules: that, and who may use
//! a screen, is the world's (`scripts/browser/`).

pub mod engine;
mod gpu;
mod input;
mod view;

use godot::init::*;

pub use view::{BrowserEngine, BrowserView};

struct AgoraBrowser;

#[gdextension]
unsafe impl ExtensionLibrary for AgoraBrowser {
    fn on_main_loop_frame() {
        view::poll_once();
    }

    fn on_stage_deinit(stage: InitStage) {
        if stage == InitStage::Scene {
            view::stop_engine();
            gpu::shutdown();
        }
    }
}
