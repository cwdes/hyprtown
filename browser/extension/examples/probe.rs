//! Drives the browser host without Godot, to measure it: frames per second, what audio comes,
//! how long a key takes to change the picture, and a picture of the page at the end.
//!
//!   cargo run --release --example probe -- --host <path/to/agora-browser-host> --url <url>
//!       [--seconds 10] [--size 1920x1080] [--scale 1.5] [--fps 60] [--shot out.ppm]
//!       [--keys] (press Space every 0.5 s and time the next changed frame)
//!       [--click X,Y ...] (clicks there, 2 s after the page loaded and 1.5 s apart, in device pixels)
//!       [--profile name] [--root dir]

use agora_browser::engine::{Engine, Incoming, host_beside};
use agora_browser_protocol::{self as proto, ToClient, ToHost, transport::SharedMemory};
use std::path::PathBuf;
use std::time::{Duration, Instant};

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let arg = |name: &str| args.iter().position(|a| a == name).and_then(|i| args.get(i + 1)).cloned();
    let flag = |name: &str| args.iter().any(|a| a == name);
    let host = arg("--host").map(PathBuf::from).unwrap_or_else(|| host_beside(&std::env::current_exe().unwrap()));
    let url = arg("--url").unwrap_or("https://example.com".into());
    let seconds: f64 = arg("--seconds").and_then(|s| s.parse().ok()).unwrap_or(8.0);
    let (w, h) = arg("--size")
        .and_then(|s| s.split_once('x').map(|(a, b)| (a.parse().unwrap(), b.parse().unwrap())))
        .unwrap_or((1920u32, 1080u32));
    let scale: f32 = arg("--scale").and_then(|s| s.parse().ok()).unwrap_or(1.5);
    let fps: u32 = arg("--fps").and_then(|s| s.parse().ok()).unwrap_or(60);
    let profile = arg("--profile").unwrap_or("probe".into());
    let root = arg("--root").unwrap_or(format!("{}/.cache/agora-browser/probe-profiles", std::env::var("HOME").unwrap()));
    let shot = arg("--shot");
    let clicks_wanted: Vec<(i32, i32)> = args
        .windows(2)
        .filter(|w| w[0] == "--click")
        .filter_map(|w| w[1].split_once(',').map(|(a, b)| (a.parse::<i32>().unwrap(), b.parse::<i32>().unwrap())))
        .collect();

    let started = Instant::now();
    let engine = Engine::start(&host, &root, "/tmp", "en-US").expect("start host");
    engine.send(&ToHost::Open { view: 1, profile, url: url.clone(), width: w, height: h, scale, fps }).unwrap();
    engine.send(&ToHost::Focus { view: 1, focused: true }).unwrap();
    let mut shm: Option<(u32, SharedMemory, u32, u32, usize)> = None;
    let mut last: Option<(u8, u32, u32)> = None;
    let mut frames = 0u64;
    let mut changed_pixels = 0i64;
    let mut first_frame: Option<Duration> = None;
    let mut loaded_at: Option<Instant> = None;
    let mut audio_samples = 0usize;
    let mut audio_peak = 0f32;
    let mut frame_times: Vec<Instant> = Vec::new();
    let mut key_sent: Option<Instant> = None;
    let mut next_key = Instant::now() + Duration::from_secs(3);
    let mut latencies: Vec<f64> = Vec::new();
    let mut clicked = 0usize;
    let deadline = Instant::now() + Duration::from_secs_f64(seconds);
    while Instant::now() < deadline {
        if flag("--keys") && loaded_at.is_some() && key_sent.is_none() && Instant::now() >= next_key {
            for kind in [proto::key_kind::RAWKEYDOWN, proto::key_kind::KEYUP] {
                engine.send(&ToHost::Key { view: 1, kind, modifiers: 0, windows_code: 0x20, native_code: 65, character: 32, unmodified: 32 }).unwrap();
            }
            key_sent = Some(Instant::now());
            next_key = Instant::now() + Duration::from_millis(500);
        }
        if let (Some(&(x, y)), Some(at)) = (clicks_wanted.get(clicked), loaded_at)
            && at.elapsed() > Duration::from_millis(2000 + 1500 * clicked as u64)
        {
            engine.send(&ToHost::MouseMove { view: 1, x, y, modifiers: 0, leave: false }).unwrap();
            for up in [false, true] {
                engine.send(&ToHost::MouseButton { view: 1, x, y, modifiers: 0, button: 0, up, clicks: 1 }).unwrap();
            }
            clicked += 1;
            println!("clicked {x},{y}");
        }
        let Some(m) = engine.recv_timeout(Duration::from_millis(5)) else { continue };
        match m {
            Incoming::Gone => {
                println!("host gone");
                break;
            }
            Incoming::Message(m, fd) => match m {
                ToClient::Ready { chromium, .. } => println!("ready: Chromium {chromium} after {:.2}s", started.elapsed().as_secs_f64()),
                ToClient::Surface { serial, width, height, slot_bytes, .. } => {
                    let map = SharedMemory::map(fd.unwrap(), slot_bytes as usize * 2, false).unwrap();
                    shm = Some((serial, map, width, height, slot_bytes as usize));
                }
                ToClient::Frame { serial, slot, width, height, rects, .. } => {
                    frames += 1;
                    frame_times.push(Instant::now());
                    first_frame.get_or_insert(started.elapsed());
                    changed_pixels += rects.iter().map(|r| r.area()).sum::<i64>();
                    if let Some(t) = key_sent.take() {
                        latencies.push(t.elapsed().as_secs_f64() * 1000.0);
                    }
                    last = Some((slot, width, height));
                    engine.send(&ToHost::FrameDone { view: 1, serial, slot }).unwrap();
                }
                ToClient::Loading { loading: false, .. } => {
                    loaded_at.get_or_insert(Instant::now());
                    println!("loaded after {:.2}s", started.elapsed().as_secs_f64());
                }
                ToClient::Title { title, .. } => println!("title: {title}"),
                ToClient::Address { url, .. } => println!("address: {url}"),
                ToClient::AudioStart { rate, channels, .. } => println!("audio start {rate} Hz, {channels} channels"),
                ToClient::Audio { samples, .. } => {
                    audio_samples += samples.len() / 2;
                    audio_peak = samples.iter().fold(audio_peak, |a, s| a.max(s.abs()));
                }
                ToClient::AudioStop { .. } => println!("audio stop"),
                ToClient::LoadFailed { code, text, url, .. } => println!("load failed {code} {text} {url}"),
                ToClient::Notice { text, .. } => println!("notice: {text}"),
                ToClient::Crashed { reason, .. } => println!("crashed: {reason}"),
                ToClient::Popup { view, url, .. } => println!("popup {view}: {url}"),
                ToClient::Fullscreen { on, .. } => println!("fullscreen {on}"),
                ToClient::PointerLock { locked, .. } => println!("pointer lock {locked}"),
                ToClient::Dialog { kind, message, request, .. } => {
                    println!("dialog {kind}: {message}");
                    engine.send(&ToHost::DialogAnswer { request, ok: true, text: String::new() }).unwrap();
                }
                _ => {}
            },
        }
    }
    let span = match (frame_times.first(), frame_times.last()) {
        (Some(a), Some(b)) if frame_times.len() > 1 => (*b - *a).as_secs_f64(),
        _ => 0.0,
    };
    // Frames in the last 3 seconds (a page settles, a video or game keeps painting).
    let recent = frame_times.iter().filter(|t| t.elapsed() < Duration::from_secs(3)).count();
    println!(
        "frames {frames} (first after {:.2}s), {:.1} fps over {span:.1}s, {:.1} fps in the last 3 s, {:.1} Mpx changed",
        first_frame.map(|d| d.as_secs_f64()).unwrap_or(-1.0),
        if span > 0.0 { (frames - 1) as f64 / span } else { 0.0 },
        recent as f64 / 3.0,
        changed_pixels as f64 / 1e6
    );
    println!("audio: {audio_samples} frames ({:.1} s), peak {audio_peak:.3}", audio_samples as f64 / 48000.0);
    if !latencies.is_empty() {
        latencies.sort_by(|a, b| a.partial_cmp(b).unwrap());
        println!("key to changed frame: median {:.1} ms, min {:.1}, max {:.1} (n={})", latencies[latencies.len() / 2], latencies[0], latencies[latencies.len() - 1], latencies.len());
    }
    if let (Some(path), Some((slot, width, height)), Some((_, map, _, _, slot_bytes))) = (shot, last, &shm) {
        let px = &map.bytes()[slot as usize * slot_bytes..slot as usize * slot_bytes + (width * height * 4) as usize];
        let mut out = format!("P6\n{width} {height}\n255\n").into_bytes();
        for p in px.chunks_exact(4) {
            out.extend_from_slice(&p[..3]);
        }
        std::fs::write(&path, out).unwrap();
        println!("wrote {path}");
    }
    let t = Instant::now();
    engine.shutdown(Duration::from_secs(5));
    println!("shutdown in {:.2}s", t.elapsed().as_secs_f64());
}
