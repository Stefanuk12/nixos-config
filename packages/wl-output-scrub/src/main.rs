//! A transparent Wayland proxy that scrubs monitor identity before it reaches
//! the client.
//!
//! The panel make/model and EDID serial (e.g. "Samsung Electric Company Odyssey
//! G95NC HNTL800011 (HDMI-A-1)") are a stable hardware fingerprint that would
//! otherwise reach the sandboxed engine and its anti-cheat. They ride three
//! events, all blanked here: wl_output `geometry` (make/model), wl_output v4
//! `description`, and xdg-output `zxdg_output_v1.description`. Everything else
//! is forwarded verbatim, so rendering, scale, refresh rate and the
//! non-identifying connector `name` (e.g. "HDMI-A-1") are unaffected.
//!
//! Upstream is the compositor named by WAYLAND_DISPLAY; clients are accepted on
//! a wayland-N socket in XDG_RUNTIME_DIR, chaining in front of the sandbox's
//! security-context socket.

use {
    log::LevelFilter,
    std::{process::exit, rc::Rc},
    wl_proxy::{
        baseline::Baseline,
        object::{ConcreteObject, Object, ObjectCoreApi, ObjectRcUtils},
        protocols::{
            wayland::{
                wl_display::{WlDisplay, WlDisplayHandler},
                wl_output::{WlOutput, WlOutputHandler, WlOutputSubpixel, WlOutputTransform},
                wl_registry::{WlRegistry, WlRegistryHandler},
            },
            xdg_output_unstable_v1::{
                zxdg_output_manager_v1::{ZxdgOutputManagerV1, ZxdgOutputManagerV1Handler},
                zxdg_output_v1::{ZxdgOutputV1, ZxdgOutputV1Handler},
            },
        },
        simple::SimpleProxy,
    },
};

fn main() {
    env_logger::builder()
        .filter_level(LevelFilter::Info)
        .parse_default_env()
        .init();
    let server = match SimpleProxy::new(Baseline::ALL_OF_THEM) {
        Ok(s) => s,
        Err(e) => {
            eprintln!("wl-output-scrub: could not create proxy: {e}");
            exit(1);
        }
    };
    // The sandbox bind-mounts this socket by a build-time name. wl-proxy numbers
    // from wayland-1 in a fresh dir, so assert rather than silently bind a socket
    // nothing is wired to.
    let expected = "wayland-1";
    if server.display() != expected {
        eprintln!(
            "wl-output-scrub: acceptor bound {} but the sandbox expects {expected}",
            server.display()
        );
        exit(1);
    }
    log::info!("wl-output-scrub listening on {}", server.display());
    let err = server.run(|| DisplayHandler);
    eprintln!("wl-output-scrub: server terminated: {err}");
    exit(1);
}

struct DisplayHandler;

impl WlDisplayHandler for DisplayHandler {
    fn handle_get_registry(&mut self, slf: &Rc<WlDisplay>, registry: &Rc<WlRegistry>) {
        registry.set_handler(RegistryHandler);
        slf.send_get_registry(registry);
    }
}

struct RegistryHandler;

impl WlRegistryHandler for RegistryHandler {
    fn handle_bind(&mut self, slf: &Rc<WlRegistry>, name: u32, id: Rc<dyn Object>) {
        match id.interface() {
            WlOutput::INTERFACE => id.downcast::<WlOutput>().set_handler(OutputHandler),
            ZxdgOutputManagerV1::INTERFACE => {
                id.downcast::<ZxdgOutputManagerV1>().set_handler(XdgOutputManagerHandler)
            }
            _ => {}
        }
        slf.send_bind(name, id);
    }
}

struct OutputHandler;

impl WlOutputHandler for OutputHandler {
    #[allow(clippy::too_many_arguments)]
    fn handle_geometry(
        &mut self,
        slf: &Rc<WlOutput>,
        x: i32,
        y: i32,
        physical_width: i32,
        physical_height: i32,
        subpixel: WlOutputSubpixel,
        _make: &str,
        _model: &str,
        transform: WlOutputTransform,
    ) {
        slf.send_geometry(x, y, physical_width, physical_height, subpixel, "", "", transform);
    }

    fn handle_description(&mut self, slf: &Rc<WlOutput>, _description: &str) {
        slf.send_description("Display");
    }
}

struct XdgOutputManagerHandler;

impl ZxdgOutputManagerV1Handler for XdgOutputManagerHandler {
    fn handle_get_xdg_output(
        &mut self,
        slf: &Rc<ZxdgOutputManagerV1>,
        id: &Rc<ZxdgOutputV1>,
        output: &Rc<WlOutput>,
    ) {
        id.set_handler(XdgOutputHandler);
        slf.send_get_xdg_output(id, output);
    }
}

struct XdgOutputHandler;

impl ZxdgOutputV1Handler for XdgOutputHandler {
    fn handle_description(&mut self, slf: &Rc<ZxdgOutputV1>, _description: &str) {
        slf.send_description("Display");
    }
}
