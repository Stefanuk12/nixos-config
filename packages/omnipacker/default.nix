{
  lib,
  stdenv,
  fetchurl,
  dpkg,
  autoPatchelfHook,
  wrapGAppsHook3,
  webkitgtk_4_1,
  gtk3,
  libsoup_3,
  openssl,
  icu,
  zlib,
}:
stdenv.mkDerivation (finalAttrs: {
  pname = "omnipacker";
  version = "1.5.2";

  src = fetchurl {
    url = "https://github.com/elgreams/OmniPacker/releases/download/v${finalAttrs.version}/OmniPacker-${finalAttrs.version}.amd64.Linux.deb";
    hash = "sha256-ibp5DpIVkjcMNy2rzDg/mKQIC/gYnH6FGQ/kk4tJtkM=";
  };

  nativeBuildInputs = [
    dpkg
    autoPatchelfHook
    wrapGAppsHook3
  ];

  buildInputs = [
    webkitgtk_4_1
    gtk3
    libsoup_3
    openssl
    stdenv.cc.cc.lib
  ];

  installPhase = ''
    runHook preInstall
    mkdir -p $out
    cp -r usr/* $out/
    runHook postInstall
  '';

  # DepotDownloader is a single-file .NET app: strip truncates the bundle appended to the ELF, and
  # it dlopens ICU and OpenSSL at runtime.
  dontStrip = true;
  runtimeDependencies = map lib.getLib [
    icu
    openssl
    zlib
  ];

  # GTK3 always draws its own title bar on Wayland unless the compositor offers KDE server-side
  # decorations (Hyprland doesn't); under XWayland it leaves decorations to the WM, which draws none.
  preFixup = ''
    gappsWrapperArgs+=(--set GDK_BACKEND x11)
  '';

  meta = {
    description = "GUI frontend for DepotDownloader with 7-Zip packing";
    homepage = "https://github.com/elgreams/OmniPacker";
    license = lib.licenses.gpl3Plus;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
    mainProgram = "omnipacker";
  };
})
