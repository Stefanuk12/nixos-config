//! A transparent Wayland proxy that scrubs monitor identity out of wl_output
//! events before they reach the client.
//!
//! wl_output's `geometry` event carries the panel make and model, and the v4
//! `description` event embeds vendor + model + the EDID serial number (e.g.
//! "Samsung Electric Company Odyssey G95NC HNTL800011 (HDMI-A-1)"). Those are a
//! stable hardware fingerprint that would otherwise reach the sandboxed engine
//! and its anti-cheat. Every other event, request and protocol is forwarded
//! verbatim, so rendering, scale, refresh rate and the non-identifying
//! connector name (`name`, e.g. "HDMI-A-1") are unaffected.
//!
//! The proxy connects upstream to the compositor named by WAYLAND_DISPLAY and
//! accepts clients on a wayland-N socket in XDG_RUNTIME_DIR, so it chains in
//! front of the sandbox's existing security-context socket.

use {
    log::LevelFilter,
    std::{process::exit, rc::Rc},
    wl_proxy::{
        baseline::Baseline,
        object::{ConcreteObject, Object, ObjectCoreApi, ObjectRcUtils},
        protocols::wayland::{
            wl_display::{WlDisplay, WlDisplayHandler},
            wl_output::{WlOutput, WlOutputHandler, WlOutputSubpixel, WlOutputTransform},
            wl_registry::{WlRegistry, WlRegistryHandler},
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
        if let WlOutput::INTERFACE = id.interface() {
            id.downcast::<WlOutput>().set_handler(OutputHandler);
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
