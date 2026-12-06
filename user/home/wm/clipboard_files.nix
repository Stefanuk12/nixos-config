{ lib, pkgs, ... }:

let
  # VSCodium copies files as a private code/file-list only. Re-offer such selections with the standard
  # file types (and the reverse, so files copied elsewhere paste into its explorer).
  bridge = pkgs.writers.writePython3Bin "clipboard-file-bridge"
    {
      libraries = [ pkgs.python3Packages.pywayland ];
      flakeIgnore = [ "E501" ];
    }
    ''
      import os
      import select
      import sys
      from urllib.parse import unquote, urlparse

      from pywayland.client import Display
      from pywayland.protocol.ext_data_control_v1 import ExtDataControlManagerV1
      from pywayland.protocol.wayland import WlSeat

      VSCODE = "code/file-list"
      URI_LIST = "text/uri-list"
      GNOME = "x-special/gnome-copied-files"
      MARKER = "application/x-clipboard-file-bridge"

      READ_TIMEOUT = 2.0
      MAX_BYTES = 64 << 20


      def log(*a):
          print(*a, file=sys.stderr, flush=True)


      def file_uris(text, sep):
          uris = [u.strip() for u in text.split(sep)]
          uris = [u for u in uris if u and not u.startswith("#")]
          if uris and all(urlparse(u).scheme == "file" for u in uris):
              return uris
          return []


      class Bridge:
          def __init__(self):
              self.display = Display()
              self.display.connect()
              self.seat = None
              self.manager = None
              registry = self.display.get_registry()
              registry.dispatcher["global"] = self.on_global
              self.display.roundtrip()
              if not (self.seat and self.manager):
                  sys.exit("compositor lacks wl_seat or ext_data_control_manager_v1")
              self.device = self.manager.get_data_device(self.seat)
              self.device.dispatcher["data_offer"] = self.on_data_offer
              self.device.dispatcher["selection"] = self.on_selection
              self.mimes = {}
              self.current = None
              self.source = None
              self.payload = {}

          def on_global(self, registry, name, interface, version):
              if interface == "wl_seat" and self.seat is None:
                  self.seat = registry.bind(name, WlSeat, 1)
              elif interface == "ext_data_control_manager_v1":
                  self.manager = registry.bind(name, ExtDataControlManagerV1, 1)

          def on_data_offer(self, device, offer):
              self.mimes[offer] = []
              offer.dispatcher["offer"] = lambda o, mime: self.mimes[o].append(mime)

          def read(self, offer, mime):
              r, w = os.pipe()
              offer.receive(mime, w)
              self.display.flush()
              os.close(w)
              chunks, size = [], 0
              try:
                  while True:
                      ready, _, _ = select.select([r], [], [], READ_TIMEOUT)
                      if not ready:
                          return None
                      chunk = os.read(r, 65536)
                      if not chunk:
                          return b"".join(chunks)
                      size += len(chunk)
                      if size > MAX_BYTES:
                          return None
                      chunks.append(chunk)
              finally:
                  os.close(r)

          def on_selection(self, device, offer):
              if self.current is not None and self.current is not offer:
                  self.mimes.pop(self.current, None)
                  self.current.destroy()
              self.current = offer
              if offer is None:
                  return
              mimes = self.mimes.get(offer, [])
              if MARKER in mimes:
                  return

              added = {}
              if VSCODE in mimes and URI_LIST not in mimes:
                  raw = self.read(offer, VSCODE)
                  uris = file_uris(raw.decode(errors="replace"), "\n") if raw else []
                  if uris:
                      added[URI_LIST] = ("\r\n".join(uris) + "\r\n").encode()
                      added[GNOME] = ("copy\n" + "\n".join(uris)).encode()
              elif URI_LIST in mimes and VSCODE not in mimes:
                  raw = self.read(offer, URI_LIST)
                  uris = file_uris(raw.decode(errors="replace"), "\n") if raw else []
                  if uris:
                      added[VSCODE] = "\n".join(uris).encode()
              if not added:
                  return

              payload = {}
              for mime in mimes:
                  data = self.read(offer, mime)
                  if data is None:
                      log(f"gave up re-offering: {mime} unreadable or too big")
                      return
                  payload[mime] = data
              payload.update(added)
              payload[MARKER] = b"1"

              if self.source is not None:
                  self.source.destroy()
              source = self.manager.create_data_source()
              for mime in payload:
                  source.offer(mime)
              source.dispatcher["send"] = self.on_send
              source.dispatcher["cancelled"] = self.on_cancelled
              self.source, self.payload = source, payload
              self.device.set_selection(source)
              paths = [unquote(urlparse(u).path) for u in file_uris(
                  (payload.get(URI_LIST) or payload[VSCODE]).decode(), "\n")]
              log(f"bridged {len(paths)} file(s), added {sorted(added)}")

          def on_send(self, source, mime, fd):
              try:
                  data = self.payload.get(mime, b"") if source is self.source else b""
                  view = memoryview(data)
                  while view:
                      view = view[os.write(fd, view):]
              except OSError as e:
                  log(f"send {mime}: {e}")
              finally:
                  os.close(fd)

          def on_cancelled(self, source):
              if source is self.source:
                  self.source, self.payload = None, {}
              source.destroy()

          def run(self):
              while self.display.dispatch(block=True) != -1:
                  pass


      if __name__ == "__main__":
          Bridge().run()
    '';

  # Electron apps won't turn a file:// URL dragged out of web content into a file, so dragging from
  # VSCodium's explorer can't drop files. Copy them, then drag from this instead.
  dragClipboard = pkgs.writers.writePython3Bin "drag-clipboard" { flakeIgnore = [ "E501" ]; } ''
    import os
    import subprocess
    import sys
    from urllib.parse import unquote, urlparse

    out = subprocess.run(
        ["${lib.getExe' pkgs.wl-clipboard "wl-paste"}", "--no-newline", "--type", "text/uri-list"],
        capture_output=True, text=True,
    ).stdout
    paths = [unquote(urlparse(u.strip()).path) for u in out.splitlines() if u.strip().startswith("file://")]
    if not paths:
        subprocess.run(["${lib.getExe pkgs.libnotify}", "-a", "Drag", "No copied files to drag"])
        sys.exit(0)
    ripdrag = "${lib.getExe pkgs.ripdrag}"
    os.execv(ripdrag, [ripdrag, "--and-exit", "--all-compact", *paths])
  '';
in
{
  home.packages = [ dragClipboard ];

  systemd.user.services.clipboard-file-bridge = {
    Unit = {
      Description = "Offer files copied in VSCodium to other apps, and vice versa";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
    };
    Service = {
      ExecStart = lib.getExe bridge;
      Restart = "on-failure";
      RestartSec = 5;
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };
}
