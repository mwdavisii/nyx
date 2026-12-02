{ config, lib, pkgs, ... }:

with lib;
let cfg = config.nyx.modules.app.antigravity;
in
{
  options.nyx.modules.app.antigravity = {
    enable = mkEnableOption "Google Antigravity IDE";
    package = mkOption {
      description = "Package for the Antigravity IDE. Set to null to use a system-installed copy (e.g. via AUR on Arch).";
      type = with types; nullOr package;
      default = pkgs.antigravity-ide;
    };
    cli = {
      enable = mkEnableOption "Google Antigravity CLI (terminal agent client)";
      package = mkOption {
        description = "Package for the Antigravity CLI. Set to null to use a system-installed copy.";
        type = with types; nullOr package;
        default = pkgs.antigravity-cli;
      };
    };
  };

  config = mkMerge [
    (mkIf cfg.enable {
      home.packages = lib.optionals (cfg.package != null) [ cfg.package ];
    })
    (mkIf cfg.cli.enable {
      home.packages = lib.optionals (cfg.cli.package != null) [ cfg.cli.package ];
    })
  ];
}
