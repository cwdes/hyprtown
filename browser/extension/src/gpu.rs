//! A page's picture on the GPU (DECISIONS 106): a texture of Godot's own rendering device with a full chain of
//! mipmaps (so a page seen smaller than it is drawn is averaged, not sampled: no shimmer or moiré at a distance or an
//! angle), filled from the host's shared memory a changed rectangle at a time, the mipmaps remade on the GPU for just
//! the part that changed.
//!
//! The bytes reach the GPU without passing through the main thread when Vulkan allows it ("mapped"): each page has a
//! small ring of *staging images*, linear Vulkan images in host-visible memory this library maps and Godot's device
//! reads (wrapped with `texture_create_from_extension`); the changed rectangles are copied into one by a pool of
//! threads, and a compute pass on the main thread (a handful of dispatches, well under a millisecond) moves them into
//! the page and redraws its mipmaps. A staging image is written again only once the frames that read it have finished
//! (Godot's frames in flight, `get_frame_delay()`). Without Vulkan (another driver) the rectangles go through an RD
//! storage buffer instead ("buffer": one copy on the main thread), and without a rendering device at all (headless,
//! the Compatibility renderer) through an `ImageTexture` with mipmaps made on the CPU ("cpu").
//!
//! Importing Chromium's own GPU texture (a dma-buf) instead was looked at and is not possible here: Godot 4.7's Vulkan
//! device enables `VK_KHR_external_memory_fd` (opaque descriptors) but not `VK_EXT_external_memory_dma_buf`,
//! `VK_EXT_image_drm_format_modifier` or `VK_EXT_external_memory_host`, and a GDExtension can't add device extensions;
//! `report()` checks this on the running device.

use agora_browser_protocol::Rect;
use ash::vk;
use ash::vk::Handle;
use godot::classes::image::Format;
use godot::classes::rendering_device::{DataFormat, DriverResource, ShaderLanguage, ShaderStage, TextureSamples, TextureSliceType, TextureType, TextureUsageBits, UniformType};
use godot::classes::{Engine as GodotEngine, Image, ImageTexture, RdShaderSource, RdTextureFormat, RdTextureView, RdUniform, RenderingDevice, RenderingServer, Texture2D, Texture2Drd};
use godot::prelude::*;
use std::cell::RefCell;
use std::rc::Rc;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{OnceLock, mpsc};
use std::time::Instant;

/// Changed bytes up to this are copied on the main thread at once (a fifth of a millisecond or so): typing, a cursor,
/// a spinner reach the screen in the frame they arrive. More go to the copy threads and reach it a frame later.
const SYNC_BYTES: usize = 2 << 20;
/// More rectangles than this in one upload are drawn as the one that holds them all.
const MOST_RECTS: usize = 16;
/// Staging images per page (enough for one upload a frame with Godot's frames in flight).
const RING: usize = 3;
const NO_DEVICE: &str = "no rendering device";

const STAGE_IMAGE: &str = r#"#version 450
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(set = 0, binding = 0, rgba8) uniform restrict readonly image2D staged;
layout(set = 0, binding = 1, rgba8) uniform restrict writeonly image2D page;
layout(push_constant, std430) uniform Params { ivec4 rect; ivec4 source; } params;
void main() {
	ivec2 p = ivec2(gl_GlobalInvocationID.xy);
	if (p.x >= params.rect.z || p.y >= params.rect.w) {
		return;
	}
	ivec2 at = params.rect.xy + p;
	imageStore(page, at, imageLoad(staged, at));
}
"#;

const STAGE_BUFFER: &str = r#"#version 450
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(set = 0, binding = 0, std430) restrict readonly buffer Staged { uint pixels[]; } staged;
layout(set = 0, binding = 1, rgba8) uniform restrict writeonly image2D page;
layout(push_constant, std430) uniform Params { ivec4 rect; ivec4 source; } params;
void main() {
	ivec2 p = ivec2(gl_GlobalInvocationID.xy);
	if (p.x >= params.rect.z || p.y >= params.rect.w) {
		return;
	}
	uint packed = staged.pixels[params.source.x + p.y * params.source.y + p.x];
	imageStore(page, params.rect.xy + p, unpackUnorm4x8(packed));
}
"#;

// One mip level from the one above it: each pixel the average of the four under it, in linear light (the page is
// sRGB), so black text on white thins out as it would on a real screen instead of thickening.
const DOWNSAMPLE: &str = r#"#version 450
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(set = 0, binding = 0, rgba8) uniform restrict readonly image2D above;
layout(set = 0, binding = 1, rgba8) uniform restrict writeonly image2D below;
layout(push_constant, std430) uniform Params { ivec4 rect; ivec4 source; } params;
vec3 to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}
vec3 to_srgb(vec3 c) {
	return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), c));
}
void main() {
	ivec2 p = ivec2(gl_GlobalInvocationID.xy);
	if (p.x >= params.rect.z || p.y >= params.rect.w) {
		return;
	}
	ivec2 at = params.rect.xy + p;
	ivec2 s = at * 2;
	ivec2 last = params.source.xy - 1;
	vec4 a = imageLoad(above, min(s, last));
	vec4 b = imageLoad(above, min(s + ivec2(1, 0), last));
	vec4 c = imageLoad(above, min(s + ivec2(0, 1), last));
	vec4 d = imageLoad(above, min(s + ivec2(1, 1), last));
	vec3 sum = to_linear(a.rgb) + to_linear(b.rgb) + to_linear(c.rgb) + to_linear(d.rgb);
	imageStore(below, at, vec4(to_srgb(sum * 0.25), (a.a + b.a + c.a + d.a) * 0.25));
}
"#;

// ---------------------------------------------------------------------------------------------
// The copy threads

struct Row {
    src: usize,
    dst: usize,
    len: usize,
}

/// Rows to copy, split among the pool's threads. The memory both ends point into is kept alive by whoever made the
/// job until `done()` (the page waits for it before letting go of either).
pub struct Job {
    rows: Vec<Row>,
    parts: usize,
    left: AtomicUsize,
    micros: AtomicUsize,
}

impl Job {
    fn run(&self, part: usize) {
        let start = Instant::now();
        let chunk = self.rows.len().div_ceil(self.parts);
        let end = ((part + 1) * chunk).min(self.rows.len());
        for row in self.rows.get(part * chunk..end).unwrap_or(&[]) {
            unsafe { std::ptr::copy_nonoverlapping(row.src as *const u8, row.dst as *mut u8, row.len) };
        }
        self.micros.fetch_max(start.elapsed().as_micros() as usize, Ordering::Relaxed);
        self.left.fetch_sub(1, Ordering::Release);
    }
    fn done(&self) -> bool {
        self.left.load(Ordering::Acquire) == 0
    }
    fn wait(&self) {
        while !self.done() {
            std::thread::yield_now();
        }
    }
}

struct Pool {
    workers: Vec<mpsc::Sender<(std::sync::Arc<Job>, usize)>>,
}

fn pool() -> &'static Pool {
    static POOL: OnceLock<Pool> = OnceLock::new();
    POOL.get_or_init(|| {
        let cores = std::thread::available_parallelism().map(|n| n.get()).unwrap_or(4);
        let count = (cores / 2).clamp(1, 4);
        let workers = (0..count)
            .map(|i| {
                let (tx, rx) = mpsc::channel::<(std::sync::Arc<Job>, usize)>();
                std::thread::Builder::new()
                    .name(format!("agora-browser-copy-{i}"))
                    .spawn(move || {
                        while let Ok((job, part)) = rx.recv() {
                            job.run(part);
                        }
                    })
                    .expect("a copy thread");
                tx
            })
            .collect();
        Pool { workers }
    })
}

fn copy_async(rows: Vec<Row>) -> std::sync::Arc<Job> {
    let pool = pool();
    let parts = pool.workers.len().min(rows.len()).max(1);
    let job = std::sync::Arc::new(Job { rows, parts, left: AtomicUsize::new(parts), micros: AtomicUsize::new(0) });
    for (part, worker) in pool.workers.iter().take(parts).enumerate() {
        if worker.send((job.clone(), part)).is_err() {
            job.run(part);
        }
    }
    job
}

// ---------------------------------------------------------------------------------------------
// Godot's rendering device, and Vulkan beside it

struct Vulkan {
    _entry: ash::Entry,
    instance: ash::Instance,
    device: ash::Device,
    physical: vk::PhysicalDevice,
    memory: vk::PhysicalDeviceMemoryProperties,
}

/// A staging image: linear, in memory this library maps.
struct Mapped {
    image: vk::Image,
    memory: vk::DeviceMemory,
    ptr: usize,
    pitch: usize,
}

struct Pipeline {
    shader: Rid,
    pipeline: Rid,
}

struct Gpu {
    rd: Gd<RenderingDevice>,
    vulkan: Option<Vulkan>,
    why_not_mapped: String,
    stage_image: Pipeline,
    stage_buffer: Pipeline,
    down: Pipeline,
    /// What a page let go of, freed once the frames that may still use it have finished.
    graveyard: RefCell<Vec<(i64, Vec<Rid>, Vec<Mapped>)>>,
    /// False once the game is closing (the device goes soon after): pages let go of nothing more.
    alive: std::cell::Cell<bool>,
}

thread_local! {
    static GPU: RefCell<Option<Option<Rc<Gpu>>>> = const { RefCell::new(None) };
}

fn frames_drawn() -> i64 {
    GodotEngine::singleton().get_frames_drawn() as i64
}

fn compile(rd: &mut Gd<RenderingDevice>, name: &str, code: &str) -> Result<Pipeline, String> {
    let mut source = RdShaderSource::new_gd();
    source.set_language(ShaderLanguage::GLSL);
    source.set_stage_source(ShaderStage::COMPUTE, code);
    let spirv = rd.shader_compile_spirv_from_source(&source).ok_or_else(|| format!("{name}: no compiler"))?;
    let error = spirv.get_stage_compile_error(ShaderStage::COMPUTE);
    if !error.is_empty() {
        return Err(format!("{name}: {error}"));
    }
    let shader = rd.shader_create_from_spirv_ex(&spirv).name(name).done();
    if !shader.is_valid() {
        return Err(format!("{name}: not created"));
    }
    let pipeline = rd.compute_pipeline_create(shader);
    Ok(Pipeline { shader, pipeline })
}

impl Vulkan {
    fn new(rd: &Gd<RenderingDevice>) -> Result<Vulkan, String> {
        if RenderingServer::singleton().get_current_rendering_driver_name().to_string() != "vulkan" {
            return Err("the renderer isn't Vulkan".into());
        }
        let instance = rd.get_driver_resource(DriverResource::TOPMOST_OBJECT, Rid::Invalid, 0);
        let physical = rd.get_driver_resource(DriverResource::PHYSICAL_DEVICE, Rid::Invalid, 0);
        let device = rd.get_driver_resource(DriverResource::LOGICAL_DEVICE, Rid::Invalid, 0);
        if instance == 0 || physical == 0 || device == 0 {
            return Err("Godot didn't give its Vulkan device".into());
        }
        let entry = unsafe { ash::Entry::load() }.map_err(|e| format!("no Vulkan loader: {e}"))?;
        let instance = unsafe { ash::Instance::load(entry.static_fn(), vk::Instance::from_raw(instance)) };
        let device = unsafe { ash::Device::load(instance.fp_v1_0(), vk::Device::from_raw(device)) };
        let physical = vk::PhysicalDevice::from_raw(physical);
        let features = unsafe { instance.get_physical_device_format_properties(physical, vk::Format::R8G8B8A8_UNORM) };
        if !features.linear_tiling_features.contains(vk::FormatFeatureFlags::STORAGE_IMAGE) {
            return Err("linear RGBA8 images can't be storage images on this GPU".into());
        }
        let memory = unsafe { instance.get_physical_device_memory_properties(physical) };
        Ok(Vulkan { _entry: entry, instance, device, physical, memory })
    }

    /// Whether the device has the command `name` (only an enabled extension's commands are there).
    fn has(&self, name: &std::ffi::CStr) -> bool {
        unsafe { (self.instance.fp_v1_0().get_device_proc_addr)(self.device.handle(), name.as_ptr()) }.is_some()
    }

    fn staging(&self, width: u32, height: u32) -> Result<Mapped, String> {
        let info = vk::ImageCreateInfo::default()
            .image_type(vk::ImageType::TYPE_2D)
            .format(vk::Format::R8G8B8A8_UNORM)
            .extent(vk::Extent3D { width, height, depth: 1 })
            .mip_levels(1)
            .array_layers(1)
            .samples(vk::SampleCountFlags::TYPE_1)
            .tiling(vk::ImageTiling::LINEAR)
            .usage(vk::ImageUsageFlags::STORAGE)
            .sharing_mode(vk::SharingMode::EXCLUSIVE)
            .initial_layout(vk::ImageLayout::PREINITIALIZED);
        let image = unsafe { self.device.create_image(&info, None) }.map_err(|e| format!("staging image: {e}"))?;
        let needs = unsafe { self.device.get_image_memory_requirements(image) };
        // Host-visible, coherent memory on the host's side (written by the CPU once, read by the GPU once).
        let wanted = vk::MemoryPropertyFlags::HOST_VISIBLE | vk::MemoryPropertyFlags::HOST_COHERENT;
        let types = &self.memory.memory_types[..self.memory.memory_type_count as usize];
        let pick = |want: vk::MemoryPropertyFlags, avoid: vk::MemoryPropertyFlags| {
            types.iter().enumerate().position(|(i, t)| needs.memory_type_bits & (1 << i) != 0 && t.property_flags.contains(wanted | want) && !t.property_flags.intersects(avoid))
        };
        let vram = std::env::var("AGORA_BROWSER_STAGING").map(|v| v != "host").unwrap_or(true);
        let first = if vram { pick(vk::MemoryPropertyFlags::DEVICE_LOCAL, vk::MemoryPropertyFlags::empty()) } else { pick(vk::MemoryPropertyFlags::empty(), vk::MemoryPropertyFlags::DEVICE_LOCAL) };
        let Some(kind) = first.or_else(|| pick(vk::MemoryPropertyFlags::empty(), vk::MemoryPropertyFlags::empty())) else {
            unsafe { self.device.destroy_image(image, None) };
            return Err("no host-visible memory for a linear image".into());
        };
        let alloc = vk::MemoryAllocateInfo::default().allocation_size(needs.size).memory_type_index(kind as u32);
        let memory = match unsafe { self.device.allocate_memory(&alloc, None) } {
            Ok(m) => m,
            Err(e) => {
                unsafe { self.device.destroy_image(image, None) };
                return Err(format!("staging memory: {e}"));
            }
        };
        let fail = |what: String| {
            unsafe {
                self.device.destroy_image(image, None);
                self.device.free_memory(memory, None);
            }
            Err(what)
        };
        if let Err(e) = unsafe { self.device.bind_image_memory(image, memory, 0) } {
            return fail(format!("binding staging memory: {e}"));
        }
        let ptr = match unsafe { self.device.map_memory(memory, 0, vk::WHOLE_SIZE, vk::MemoryMapFlags::empty()) } {
            Ok(p) => p as usize,
            Err(e) => return fail(format!("mapping staging memory: {e}")),
        };
        let layout = unsafe {
            self.device.get_image_subresource_layout(image, vk::ImageSubresource { aspect_mask: vk::ImageAspectFlags::COLOR, mip_level: 0, array_layer: 0 })
        };
        if (layout.row_pitch as usize) < width as usize * 4 {
            return fail("staging rows too short".into());
        }
        Ok(Mapped { image, memory, ptr: ptr + layout.offset as usize, pitch: layout.row_pitch as usize })
    }

    fn destroy(&self, mapped: Mapped) {
        unsafe {
            self.device.unmap_memory(mapped.memory);
            self.device.destroy_image(mapped.image, None);
            self.device.free_memory(mapped.memory, None);
        }
    }
}

impl Gpu {
    /// Godot's rendering device and the passes, made once; None where there is no device (headless, Compatibility)
    /// or the device is driven from another thread.
    fn get() -> Option<Rc<Gpu>> {
        GPU.with(|g| {
            if let Some(made) = g.borrow().as_ref() {
                return made.clone();
            }
            let made = Gpu::make()
                .map_err(|e| {
                    // No device at all (headless, the Compatibility renderer) is expected; anything else is said.
                    if e != NO_DEVICE {
                        godot_warn!("agora_browser: pages fall back to the CPU ({e})");
                    }
                })
                .ok()
                .map(Rc::new);
            *g.borrow_mut() = Some(made.clone());
            made
        })
    }

    fn make() -> Result<Gpu, String> {
        let server = RenderingServer::singleton();
        let mut rd = server.get_rendering_device().ok_or(NO_DEVICE)?;
        if !server.is_on_render_thread() {
            return Err("rendering runs on its own thread".into());
        }
        let stage_image = compile(&mut rd, "agora_browser_stage_image", STAGE_IMAGE)?;
        let stage_buffer = compile(&mut rd, "agora_browser_stage_buffer", STAGE_BUFFER)?;
        let down = compile(&mut rd, "agora_browser_downsample", DOWNSAMPLE)?;
        let (vulkan, why_not_mapped) = match Vulkan::new(&rd) {
            Ok(v) => (Some(v), String::new()),
            Err(e) => (None, e),
        };
        Ok(Gpu { rd, vulkan, why_not_mapped, stage_image, stage_buffer, down, graveyard: RefCell::new(Vec::new()), alive: std::cell::Cell::new(true) })
    }

    fn rd(&self) -> Gd<RenderingDevice> {
        self.rd.clone()
    }

    fn retire(&self, rids: Vec<Rid>, mapped: Vec<Mapped>) {
        if !self.alive.get() {
            return;
        }
        let mut rd = self.rd();
        // RD defers freeing what a frame in flight still uses; the staging images under its views wait longer.
        for rid in rids.iter().filter(|r| r.is_valid()) {
            rd.free_rid(*rid);
        }
        if !mapped.is_empty() {
            self.graveyard.borrow_mut().push((frames_drawn(), Vec::new(), mapped));
        }
    }

    fn bury(&self) {
        let delay = self.rd.get_frame_delay() as i64 + 2;
        let now = frames_drawn();
        let mut grave = self.graveyard.borrow_mut();
        let (old, keep): (Vec<_>, Vec<_>) = grave.drain(..).partition(|(at, _, _)| now - at > delay);
        *grave = keep;
        drop(grave);
        if let Some(v) = self.vulkan.as_ref() {
            for (_, _, mapped) in old {
                for m in mapped {
                    v.destroy(m);
                }
            }
        }
    }
}

/// Pumps what pages let go of (once a frame).
pub fn tick() {
    if let Some(gpu) = GPU.with(|g| g.borrow().clone().flatten()) {
        gpu.bury();
    }
}

/// The game is closing (the extension's scene level ends, the rendering device is still there): the passes are freed,
/// and pages still open let go of nothing more (the device goes with everything on it).
pub fn shutdown() {
    if let Some(gpu) = GPU.with(|g| g.borrow_mut().take().flatten()) {
        let mut rd = gpu.rd();
        for p in [&gpu.stage_image, &gpu.stage_buffer, &gpu.down] {
            // Freeing a shader frees its pipeline.
            rd.free_rid(p.shader);
        }
        gpu.alive.set(false);
    }
}

/// How pages reach the GPU here, and what the device offers for importing Chromium's own textures.
pub fn report() -> VarDictionary {
    let mut d = VarDictionary::new();
    match Gpu::get() {
        None => {
            d.set("path", "cpu");
        }
        Some(gpu) => {
            d.set("path", if gpu.vulkan.is_some() { "mapped" } else { "buffer" });
            d.set("why_not_mapped", gpu.why_not_mapped.as_str());
            if let Some(v) = gpu.vulkan.as_ref() {
                // Only an enabled extension's commands are found on the device.
                d.set("external_memory_fd", v.has(c"vkGetMemoryFdKHR"));
                d.set("image_drm_format_modifier", v.has(c"vkGetImageDrmFormatModifierPropertiesEXT"));
                d.set("external_memory_host", v.has(c"vkGetMemoryHostPointerPropertiesEXT"));
                let props = unsafe { v.instance.get_physical_device_properties(v.physical) };
                let name = props.device_name_as_c_str().map(|c| c.to_string_lossy().into_owned()).unwrap_or_default();
                d.set("device", name.as_str());
            }
        }
    }
    d
}

// ---------------------------------------------------------------------------------------------
// A page's picture

struct Staging {
    /// The image Godot reads (a texture from an extension) or the storage buffer.
    rid: Rid,
    set: Rid,
    mapped: Option<Mapped>,
    used_at: i64,
}

struct GpuPage {
    gpu: Rc<Gpu>,
    width: u32,
    height: u32,
    mips: u32,
    page: Rid,
    views: Vec<Rid>,
    down_sets: Vec<Rid>,
    stagings: Vec<Staging>,
}

impl GpuPage {
    fn new(gpu: Rc<Gpu>, width: u32, height: u32) -> Result<GpuPage, String> {
        let mut rd = gpu.rd();
        let mips = 32 - width.max(height).leading_zeros();
        let mut format = RdTextureFormat::new_gd();
        format.set_format(DataFormat::R8G8B8A8_UNORM);
        format.set_width(width);
        format.set_height(height);
        format.set_depth(1);
        format.set_array_layers(1);
        format.set_mipmaps(mips);
        format.set_texture_type(TextureType::TYPE_2D);
        format.set_samples(TextureSamples::SAMPLES_1);
        format.set_usage_bits(TextureUsageBits::SAMPLING_BIT | TextureUsageBits::STORAGE_BIT | TextureUsageBits::CAN_COPY_FROM_BIT | TextureUsageBits::CAN_UPDATE_BIT);
        // Sampled as sRGB by the screen's material (`source_color`), written as UNORM here.
        format.add_shareable_format(DataFormat::R8G8B8A8_UNORM);
        format.add_shareable_format(DataFormat::R8G8B8A8_SRGB);
        let page = rd.texture_create(&format, &RdTextureView::new_gd());
        if !page.is_valid() {
            return Err("the page's texture".into());
        }
        let mut made = GpuPage { gpu: gpu.clone(), width, height, mips, page, views: Vec::new(), down_sets: Vec::new(), stagings: Vec::new() };
        let mut view = RdTextureView::new_gd();
        view.set_format_override(DataFormat::R8G8B8A8_UNORM);
        for mip in 0..mips {
            let v = rd.texture_create_shared_from_slice_ex(&view, page, 0, mip).mipmaps(1).slice_type(TextureSliceType::SLICE_2D).done();
            if !v.is_valid() {
                return Err(format!("mip {mip}'s view"));
            }
            made.views.push(v);
        }
        for mip in 1..mips as usize {
            let set = uniform_set(&mut rd, gpu.down.shader, UniformType::IMAGE, made.views[mip - 1], made.views[mip]);
            made.down_sets.push(set);
        }
        if let Some(v) = gpu.vulkan.as_ref() {
            for _ in 0..RING {
                match v.staging(width, height) {
                    Ok(mapped) => {
                        let rid = rd
                            .texture_create_from_extension_ex(TextureType::TYPE_2D, DataFormat::R8G8B8A8_UNORM, TextureSamples::SAMPLES_1, TextureUsageBits::STORAGE_BIT, mapped.image.as_raw(), width as u64, height as u64, 1, 1)
                            .mipmaps(1)
                            .done();
                        if !rid.is_valid() {
                            v.destroy(mapped);
                            break;
                        }
                        let set = uniform_set(&mut rd, gpu.stage_image.shader, UniformType::IMAGE, rid, made.views[0]);
                        made.stagings.push(Staging { rid, set, mapped: Some(mapped), used_at: frames_drawn() });
                    }
                    Err(e) => {
                        godot_warn!("agora_browser: {e}; this page goes through a buffer");
                        break;
                    }
                }
            }
            // Godot moves each staging image into the layout it reads it in once, on its first use: that happens now,
            // before anything is written into one (a write before it could be thrown away).
            for s in &made.stagings {
                made.dispatch(gpu.stage_image.pipeline, s.set, &[Rect::new(0, 0, 0, 0)], &[[0, 0, 0, 0]]);
            }
        }
        if made.stagings.is_empty() {
            let rid = rd.storage_buffer_create(width * height * 4);
            if !rid.is_valid() {
                return Err("the page's staging buffer".into());
            }
            let set = uniform_set(&mut rd, gpu.stage_buffer.shader, UniformType::STORAGE_BUFFER, rid, made.views[0]);
            made.stagings.push(Staging { rid, set, mapped: None, used_at: i64::MIN / 2 });
        }
        Ok(made)
    }

    fn mapped(&self) -> bool {
        self.stagings.first().is_some_and(|s| s.mapped.is_some())
    }

    /// A staging image the GPU has finished reading, if any.
    fn free_staging(&self) -> Option<usize> {
        let delay = self.gpu.rd.get_frame_delay() as i64;
        let now = frames_drawn();
        (0..self.stagings.len()).find(|&i| self.stagings[i].mapped.is_none() || now - self.stagings[i].used_at >= delay)
    }

    /// One compute list: `rects[i]` drawn with `sources[i]` (or `sources[0]` for all).
    fn dispatch(&self, pipeline: Rid, set: Rid, rects: &[Rect], sources: &[[i32; 4]]) {
        let mut rd = self.gpu.rd();
        let list = rd.compute_list_begin();
        rd.compute_list_bind_compute_pipeline(list, pipeline);
        rd.compute_list_bind_uniform_set(list, set, 0);
        for (i, r) in rects.iter().enumerate() {
            let source = sources.get(i).or(sources.first()).copied().unwrap_or_default();
            rd.compute_list_set_push_constant(list, &push([r.x, r.y, r.w, r.h], source), 32);
            rd.compute_list_dispatch(list, (r.w.max(1) as u32).div_ceil(8), (r.h.max(1) as u32).div_ceil(8), 1);
        }
        rd.compute_list_end();
    }

    /// The changed rectangles (already in staging `index`) into the page, and its mipmaps under them remade.
    fn record(&mut self, index: usize, rects: &[Rect], sources: &[[i32; 4]]) {
        let gpu = self.gpu.clone();
        let staging = &self.stagings[index];
        let pipeline = if staging.mapped.is_some() { gpu.stage_image.pipeline } else { gpu.stage_buffer.pipeline };
        self.dispatch(pipeline, staging.set, rects, sources);
        self.stagings[index].used_at = frames_drawn();
        let all = rects.iter().fold(Rect::default(), |a, r| if a.is_empty() { *r } else { a.union(*r) });
        let (mut x0, mut y0, mut x1, mut y1) = (all.x, all.y, all.x + all.w, all.y + all.h);
        let (mut w, mut h) = (self.width as i32, self.height as i32);
        for level in 1..self.mips as usize {
            let (above_w, above_h) = (w, h);
            w = (w / 2).max(1);
            h = (h / 2).max(1);
            x0 /= 2;
            y0 /= 2;
            x1 = ((x1 + 1) / 2).min(w);
            y1 = ((y1 + 1) / 2).min(h);
            let region = Rect::new(x0, y0, (x1 - x0).max(1), (y1 - y0).max(1));
            self.dispatch(gpu.down.pipeline, self.down_sets[level - 1], &[region], &[[above_w, above_h, 0, 0]]);
        }
    }
}

impl Drop for GpuPage {
    fn drop(&mut self) {
        let mut rids: Vec<Rid> = Vec::new();
        rids.extend(self.stagings.iter().map(|s| s.set));
        rids.extend(self.down_sets.iter().copied());
        rids.extend(self.views.iter().rev().copied());
        rids.push(self.page);
        rids.extend(self.stagings.iter().map(|s| s.rid));
        let mapped: Vec<Mapped> = self.stagings.iter_mut().filter_map(|s| s.mapped.take()).collect();
        self.gpu.retire(rids, mapped);
    }
}

fn uniform_set(rd: &mut Gd<RenderingDevice>, shader: Rid, first: UniformType, a: Rid, b: Rid) -> Rid {
    let mut uniforms: Array<Gd<RdUniform>> = Array::new();
    for (binding, kind, rid) in [(0, first, a), (1, UniformType::IMAGE, b)] {
        let mut u = RdUniform::new_gd();
        u.set_uniform_type(kind);
        u.set_binding(binding);
        u.add_id(rid);
        uniforms.push(&u);
    }
    rd.uniform_set_create(&uniforms, shader, 0)
}

fn push(rect: [i32; 4], source: [i32; 4]) -> PackedByteArray {
    let mut bytes = Vec::with_capacity(32);
    for v in rect.iter().chain(source.iter()) {
        bytes.extend_from_slice(&v.to_le_bytes());
    }
    PackedByteArray::from(bytes.as_slice())
}

struct Flight {
    job: std::sync::Arc<Job>,
    staging: usize,
    rects: Vec<Rect>,
    ack: (u32, u8),
    page: (u32, u32),
}

/// A page's picture: the texture the world shows, and how frames reach it.
pub struct Picture {
    texture: Gd<Texture2D>,
    rd_texture: Option<Gd<Texture2Drd>>,
    cpu_texture: Option<Gd<ImageTexture>>,
    gpu: Option<Rc<Gpu>>,
    page: Option<GpuPage>,
    flight: Option<Flight>,
    cpu_size: (u32, u32),
    /// Main-thread milliseconds of the last upload, the worker's for the last copy, and uploads so far.
    pub last_ms: f64,
    pub copy_ms: f64,
}

/// What `draw` did with a frame.
pub enum Drawn {
    /// In the texture (or on its way there this frame): the frame's slot can be handed back.
    Now,
    /// Being copied: `pump()` hands back its slot once it is in.
    Later,
    /// Nowhere free to put it yet: offer it again next frame.
    Busy,
}

impl Picture {
    pub fn new() -> Picture {
        let gpu = Gpu::get();
        if gpu.is_some() {
            let made = Texture2Drd::new_gd();
            Picture { texture: made.clone().upcast(), rd_texture: Some(made), cpu_texture: None, gpu, page: None, flight: None, cpu_size: (0, 0), last_ms: 0.0, copy_ms: 0.0 }
        } else {
            let made = ImageTexture::new_gd();
            Picture { texture: made.clone().upcast(), rd_texture: None, cpu_texture: Some(made), gpu: None, page: None, flight: None, cpu_size: (0, 0), last_ms: 0.0, copy_ms: 0.0 }
        }
    }

    pub fn texture(&self) -> Gd<Texture2D> {
        self.texture.clone()
    }

    /// "mapped", "buffer" or "cpu".
    pub fn path(&self) -> &'static str {
        match (&self.gpu, &self.page) {
            (None, _) => "cpu",
            (Some(_), Some(p)) if p.mapped() => "mapped",
            (Some(g), None) if g.vulkan.is_some() => "mapped",
            _ => "buffer",
        }
    }

    pub fn mipmaps(&self) -> u32 {
        match (&self.page, &self.cpu_texture) {
            (Some(p), _) => p.mips,
            (None, Some(t)) if self.cpu_size.0 > 0 => t.get_image().map(|i| i.get_mipmap_count() as u32 + 1).unwrap_or(1),
            _ => 0,
        }
    }

    /// Waits for a copy in progress (before the memory it reads goes away).
    pub fn settle(&mut self) {
        if let Some(f) = self.flight.as_ref() {
            f.job.wait();
        }
    }

    /// A copy that has finished goes into the page: returns the frame's slot to hand back.
    pub fn pump(&mut self) -> Option<(u32, u8)> {
        if !self.flight.as_ref().is_some_and(|f| f.job.done()) {
            return None;
        }
        let flight = self.flight.take()?;
        self.copy_ms = flight.job.micros.load(Ordering::Relaxed) as f64 / 1000.0;
        let start = Instant::now();
        if let Some(page) = self.page.as_mut()
            && (page.width, page.height) == flight.page
        {
            page.record(flight.staging, &flight.rects, &[[0, 0, 0, 0]]);
        }
        self.last_ms = start.elapsed().as_secs_f64() * 1000.0;
        Some(flight.ack)
    }

    /// Puts a frame (`slot`: the whole page, `width` by `height` RGBA) into the picture, where `rects` changed.
    pub fn draw(&mut self, slot: &[u8], width: u32, height: u32, rects: &[Rect], ack: (u32, u8)) -> Drawn {
        if self.flight.is_some() {
            return Drawn::Busy;
        }
        let start = Instant::now();
        let Some(gpu) = self.gpu.clone() else {
            self.draw_cpu(slot, width, height);
            self.last_ms = start.elapsed().as_secs_f64() * 1000.0;
            return Drawn::Now;
        };
        let full = Rect::new(0, 0, width as i32, height as i32);
        let fresh = self.page.as_ref().is_none_or(|p| (p.width, p.height) != (width, height));
        if fresh {
            match GpuPage::new(gpu, width, height) {
                Ok(page) => {
                    if let Some(t) = self.rd_texture.as_mut() {
                        t.set_texture_rd_rid(page.page);
                    }
                    self.page = Some(page);
                }
                Err(e) => {
                    godot_warn!("agora_browser: a page's picture couldn't be made on the GPU: {e}");
                    return Drawn::Now;
                }
            }
        }
        let mut rects: Vec<Rect> = if fresh { vec![full] } else { rects.iter().map(|r| r.clamp(width as i32, height as i32)).filter(|r| !r.is_empty()).collect() };
        if rects.is_empty() {
            return Drawn::Now;
        }
        if rects.len() > MOST_RECTS {
            let all = rects.iter().fold(rects[0], |a, r| a.union(*r));
            rects = vec![all];
        }
        let page = self.page.as_mut().expect("made above");
        let Some(index) = page.free_staging() else {
            return Drawn::Busy;
        };
        let stride = width as usize * 4;
        let bytes: usize = rects.iter().map(|r| r.w as usize * r.h as usize * 4).sum();
        if let Some(mapped) = page.stagings[index].mapped.as_ref() {
            let mut rows = Vec::with_capacity(rects.iter().map(|r| r.h as usize).sum());
            for r in &rects {
                for y in r.y as usize..(r.y + r.h) as usize {
                    let at = y * stride + r.x as usize * 4;
                    rows.push(Row { src: slot.as_ptr() as usize + at, dst: mapped.ptr + y * mapped.pitch + r.x as usize * 4, len: r.w as usize * 4 });
                }
            }
            if bytes <= SYNC_BYTES {
                for row in &rows {
                    unsafe { std::ptr::copy_nonoverlapping(row.src as *const u8, row.dst as *mut u8, row.len) };
                }
                page.record(index, &rects, &[[0, 0, 0, 0]]);
                self.last_ms = start.elapsed().as_secs_f64() * 1000.0;
                return Drawn::Now;
            }
            // Mark it taken now; it is read once the copy is in (pump).
            page.stagings[index].used_at = i64::MAX / 2;
            self.flight = Some(Flight { job: copy_async(rows), staging: index, rects, ack, page: (width, height) });
            self.last_ms = start.elapsed().as_secs_f64() * 1000.0;
            return Drawn::Later;
        }
        // Through a storage buffer: the rectangles packed one after another, then drawn from there.
        let mut packed = PackedByteArray::new();
        packed.resize(bytes);
        let mut offsets = Vec::with_capacity(rects.len());
        {
            let out = packed.as_mut_slice();
            let mut at = 0;
            for r in &rects {
                offsets.push(at / 4);
                let row = r.w as usize * 4;
                for y in r.y as usize..(r.y + r.h) as usize {
                    let from = y * stride + r.x as usize * 4;
                    out[at..at + row].copy_from_slice(&slot[from..from + row]);
                    at += row;
                }
            }
        }
        let mut rd = page.gpu.rd();
        let buffer = page.stagings[index].rid;
        rd.buffer_update(buffer, 0, bytes as u32, &packed);
        let sources: Vec<[i32; 4]> = rects.iter().zip(offsets).map(|(r, offset)| [offset as i32, r.w, 0, 0]).collect();
        page.record(index, &rects, &sources);
        self.last_ms = start.elapsed().as_secs_f64() * 1000.0;
        Drawn::Now
    }

    fn draw_cpu(&mut self, slot: &[u8], width: u32, height: u32) {
        let Some(texture) = self.cpu_texture.as_mut() else { return };
        let data = PackedByteArray::from(slot);
        let Some(mut image) = Image::create_from_data(width as i32, height as i32, false, Format::RGBA8, &data) else { return };
        image.generate_mipmaps();
        if self.cpu_size == (width, height) {
            texture.update(&image);
        } else {
            texture.set_image(&image);
            self.cpu_size = (width, height);
        }
    }
}

impl Drop for Picture {
    fn drop(&mut self) {
        self.settle();
        if let Some(t) = self.rd_texture.as_mut() {
            t.set_texture_rd_rid(Rid::Invalid);
        }
    }
}
