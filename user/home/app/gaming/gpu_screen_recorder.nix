{ lib, pkgs, ... }:

let
  replayDir = "Videos/Replays";

  # Shareable mp4 beside the mkv: desktop track mixed with the mic (last track).
  onSave = pkgs.writeShellApplication {
    name = "gsr-on-save";
    runtimeInputs = [
      pkgs.ffmpeg
      pkgs.libnotify
    ];
    bashOptions = [ ];
    text = ''
      src="$1"
      case "$src" in
        *.mkv)
          out="''${src%.mkv}.mp4"
          n=$(ffprobe -v error -select_streams a \
                -show_entries stream=index -of csv=p=0 "$src" | wc -l)
          if [ "$n" -ge 2 ]; then
            ffmpeg -y -i "$src" \
              -filter_complex "[0:a:0][0:a:$((n - 1))]amix=inputs=2:normalize=0[a]" \
              -map 0:v:0 -map "[a]" -c:v copy -c:a aac -b:a 192k \
              -movflags +faststart "$out" >/dev/null 2>&1
          else
            ffmpeg -y -i "$src" -map 0:v:0 -map 0:a:0 \
              -c:v copy -c:a aac -b:a 192k -movflags +faststart "$out" >/dev/null 2>&1
          fi
          notify-send -a "GPU Screen Recorder" "Clip saved → mp4" "$out"
          ;;
        *)
          notify-send -a "GPU Screen Recorder" "Saved" "$src"
          ;;
      esac
    '';
  };

  replay = pkgs.writeShellApplication {
    name = "gsr-replay";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.jq
    ];
    bashOptions = [ ];
    text = ''
      sleep 2  # let pipewire + hyprland IPC come up
      monitor=$(hyprctl monitors -j 2>/dev/null \
        | jq -r '
            map(select(.disabled | not))
            | (map(select(.description | test("G95NC"))) + .)[0].name // empty')
      # onSave assumes the mic is the LAST -a track.
      # -s: the iGPU's h264 encoder caps at 4096 wide, and the G95NC is 7680.
      exec gpu-screen-recorder \
        -w "''${monitor:-screen}" \
        -s 3840x1080 \
        -f 60 \
        -a default_output \
        -a "app:spotify" \
        -a "app:alsa_playback.helium" \
        -a "app:Chromium" \
        -a default_input \
        -k h264 \
        -c mkv \
        -q very_high \
        -r 120 \
        -sc ${lib.getExe onSave} \
        -o "$HOME/${replayDir}"
    '';
  };
in
{
  # GSR fails on a missing output path.
  home.file."${replayDir}/.keep".text = "";

  wayland.windowManager.hyprland.extraConfig = ''
    hl.on("hyprland.start", function()
      hl.exec_cmd("${lib.getExe replay}")
    end)

    -- "gpu-screen-rec" is the truncated process name; an unanchored -f would also hit gsr-kms-server.
    hl.bind("SUPER + ALT + R", hl.dsp.exec_cmd("pkill --signal SIGRTMIN+2 gpu-screen-rec"), { description = "Clip last 30s (replay)" })
    hl.bind("SUPER + ALT + F", hl.dsp.exec_cmd("pkill --signal SIGUSR1 gpu-screen-rec"), { description = "Save full replay buffer" })
  '';
}
