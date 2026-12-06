{ pkgs, lib, config, ... }:

let
  # Not `programs.claude-code.settings`: Claude Code writes settings.json, so a store symlink EROFSes.
  # Seeded only if absent; delete the file and rebuild to re-apply.
  defaultSettings = {
    theme = "dark";
    model = "claude-opus-4-8";
    includeCoAuthoredBy = false;
    # Needs awscli2 and uv from ./aws.nix.
    enabledPlugins."aws-core@claude-plugins-official" = true;
    permissions = {
      allow = [
        "Bash(git diff:*)"
        "Bash(git log:*)"
        "Bash(git status:*)"
        "Edit"
      ];
      ask = [
        "Bash(git push:*)"
        "Bash(git commit:*)"
      ];
      deny = [
        "Read(./.env)"
        "Read(./secrets/**)"
      ];
    };
  };

  settingsFile = (pkgs.formats.json { }).generate "claude-code-settings.json" (
    defaultSettings // { "$schema" = "https://json.schemastore.org/claude-code-settings.json"; }
  );

  # Extra CLAUDE_CONFIG_DIRs sharing everything with ~/.claude except the account; daemon and jobs
  # are bound to the account that started them.
  extraProfiles = [ ".claude-personal" ".claude-3" ];
  perProfile = [ ".credentials.json" ".claude.json" "backups" "daemon" "jobs" ];
in
{
  programs.claude-code = {
    enable = true;
    package = pkgs.claude-code;
  };

  home.activation.claudeCodeSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    _claudeSettings="${config.home.homeDirectory}/.claude/settings.json"
    if [ ! -e "$_claudeSettings" ]; then
      run mkdir -p "${config.home.homeDirectory}/.claude"
      run install -m600 ${settingsFile} "$_claudeSettings"
    fi
  '';

  # Merges each profile's existing data into ~/.claude (main wins), then symlinks back.
  home.activation.claudeCodeSharedProfiles = lib.hm.dag.entryAfter [ "claudeCodeSettings" ] ''
    _main="${config.home.homeDirectory}/.claude"
    _isPerProfile() {
      case "$1" in ${lib.concatStringsSep "|" perProfile}) return 0 ;; esac
      return 1
    }
    for _p in ${lib.concatMapStringsSep " " (p: ''"${config.home.homeDirectory}/${p}"'') extraProfiles}; do
      run mkdir -p "$_p"
      for _src in "$_p"/* "$_p"/.[!.]*; do
        [ -e "$_src" ] || [ -L "$_src" ] || continue
        _name="$(basename "$_src")"
        _isPerProfile "$_name" && continue
        [ -L "$_src" ] && continue
        if [ ! -e "$_main/$_name" ]; then
          run mv "$_src" "$_main/$_name"
        elif [ -d "$_src" ]; then
          run cp -a --update=none "$_src/." "$_main/$_name/"
          run rm -rf "$_src"
        elif [ "$_name" = history.jsonl ]; then
          run sh -c 'cat "$1" >> "$2"' _ "$_src" "$_main/$_name"
          run rm -f "$_src"
        else
          run rm -f "$_src"
        fi
      done
      for _src in "$_main"/* "$_main"/.[!.]*; do
        [ -e "$_src" ] || continue
        _name="$(basename "$_src")"
        _isPerProfile "$_name" && continue
        [ -e "$_p/$_name" ] || [ -L "$_p/$_name" ] || run ln -s "$_src" "$_p/$_name"
      done
    done
  '';
}
