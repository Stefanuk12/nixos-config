{ pkgs, ... }:

let
  fiio = "alsa_output.usb-GuangZhou_FiiO_Electronics_Co._Ltd_FiiO_K5_Pro-00.pro-output-0";
  eqSink = "effect_input.k702_eq";

  k702Eq = pkgs.writeShellApplication {
    name = "k702-eq";
    runtimeInputs = with pkgs; [
      pipewire
      jq
      gnugrep
    ];
    text = ''
      node_id() { pw-dump | jq -r --arg n "$1" '.[] | select(.info.props["node.name"]? == $n) | .id' | head -n1; }
      spotify_ids() { pw-dump | jq -r '.[] | select(.info.props["media.class"]? == "Stream/Output/Audio" and .info.props["application.name"]? == "spotify") | .id'; }

      set_ctl() {
        local id; id=$(node_id "${eqSink}")
        [ -n "$id" ] || { echo "K702 EQ sink not found"; exit 1; }
        pw-cli set-param "$id" Props "{ params = [ \"$1\" $2 ] }" >/dev/null
      }

      # A metadata move outranks pulse.rules and restore-stream keeps it, so bypass sticks until `eq`.
      route_spotify() {
        local ids; ids=$(spotify_ids)
        [ -n "$ids" ] || { echo "no Spotify stream (start playback first)"; exit 1; }
        for id in $ids; do pw-metadata "$id" target.object "$1" Spa:String >/dev/null; done
      }

      case "''${1:-}" in
        eq) route_spotify "${eqSink}"; echo "Spotify -> K702 EQ" ;;
        bypass) route_spotify "${fiio}"; echo "Spotify -> FiiO K5 Pro directly" ;;
        ab)
          if pw-link -l | grep -A3 "^spotify:output_FL" | grep -q k702_eq; then
            route_spotify "${fiio}"; echo "Spotify -> FiiO K5 Pro directly"
          else
            route_spotify "${eqSink}"; echo "Spotify -> K702 EQ"
          fi
          ;;
        # Live only; the defaults below come back when PipeWire restarts.
        bass)
          g=''${2:?usage: k702-eq bass <dB>}
          set_ctl "shelf:Gain" "$g"
          set_ctl "preamp:Gain" "-$g"
          echo "shelf +$g dB, preamp -$g dB"
          ;;
        freq) set_ctl "shelf:Freq" "''${2:?usage: k702-eq freq <Hz>}"; echo "shelf corner $2 Hz" ;;
        *) echo "usage: k702-eq ab | eq | bypass | bass <dB> | freq <Hz>"; exit 1 ;;
      esac
    '';
  };
in
{
  home.packages = [ k702Eq ];

  xdg.configFile."pipewire/pipewire.conf.d/60-k702-eq.conf".text = ''
    context.modules = [
      { name = libpipewire-module-filter-chain
        args = {
          node.description = "K702 EQ"
          media.name       = "K702 EQ"
          filter.graph = {
            nodes = [
              # highshelf at 0 Hz is a flat gain: the preamp that keeps the shelf from clipping
              { type = builtin name = preamp label = bq_highshelf control = { "Freq" = 0.0   "Q" = 1.0 "Gain" = -6.5 } }
              { type = builtin name = shelf  label = bq_lowshelf  control = { "Freq" = 105.0 "Q" = 0.7 "Gain" = 6.5 } }
            ]
            links = [ { output = "preamp:Out" input = "shelf:In" } ]
          }
          capture.props = {
            node.name      = "${eqSink}"
            media.class    = Audio/Sink
            audio.channels = 2
            audio.position = [ FL FR ]
          }
          playback.props = {
            node.name      = "effect_output.k702_eq"
            node.passive   = true
            audio.channels = 2
            # the K5 Pro runs the pro-audio profile, so its ports are AUX0/AUX1
            audio.position = [ AUX0 AUX1 ]
            target.object  = "${fiio}"
            node.dont-fallback = true
          }
        }
      }
    ]
  '';

  # Spotify is a pulse client; rule props are copied onto its streams.
  xdg.configFile."pipewire/pipewire-pulse.conf.d/60-spotify-k702-eq.conf".text = ''
    pulse.rules = [
      { matches = [ { application.name = "spotify" } ]
        actions = { update-props = { target.object = "${eqSink}" } }
      }
    ]
  '';
}
