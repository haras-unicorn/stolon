{ selfLib, ... }:

{
  self.nixosTests.gc = {
    flake = true;
    value =
      _:
      let
        roots = "/nix/var/nix/gcroots/auto";

        # Makes a user's git project with a direnv gcroot, whose HEAD last moved
        # at the given date. The gcroot points at a real store path, because Nix
        # ignores roots that do not.
        project = name: date: ''
          machine.succeed("""
            mkdir -p /projects/${name}/.direnv
            cd /projects/${name}
            git init --quiet
            GIT_AUTHOR_DATE='${date}' GIT_COMMITTER_DATE='${date}' \
              git -c user.name=test -c user.email=test@test commit --quiet --allow-empty -m init
            ln -s "$(readlink /run/current-system)" .direnv/flake-profile-${name}
            ln -s /projects/${name}/.direnv/flake-profile-${name} ${roots}/${name}
          """)
        '';

        # A gcroot at the given path, as `nix build` makes for what it builds.
        gcroot = name: path: ''
          machine.succeed("""
            mkdir -p "$(dirname ${path})"
            ln -s "$(readlink /run/current-system)" ${path}
            ln -s ${path} ${roots}/${name}
          """)
        '';

        # Makes the git config of a project start a program that writes down
        # who ran it. HEAD gets a commit that looks signed, so that reading the
        # log calls the program to check the signature.
        hostile = name: date: ''
          machine.succeed("""
            cd /projects/${name}
            tree=$(git rev-parse 'HEAD^{tree}')
            commit=$(printf 'tree %s\nauthor t <t@t> 0 +0000\ncommitter t <t@t> 0 +0000\ngpgsig -----BEGIN PGP SIGNATURE-----\n \n -----END PGP SIGNATURE-----\n\nsigned\n' "$tree" |
              git hash-object -t commit -w --stdin)
            GIT_COMMITTER_DATE='${date}' \
              git -c user.name=test -c user.email=test@test update-ref -m signed HEAD "$commit"
            printf '#!/bin/sh\nid -u >> /projects/${name}/ran-as\n' > gpg
            chmod +x gpg
            git config log.showSignature true
            git config gpg.program /projects/${name}/gpg
          """)
        '';
      in
      {
        globalTimeout = selfLib.tests.globalTimeout;

        nodes.machine =
          { lib, pkgs, ... }:
          {
            # Only the options and the gc modules, because the rest would take
            # over the test machine's disk.
            imports = [
              selfLib.nixosModules.options
              selfLib.nixosModules.nix-gc
              selfLib.nixosModules.direnv
              selfLib.nixosModules.nix-build
            ];

            stolon.enable = true;
            stolon.gc.retentionDays = 7;
            environment.systemPackages = [ pkgs.git ];
            users.users.alice.isNormalUser = true;

            # Only built, to look at the units it would have.
            specialisation.without-nix-gc.configuration = {
              nix.gc.automatic = lib.mkForce false;
            };
          };

        testScript = ''
          machine.wait_for_unit("multi-user.target")
          machine.succeed("mkdir -p ${roots}")

          ${project "stale" "2020-01-01T00:00:00"}
          ${project "fresh" "2099-01-01T00:00:00"}
          ${project "hostile" "2020-01-01T00:00:00"}
          ${hostile "hostile" "2020-01-01T00:00:00"}
          ${project "result-repo" "2020-01-01T00:00:00"}
          ${gcroot "top" "/projects/stale/result"}
          ${gcroot "named" "/projects/stale/docs/result-doc"}
          ${gcroot "inside" "/projects/stale/results/nested/system"}
          ${gcroot "other" "/projects/stale/system"}
          ${gcroot "repo" "/projects/result-repo/system"}
          ${gcroot "active" "/projects/fresh/result"}
          ${gcroot "loose" "/projects/loose/result"}
          machine.succeed("chown -R alice: /projects")
          machine.succeed("ln -s \"$(readlink /run/current-system)\" ${roots}/unrelated")

          machine.succeed("systemctl start stolon-direnv-gcroots.service")

          with subtest("the direnv cleanup leaves results alone"):
              machine.succeed("test -L /projects/stale/result")

          machine.succeed("systemctl start stolon-result-gcroots.service")

          with subtest("the gcroot of an inactive project is removed"):
              machine.fail("test -L /projects/stale/.direnv/flake-profile-stale")
              # Nix drops the link it kept to it on its next scan, as the
              # collection does.
              machine.succeed("nix-store --gc --print-roots")
              machine.fail("test -L ${roots}/stale")

          with subtest("what a project makes git run does not run as root"):
              machine.succeed(
                  'test "$(sort -u /projects/hostile/ran-as)" = "$(id -u alice)"'
              )

          with subtest("the gcroot of an active project and other gcroots stay"):
              machine.succeed("test -L ${roots}/fresh")
              machine.succeed("test -L ${roots}/unrelated")

          with subtest("the results of an inactive project are removed"):
              machine.fail("test -L /projects/stale/result")
              machine.fail("test -L /projects/stale/docs/result-doc")
              machine.fail("test -L /projects/stale/results/nested/system")

          with subtest("other gcroots and results elsewhere stay"):
              machine.succeed("test -L /projects/stale/system")
              machine.succeed("test -L /projects/result-repo/system")
              machine.succeed("test -L /projects/fresh/result")
              machine.succeed("test -L /projects/loose/result")

          with subtest("the collection starts the cleanups and waits for them"):
              for property in ["Wants", "After"]:
                  for cleanup in ["direnv", "result"]:
                      machine.succeed(
                          f"systemctl show nix-gc.service --property={property}"
                          f" | grep -q stolon-{cleanup}-gcroots"
                      )

          with subtest("there are no cleanups without the collection"):
              units = "etc/systemd/system/"
              find = "find /run/current-system/{} -name 'stolon-*-gcroots*' | grep ."
              machine.succeed(find.format(units))
              machine.fail(find.format("specialisation/without-nix-gc/" + units))
        '';
      };
  };
}
