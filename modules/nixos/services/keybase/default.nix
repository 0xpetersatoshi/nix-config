{
  config,
  lib,
  namespace,
  ...
}:
with lib;
with lib.${namespace}; let
  cfg = config.services.${namespace}.keybase;
in {
  options.services.${namespace}.keybase = {
    enable = mkEnableOption "Enable the keybase service";
  };

  config = mkIf cfg.enable {
    # No keybase-gui: nixpkgs marks it insecure (vendors EOL Electron). Use the `keybase` CLI.
    services = {
      keybase.enable = true;
      kbfs.enable = true;
    };
  };
}
