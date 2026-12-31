{
  lib,
  stdenvNoCC,
  buildDotnetModule,
  fetchFromGitHub,
  dotnetCorePackages,
  makeDesktopItem,
  copyDesktopItems,
  desktopToDarwinBundle,
  imagemagick,
  ffmpeg,
  alsa-lib,
  SDL2,
  sdl3,
  lttng-ust,
  numactl,
  libglvnd,
  libxi,
  udev,
  vulkan-loader,
  nix-update-script,
  nativeWayland ? false,
}:

assert nativeWayland -> stdenvNoCC.hostPlatform.isLinux;

buildDotnetModule (finalAttrs: {
  pname = "osu-lazer";
  version = "2026.1223.1";

  src = fetchFromGitHub {
    owner = "ppy";
    repo = "osu";
    tag = "${finalAttrs.version}-lazer";
    hash = "sha256-ybTnyVkfo7DsPj9AqK9UhfCyobMzneTe1D7iY6r9Unw=";
  };

  projectFile = "osu.Desktop/osu.Desktop.csproj";
  nugetDeps = ./deps.json;

  dotnet-sdk = dotnetCorePackages.sdk_10_0;
  dotnet-runtime = dotnetCorePackages.runtime_10_0;

  nativeBuildInputs = [
    copyDesktopItems
  ]
  ++ lib.optionals stdenvNoCC.hostPlatform.isDarwin [
    desktopToDarwinBundle
    imagemagick
  ];

  # NuGet packages already provide the deps on Darwin
  runtimeDeps = lib.optionals stdenvNoCC.hostPlatform.isLinux [
    ffmpeg
    alsa-lib
    SDL2
    sdl3
    lttng-ust
    numactl

    # needed to avoid:
    # Failed to create SDL window. SDL Error: Could not initialize OpenGL / GLES library
    libglvnd

    # needed for the window to actually appear
    libxi

    # needed to avoid in runtime.log:
    # [verbose]: SDL error log [debug]: Failed loading udev_device_get_action: /nix/store/*-osu-lazer-*/lib/osu-lazer/runtimes/linux-x64/native/libSDL2.so: undefined symbol: _udev_device_get_action
    # [verbose]: SDL error log [debug]: Failed loading libudev.so.1: libudev.so.1: cannot open shared object file: No such file or directory
    udev

    # needed for vulkan renderer, can fall back to opengl if omitted
    vulkan-loader
  ];

  executables = [ "osu!" ];

  makeWrapperArgs = [
    "--set"
    "OSU_EXTERNAL_UPDATE_PROVIDER"
    "1"
  ]
  ++ lib.optionals nativeWayland [
    "--set"
    "SDL_VIDEODRIVER"
    "wayland"
  ];

  postInstall = ''
    install -D ./assets/lazer.png $out/share/icons/hicolor/1024x1024/apps/osu.png

    ${lib.optionalString stdenvNoCC.hostPlatform.isDarwin ''
      for i in 16 32 128 256 512; do
        iconDir="$out/share/icons/hicolor/''${i}x$i"
        mkdir -p "$iconDir/apps" "$iconDir@2/apps"
        magick assets/lazer.png -resize "$i" "$iconDir/apps/osu.png"
        magick assets/lazer.png -resize "$((i * 2))" "$iconDir@2/apps/osu.png"
      done
    ''}

    ${lib.optionalString stdenvNoCC.hostPlatform.isLinux ''
      ln -sft $out/lib/${finalAttrs.pname} ${SDL2}/lib/libSDL2${stdenvNoCC.hostPlatform.extensions.sharedLibrary}
      ln -sft $out/lib/${finalAttrs.pname} ${sdl3}/lib/libSDL3${stdenvNoCC.hostPlatform.extensions.sharedLibrary}
    ''}
  '';

  # bundleid cannot have exclamation mark in it on Darwin
  postFixup = lib.optionalString stdenvNoCC.hostPlatform.isDarwin ''
    substituteInPlace "$out/Applications/osu!.app/Contents/Info.plist" \
      --replace-fail 'org.nixos.osu!' 'org.nixos.osu-lazer'
  '';

  desktopItems = [
    (makeDesktopItem {
      desktopName = "osu!";
      name = "osu";
      exec = "osu! %u";
      icon = "osu";
      comment = "A free-to-win rhythm game. Rhythm is just a *click* away!";
      type = "Application";
      categories = [ "Game" ];
      terminal = false;
      mimeTypes = [
        "application/x-osu-beatmap-archive"
        "application/x-osu-skin-archive"
        "application/x-osu-beatmap"
        "application/x-osu-storyboard"
        "application/x-osu-replay"
        "x-scheme-handler/osu"
      ];
      startupWMClass = "osu!";
      singleMainWindow = true;
      startupNotify = true;
    })
  ];

  passthru.updateScript = nix-update-script {
    extraArgs = [
      "--version-regex=(.*)-lazer"
    ];
  };

  meta = {
    description = "Rhythm is just a *click* away (no score submission or multiplayer, see osu-lazer-bin)";
    homepage = "https://osu.ppy.sh";
    changelog = "https://osu.ppy.sh/home/changelog/lazer/${finalAttrs.version}";
    license = with lib.licenses; [
      mit
      cc-by-nc-40
      unfreeRedistributable # osu-framework contains libbass.so in repository
    ];
    maintainers = with lib.maintainers; [
      gepbird
      thiagokokada
      Guanran928
    ];
    platforms = [
      "aarch64-darwin"
      "aarch64-linux"
      "x86_64-linux"
    ];
    mainProgram = "osu!";
  };
})
