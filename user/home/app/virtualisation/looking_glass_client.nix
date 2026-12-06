{ pkgs, ... }:

let
  patchedLookingGlass = pkgs.looking-glass-client.overrideAttrs (old: {
    postPatch = (old.postPatch or "") + ''
      sed -i '/^static void checkUUID/,/^}/ c\
      static void checkUUID(void)\
      {\
        return;\
      }' src/main.c
    '';
  });
in
{
  programs.looking-glass-client = {
    enable = true;
    package = patchedLookingGlass;
    settings = {
      app = {
        shmFile = "/dev/kvmfr0";
        allowDMA = true;
      };
      win = {
        keepAspect = true;
        fullScreen = true;
        jitRender = true;
      };
      spice = {
        enable = true;
        audio = false;
        port = 5950;
      };
      input = {
        rawMouse = true;
        escapeKey = "KEY_INSERT";
      };
    };
  };
}
