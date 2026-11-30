{
  config,
  lib,
  pkgs,
  ...
}:
{
  options.myModules.system.ollama.enable = lib.mkEnableOption "ollama (CUDA) with preloaded models";

  config = lib.mkIf config.myModules.system.ollama.enable {
    services.ollama = {
      enable = true;
      package = pkgs.ollama-cuda;
      # Models: services.ollama.loadModels in the host (or site) config; pulled in the background
    };
    myModules.system.smoke.checks.ollama =
      let
        url = "http://${config.services.ollama.host}:${toString config.services.ollama.port}/api/version";
      in
      "curl -sf --retry 5 --retry-connrefused --retry-delay 2 ${url} >/dev/null || { echo no answer: ${url}; false; }";
  };
}
