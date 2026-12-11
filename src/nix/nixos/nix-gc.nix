{
  self.nixosModules.nix-gc = {
    flake = true;
    value =
      { config, lib, ... }:
      let
        cfg = config.stolon.gc;

        cleanups = [
          "stolon-direnv-gcroots.service"
          "stolon-result-gcroots.service"
        ];
      in
      lib.mkIf (config.stolon.enable && cfg.enable) {
        nix.gc = {
          automatic = true;
          dates = "daily";
          persistent = true;
          options = "--delete-older-than ${toString cfg.retentionDays}d";
        };

        # Wants and after, so the collection runs once the stale roots are
        # gone, and still runs when a cleanup fails.
        systemd.services.nix-gc = {
          wants = cleanups;
          after = cleanups;
        };
      };
  };
}
