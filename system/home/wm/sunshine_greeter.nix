{ config, lib, pkgs, ... }:

let
  cfg = config.services.sunshineGreeter;
  greeter = config.services.displayManager.noctalia-greeter;
  stateDir = "/var/lib/sunshine-greeter";

  # Sunshine uses base-5..base+21, which must clear the user session's 47984-48010: both instances
  # overlap briefly during the handover.
  basePort = 47929;

  configFile = (pkgs.formats.keyValue { }).generate "sunshine-greeter.conf" {
    sunshine_name = "home (login screen)";
    port = basePort;
    # The greeter compositor has no wlr-screencopy; KMS needs services.sunshine.capSysAdmin.
    capture = "kms";
    # CSRF trusts only localhost by default, so tailnet POSTs (pairing PIN included) get a 409.
    csrf_allowed_origins = "https://100.95.213.102:${toString (basePort + 1)},https://home:${toString (basePort + 1)}";
    file_state = "${stateDir}/state.json";
    credentials_file = "${stateDir}/credentials.json";
    log_path = "${stateDir}/sunshine.log";
  };

  session = pkgs.writeShellApplication {
    name = "greeter-session-with-sunshine";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      ${greeter.package}/bin/noctalia-greeter-session -- ${greeter.greeter-args} &
      greeter_pid=$!
      sunshine_pid=""

      stop_sunshine() {
        if [ -n "$sunshine_pid" ]; then
          kill "$sunshine_pid" 2>/dev/null || true
        fi
      }
      # greetd kills this wrapper on login; otherwise Sunshine outlives it and keeps its ports bound.
      trap stop_sunshine EXIT TERM INT

      # noctalia-greeter-session pins XDG_RUNTIME_DIR to this, and its compositor takes wayland-0.
      runtime="/tmp/noctalia-runtime-$(id -u)"
      for _ in $(seq 1 100); do
        if [ -S "$runtime/wayland-0" ]; then
          HOME="${stateDir}" XDG_RUNTIME_DIR="$runtime" WAYLAND_DISPLAY=wayland-0 \
            ${config.security.wrapperDir}/sunshine ${configFile} &
          sunshine_pid=$!
          break
        fi
        sleep 0.2
      done

      wait "$greeter_pid"
    '';
  };
in
{
  options.services.sunshineGreeter.enable = lib.mkEnableOption ''
    Sunshine inside the greetd session, so the login screen itself can be streamed and a machine
    woken by Wake-on-LAN can be logged into remotely.

    Off by default because it listens before anyone has authenticated: a network-reachable service
    that can inject input into the login screen, running from boot. Only worth it if you need
    remote access after a cold boot rather than after a suspend
  '';

  config = lib.mkIf cfg.enable {
    services.greetd.settings.default_session.command = lib.getExe session;

    users.users.greeter.extraGroups = [ "uinput" "video" "render" ];

    # Separate from the user session's Sunshine so a compromise of this instance doesn't carry over.
    systemd.tmpfiles.settings."10-sunshine-greeter".${stateDir}.d = {
      user = "greeter";
      group = "greeter";
      mode = "0700";
    };
  };
}
