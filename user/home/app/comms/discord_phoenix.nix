{ inputs, ... }:

{
  imports = [ inputs.nixcord.homeModules.nixcord ];

  # Runs alongside Vesktop (discord.nix). Equicord-2 opens Phoenix's account access gate in memory,
  # so the stock Discord build is used unpatched.
  programs.nixcord = {
    enable = true;
    discord.phoenix = {
      enable = true;
      clientMod = "equicord";
    };

    # Mirrors the Vencord list in discord.nix. The userplugins there have no Phoenix port.
    config.plugins.equicordPhoenix = {
      experiments.enable = true;
      addAttachments.enable = true;
      callTimer.enable = true;
      clearUrls.enable = true;
      expressionManager.enable = true;
      favoriteEmojiFirst.enable = true;
      fixImagesQuality.enable = true;
      fixSpotifyEmbeds.enable = true;
      betterYouTubeEmbeds.enable = true;
      forceOwnerCrown.enable = true;
      gifPaste.enable = true;
      gifProviderSwitcher.enable = true;
      imageLink.enable = true;
      imageZoom.enable = true;
      messageLogger = {
        enable = true;
        ignoreSelf = true;
      };
      noOnboardingDelay.enable = true;
      normalizeMessageLinks.enable = true;
      pictureInPicture.enable = true;
      platformIndicators.enable = true;
      relationshipNotifier.enable = true;
      replaceGoogleSearch = {
        enable = true;
        customEngineName = "DuckDuckGo";
        customEngineUrl = "https://duckduckgo.com/?q=";
      };
      reverseImageSearch.enable = true;
      shikiCodeblocks.enable = true;
      translate.enable = true;
      unindent.enable = true;
      validReply.enable = true;
      validUser.enable = true;
      voiceChatDoubleClick.enable = true;
      voiceDownload.enable = true;
      voiceMessages.enable = true;
      volumeBooster.enable = true;
    };
  };
}
