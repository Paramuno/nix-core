{
  lib,
  appimageTools,
  fetchurl,
}:
let
  pname = "pureref";
  version = "2.1.4";

  src = fetchurl {
    url = "https://github.com/Paramuno/linux-binaries/releases/download/pureref-v${version}/PureRef-${version}_x64.Appimage";
    hash = "sha256-7HhONcMLT7/Ntn+cG3jyYsIlvp4dRP8YvlvMRNLX+ZU=";
  };

  appimageContents = appimageTools.extract { inherit pname version src; };
in
appimageTools.wrapType2 {
  inherit pname version src;

  extraPkgs =
    pkgs: with pkgs; [
      wayland
      libxkbcommon
    ];

  extraInstallCommands = ''
    install -m 444 -D ${appimageContents}/pureref.desktop -t $out/share/applications

    sed -i 's/^Exec=.*$/Exec=pureref %f/' $out/share/applications/pureref.desktop

    cp -r ${appimageContents}/usr/share/icons $out/share
  '';
}
