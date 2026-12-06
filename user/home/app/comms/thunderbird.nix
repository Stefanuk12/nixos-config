{ config, lib, pkgs, ... }:

let
  profileDir = "${config.home.homeDirectory}/.thunderbird/stefan";
  simpleloginXpi = "${profileDir}/extensions/${pkgs.thunderbird-simplelogin.extensionId}.xpi";
in
{
  # Run `simplelogin-key-sync` by hand after unlocking rbw; managed storage survives add-on reinstalls.
  home.packages = [ pkgs.thunderbird-simplelogin.keySync ];

  # Thunderbird only re-reads an XPI when its mtime changes, and store files are always mtime 1, so
  # newly-required permissions stay ungranted. Forcing a reinstall wipes storage.local, so do it
  # only when the permission set changes (code changes are picked up on their own).
  # A function because HM inlines activation into one `set -eu` script: no top-level `exit`.
  home.activation.thunderbirdSimpleloginRescan =
    lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      thunderbirdSimpleloginRescan() {
        local xpi="${simpleloginXpi}"
        local stamp="${profileDir}/.simplelogin-permissions"
        local fingerprint="${pkgs.thunderbird-simplelogin.permissionsFingerprint}"
        local db tmp

        [ -e "$xpi" ] || return 0
        [ "$fingerprint" != "$(cat "$stamp" 2>/dev/null || true)" ] || return 0

        # A running Thunderbird rewrites both files from memory, undoing the edit.
        if ${pkgs.procps}/bin/pgrep -u "$USER" -x thunderbird > /dev/null 2>&1; then
          warnEcho "thunderbird-simplelogin: permissions changed but Thunderbird is running."
          warnEcho "  Quit Thunderbird and re-run hm-stefan-home to grant them."
          return 0
        fi

        run rm -f "${profileDir}/addonStartup.json.lz4"

        db="${profileDir}/extensions.json"
        if [ -e "$db" ]; then
          tmp="$db.hm-tmp"
          if ${pkgs.jq}/bin/jq --arg id "${pkgs.thunderbird-simplelogin.extensionId}" \
               '.addons |= map(select(.id != $id))' "$db" > "$tmp"; then
            run mv "$tmp" "$db"
          else
            rm -f "$tmp"
            warnEcho "thunderbird-simplelogin: could not rewrite $db; left untouched."
            return 0
          fi
        fi

        warnEcho "thunderbird-simplelogin: permissions changed; the add-on will reinstall on next"
        warnEcho "  start, which clears its settings. Re-run simplelogin-key-sync to restore the key."
        echo "$fingerprint" > "$stamp"
      }
      thunderbirdSimpleloginRescan
    '';

  # The module can't store the mail password, so Thunderbird prompts once on first connect:
  #   rbw get 'Proton hydroxide bridge'
  programs.thunderbird = {
    enable = true;
    languagePacks = [ "en-GB" ];

    profiles."stefan" = {
      isDefault = true;

      settings = {
        "intl.locale.requested" = "en-GB";
        # nixpkgs ships only the en-US dictionary; add British English once via compose right-click.
        "spellchecker.dictionary" = "en-GB";
        # Otherwise the declaratively-installed add-on starts disabled.
        "extensions.autoDisableScopes" = 0;
        # Already the default; pinned because the add-on is built locally and unsigned.
        "xpinstall.signatures.required" = false;
      };

      # Reverse-alias send mode is the one that works through hydroxide (paid SimpleLogin plan).
      extensions = [ pkgs.thunderbird-simplelogin ];
    };
  };

  accounts.email.accounts."proton" = {
    primary = true;
    realName = "Stefan";
    address = "stefanukpadd@protonmail.com";
    userName = "stefanukpadd"; # bridge login is the bare username (matches `hydroxide auth`)

    imap = { host = "127.0.0.1"; port = 1143; tls.enable = false; };
    smtp = { host = "127.0.0.1"; port = 1025; tls.enable = false; };

    thunderbird = {
      enable = true;
      profiles = [ "stefan" ];

      # Proton files sent mail itself and hydroxide only allows APPEND into Drafts, so a local Sent
      # copy fails with "cannot create messages outside the Drafts mailbox".
      perIdentitySettings = id: {
        "mail.identity.id_${id}.doFcc" = false;
      };
    };
  };

  # Thunderbird rejects the "google_calendar" type, so plain caldav; OAuth happens on first sync.
  accounts.calendar.accounts."google" = {
    primary = true;
    remote = {
      type = "caldav";
      url = "https://apidata.googleusercontent.com/caldav/v2/stefanukpadd@gmail.com/events/";
      userName = "stefanukpadd@gmail.com";
    };
    thunderbird.enable = true;
  };
}
