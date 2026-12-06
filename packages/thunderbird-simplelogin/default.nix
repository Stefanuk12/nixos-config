# home-manager's thunderbird `extensions` only picks up the share/mozilla/extensions/<app-id>/ layout.
#
# Deliberately manifest v2: Thunderbird doesn't wake a suspended MV3 event page for
# runtime.onMessage, and browser.contacts/mailingLists are MV2-only.
{ lib, stdenvNoCC, runCommandLocal, writeShellApplication, nodejs, zip, rbw, jq }:

let
  manifest = lib.importJSON ./src/manifest.json;

  # BUMP src/manifest.json's version whenever `permissions` changes: Thunderbird re-evaluates granted
  # permissions only on a version change, leaving a new one's namespace undefined. The fingerprint
  # in the derivation name makes the drift visible.
  permissionsFingerprint =
    builtins.substring 0 8 (builtins.hashString "sha256" (builtins.toJSON manifest.permissions));

  # The XPI filename must equal this, or Thunderbird refuses the install.
  extensionId = manifest.browser_specific_settings.gecko.id;

  thunderbirdAppId = "{ec8030f7-c20a-464f-9b0e-13a3a9e97384}";
in
stdenvNoCC.mkDerivation {
  pname = "thunderbird-simplelogin-aliases";
  inherit (manifest) version;

  src = ./src;

  nativeBuildInputs = [ zip ];

  dontConfigure = true;

  buildPhase = ''
    runHook preBuild

    # Deterministic XPI: clamped mtimes, sorted entries, no platform extra-fields.
    find . -exec touch -h -d "@$SOURCE_DATE_EPOCH" {} +
    find . -type f | sort | zip -q -X -9 -@ ../extension.xpi

    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall

    dir="$out/share/mozilla/extensions/${thunderbirdAppId}"
    mkdir -p "$dir"
    cp ../extension.xpi "$dir/${extensionId}.xpi"

    runHook postInstall
  '';

  passthru = {
    inherit extensionId permissionsFingerprint;

    # A command rather than a login service: rbw needs an unlocked agent, and a unit firing before
    # the unlock fails silently.
    keySync = writeShellApplication {
      name = "simplelogin-key-sync";
      runtimeInputs = [ rbw jq ];
      text = ''
        entry="''${1:-SimpleLogin API key}"
        id="${extensionId}"

        key="$(rbw get "$entry")"
        if [ -z "$key" ]; then
          echo "simplelogin-key-sync: rbw returned nothing for '$entry'" >&2
          exit 1
        fi

        # Thunderbird's per-user managed-storage dir is undocumented and varies by build.
        for dir in "$HOME/.mozilla/managed-storage" "$HOME/.thunderbird/managed-storage"; do
          mkdir -p "$dir"
          jq -n --arg id "$id" --arg key "$key" '{
            name: $id,
            description: "SimpleLogin API key for the Thunderbird alias add-on",
            type: "storage",
            data: { apiKey: $key }
          }' > "$dir/$id.json.tmp"
          chmod 600 "$dir/$id.json.tmp"
          mv "$dir/$id.json.tmp" "$dir/$id.json"
        done

        echo "simplelogin-key-sync: key written. Restart Thunderbird to pick it up."
      '';
    };

    # The env vars point at the sources because each file lands in its own store path.
    tests = {
      classify = runCommandLocal "thunderbird-simplelogin-classify-tests" {
        CLASSIFY_JS = ./src/lib/classify.js;
      } ''
        ${lib.getExe nodejs} ${./tests/classify.test.js}
        touch $out
      '';

      messages = runCommandLocal "thunderbird-simplelogin-messages-tests" {
        SRC_DIR = ./src;
      } ''
        ${lib.getExe nodejs} ${./tests/messages.test.js}
        touch $out
      '';
    };
  };

  meta = {
    description = "Thunderbird add-on to browse SimpleLogin aliases and create them from the compose From field";
    platforms = lib.platforms.all;
    license = lib.licenses.mit;
  };
}
