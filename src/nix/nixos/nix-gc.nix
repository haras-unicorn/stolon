{
  self.nixosModules.nix-gc = {
    flake = true;
    value =
      { config, lib, ... }:
      let
        cfg = config.stolon.gc;
      in
      lib.mkIf (config.stolon.enable && cfg.enable) {
        nix.gc = {
          automatic = true;
          dates = "daily";
          persistent = true;
          options = "--delete-older-than ${toString cfg.retentionDays}d";
        };
      };
  };
}
