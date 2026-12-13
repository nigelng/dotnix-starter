# Ghostty: Nix defaults + optional user-editable local.conf (see ghostty_local.conf.example).
# On when a ghostty or ghostty@tip cask is listed in apps JSON, or set
# my.ghostty.enable = true (e.g. Ghostty installed from nixpkgs or a DMG).
# Home Manager manages the config files only, never the app.
moduleArgs@{
  lib,
  config,
  ...
}:
let
  # Optional: overlays import this module à la carte without appConfig.
  appConfig = moduleArgs.appConfig or config._module.args.appConfig or { };
  theme = import ./themes/default.nix;
in
{
  options.my.ghostty.enable = lib.mkOption {
    type = lib.types.bool;
    default = lib.any (c: lib.elem c (appConfig.casks or [ ])) [
      "ghostty"
      "ghostty@tip"
    ];
    defaultText = lib.literalExpression ''
      lib.any (c: lib.elem c (appConfig.casks or [ ])) [ "ghostty" "ghostty@tip" ]
    '';
    description = "Write Nix-managed Ghostty config (~/.config/ghostty/config and config.d/nix.conf).";
  };

  config = lib.mkIf config.my.ghostty.enable {
    home.file = {
      ".config/ghostty/config".text = ''
        config-file = ${config.xdg.configHome}/ghostty/config.d/nix.conf
        config-file = ?${config.xdg.configHome}/ghostty/local.conf
      '';
      ".config/ghostty/config.d/nix.conf".text = ''
        font-family = ${theme.uiFont}
        font-size = 14
        theme = ${theme.ghosttyTheme}
      '';
    };
  };
}
