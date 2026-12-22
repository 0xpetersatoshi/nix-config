{
  description = "Peter's Nix/NixOS Config";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    nixpkgs-stable.url = "github:nixos/nixpkgs/release-26.05";
    # Bumped independently (`nix flake update nixpkgs-opencode`) to get a fresh opencode without updating everything.
    nixpkgs-opencode.url = "github:nixos/nixpkgs/nixos-unstable";
    # TODO: drop when the PROCHOT regression in 7.3.x is fixed. Framework kernel pinned to 7.3.0:
    # 7.3.8 leaves PROCHOT asserted (MSR 0x64f = 0x10001), locking all cores at 400 MHz.
    nixpkgs-kernel.url = "github:nixos/nixpkgs/1c89083e451e891152365b799595cf7790a43325";

    darwin = {
      url = "github:LnL7/nix-darwin/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    snowfall-lib = {
      url = "github:snowfallorg/lib";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nur = {
      url = "github:nix-community/NUR";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    lanzaboote = {
      url = "github:nix-community/lanzaboote";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nixos-hardware = {
      url = "github:NixOS/nixos-hardware/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    sops-nix = {
      url = "github:mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    disko.url = "github:nix-community/disko";

    stylix = {
      url = "github:danth/stylix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    catppuccin.url = "github:catppuccin/nix";

    zjstatus = {
      url = "github:dj95/zjstatus";
    };

    zj-radar = {
      url = "github:marktoda/zj-radar";
    };

    # Hyprland

    hypr-contrib = {
      url = "github:hyprwm/contrib";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    hyprcursor = {
      url = "github:hyprwm/Hyprcursor";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    pyprland = {
      url = "github:hyprland-community/pyprland";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    walker = {
      url = "github:abenz1267/walker";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    dms = {
      url = "github:AvengeMedia/DankMaterialShell";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    danksearch = {
      url = "github:AvengeMedia/danksearch";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # hyprpanel = {
    #   url = "github:0xpetersatoshi/HyprPanel/rename-module";
    #   inputs.nixpkgs.follows = "nixpkgs";
    # };

    zen-browser = {
      url = "github:0xc000022070/zen-browser-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    worktrunk = {
      url = "github:max-sixty/worktrunk";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    hunk = {
      url = "github:modem-dev/hunk";
      inputs.nixpkgs.follows = "nixpkgs";
      # bun2nix evaluates outputs for x86_64-darwin, which nixpkgs unstable
      # (26.11) dropped; keep it on 25.11 until upstream drops that system
      inputs.bun2nix.inputs.nixpkgs.follows = "nixpkgs-stable";
    };

    herdr = {
      url = "github:ogulcancelik/herdr";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    try = {
      url = "github:tobi/try";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Source-only: we vendor a couple of files (e.g. nautilus-python
    # extensions) out of Omarchy. `nix flake update omarchy` pulls upstream.
    omarchy = {
      url = "github:basecamp/omarchy";
      flake = false;
    };
  };

  outputs = inputs: let
    lib = inputs.snowfall-lib.mkLib {
      inherit inputs;
      src = ./.;

      snowfall = {
        metadata = "igloo";
        namespace = "igloo";
        meta = {
          name = "igloo";
          title = "Igloo";
        };
      };
    };
  in
    lib.mkFlake {
      channels-config = {
        allowUnfree = true;
      };

      home-manager = {
        backupFileExtension = "hm.bak";
      };

      overlays = with inputs; [
        nur.overlays.default
	(final: prev: {
          direnv = prev.direnv.overrideAttrs (_: { doCheck = false; });
        })
      ];

      homes.modules = with inputs; [
        sops-nix.homeManagerModules.sops
        walker.homeManagerModules.default
        dms.homeModules.dank-material-shell
        danksearch.homeModules.dsearch
        hunk.homeManagerModules.default
        try.homeModules.default
        # hyprpanel.homeManagerModules.hyprpanel
      ];

      systems.modules = {
        darwin = with inputs; [
          home-manager.darwinModules.home-manager
          sops-nix.darwinModules.sops
          stylix.darwinModules.stylix
        ];
        nixos = with inputs; [
          disko.nixosModules.disko
          home-manager.nixosModules.home-manager
          lanzaboote.nixosModules.lanzaboote
          sops-nix.nixosModules.sops
          stylix.nixosModules.stylix
        ];
      };

      deploy = lib.mkDeploy {inherit (inputs) self;};
    };
}
