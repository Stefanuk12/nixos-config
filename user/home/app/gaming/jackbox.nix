{
  inputs,
  config,
  lib,
  ...
}:

let
  megapickerPath = "${config.home.homeDirectory}/.local/share/Steam/steamapps/common/The Jackbox Megapicker";
in
{
  imports = [ inputs.jackbox-megapicker-patcher.homeManagerModules.default ];

  programs.jackbox-megapicker-patcher = {
    inherit megapickerPath;

    enable = true;
    autoPatch.enable = true;

    # Sources: kaoskrew (packs 1-10), rexagames (pack 11 + Survey Scramble), cs.rin.ru (Drawful 2, TMP 3).
    games = lib.mapAttrs (_: dir: "Z:${config.home.homeDirectory}/Games/${dir}") {
      "2948640" = "The Jackbox Survey Scramble";
      "3364070" = "The Jackbox Party Pack 11";
      "2216830" = "The Jackbox Party Pack 10";
      "1850960" = "The Jackbox Party Pack 9";
      "1552350" = "The Jackbox Party Pack 8";
      "1211630" = "The Jackbox Party Pack 7";
      "1005300" = "The Jackbox Party Pack 6";
      "774461" = "The Jackbox Party Pack 5";
      "610180" = "The Jackbox Party Pack 4";
      "434170" = "The Jackbox Party Pack 3";
      "397460" = "The Jackbox Party Pack 2";
      "331670" = "The Jackbox Party Pack 1";
      "2652000" = "The Jackbox Naughty Pack";
      "442070" = "Drawful 2";
      "3048060" = "Trivia Murder Party 3";
    };

    launchArgs = [ ];
    gameLaunchArgs = { };
  };
}
