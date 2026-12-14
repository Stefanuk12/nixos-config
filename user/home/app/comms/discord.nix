{ config, lib, pkgs, ... }:

let
  # The plugins add no npm deps, so pnpmDeps is untouched.
  userplugins = {
    streamerModeOverride = ./streamer-mode-override;
    autoPopoutCameras = ./auto-popout-cameras;
    dropLocalFiles = ./drop-local-files;
  };

  vencord-userplugins = pkgs.vencord.overrideAttrs (old: {
    preBuild = (old.preBuild or "") + lib.concatStrings (
      lib.mapAttrsToList (name: src: ''
        mkdir -p src/userplugins/${name}
        cp ${src}/*.ts src/userplugins/${name}/
        chmod -R u+w src/userplugins/${name}
      '') userplugins
    );
  });
in
{
  programs.vesktop.enable = true;
  # Vesktop rewrites settings.json at runtime, replacing the HM symlink. The module keys
  # home.file by absolute path, so xdg.configFile here would define a second, sourceless entry.
  home.file."${config.xdg.configHome}/vesktop/settings.json".force = true;

  # Both needed: the module re-overrides with `withSystemVencord = cfg.vencord.useSystem`.
  programs.vesktop.vencord.useSystem = true;
  programs.vesktop.package = pkgs.vesktop.override {
    withSystemVencord = true;
    vencord = vencord-userplugins;
  };

  # https://github.com/Vencord/Vesktop/blob/main/src/shared/settings.d.ts
  programs.vesktop.settings = {
    discordBranch = "stable";
    hardwareAcceleration = true;
    arRPC = true;
    webRTCIPHandlingPolicy = "default_public_and_private_interfaces";
    enableTaskbarFlashing = false;
    customTitleBar = true;
    spellCheckLanguages = [
      "en-GB"
      "en"
    ];
  };

  # https://github.com/Vendicated/Vencord/blob/main/src/api/Settings.ts
  programs.vesktop.vencord.settings = {
    plugins = {
      Experiments.enabled = true;
      AddAttachments.enabled = true;
      CallTimer.enabled = true;
      ClearURLs.enabled = true;
      ExpressionCloner.enabled = true;
      FavoriteEmojiFirst.enabled = true;
      FixImagesQuality.enabled = true;
      FixSpotifyEmbeds.enabled = true;
      FixYoutubeEmbeds.enabled = true;
      ForceOwnerCrown.enabled = true;
      GifPaste.enabled = true;
      GifProviderSwitcher.enabled = true;
      ImageLink.enabled = true;
      ImageZoom.enabled = true;
      MessageLogger = {
        enabled = true;
        ignoreSelf = true;
      };
      NoOnboardingDelay.enabled = true;
      NormalizeMessageLinks.enabled = true;
      PictureInPicture.enabled = true;
      PlatformIndicators.enabled = true;
      RelationshipNotifier.enabled = true;
      ReplaceGoogleSearch = {
        enabled = true;
        customEngineName = "DuckDuckGo";
        customEngineURL = "https://duckduckgo.com/?q=";
      };
      ReverseImageSearch.enabled = true;
      ShikiCodeblocks.enabled = true;
      ShowHiddenChannels.enabled = false;
      StreamerModeManualOverride.enabled = true;
      AutoPopoutCameras.enabled = true;
      DropLocalFiles.enabled = true;
      Translate.enabled = true;
      Unindent.enabled = true;
      ValidReply.enabled = true;
      ValidUser.enabled = true;
      VoiceChatDoubleClick.enabled = true;
      VoiceDownload.enabled = true;
      VoiceMessages.enabled = true;
      VolumeBooster.enabled = true;
      YouTubeAdblock.enabled = true;
    };
  };
}
