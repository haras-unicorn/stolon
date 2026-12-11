{ inputs, ... }:

{
  self.nixosModules.nix-build = {
    flake = true;
    value =
      {
        config,
        lib,
        pkgs,
        ...
      }:
      let
        cfg = config.stolon.gc;

        # NixOS tests do not allow overlays on their machines, so haraspkgs is
        # applied to the package set here and not through `nixpkgs.overlays`.
        harasPackages = (pkgs.extend inputs.haraspkgs.overlays.default).harasPackages;

        cleanup = harasPackages.writeNushellApplication {
          name = "stolon-result-gcroots";
          runtimeInputs = [
            pkgs.coreutils
            pkgs.git
            pkgs.util-linux
            config.nix.package
          ];
          libraries = [ ../../../nu ];
          text = harasPackages.renderMustacheText {
            name = "stolon-result-gcroots";
            text = builtins.readFile ./cleanup.nu;
            vars.retentionDays = builtins.toJSON cfg.retentionDays;
          };
        };
      in
      {
        config = lib.mkIf (config.stolon.enable && cfg.enable) {
          systemd.services.stolon-result-gcroots = {
            description = "Remove the result gcroots of inactive projects";
            serviceConfig = {
              Type = "oneshot";
              ExecStart = lib.getExe cleanup;
            };
          };
        };
      };
  };
}
