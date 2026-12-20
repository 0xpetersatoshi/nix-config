{
  config,
  lib,
  pkgs,
  namespace,
  ...
}: let
  # Shared options for the TrueNAS NFS mounts. Plain `_netdev` mounts (ordered after the
  # network) with `nofail` so a boot-time race with the TrueNAS VM doesn't fail remote-fs.target
  # or block boot. The retry-until-mounted behaviour lives in the nfs-mounts-ready gate below,
  # which is also what holds Docker back until the real NFS is present. (We deliberately do NOT
  # use x-systemd.automount: converting an already-mounted path to autofs breaks live
  # `nh os switch` activation, and the autofs indirection races Docker's bind mounts.)
  nfsMountOpts = extra:
    [
      "nfsvers=4"
      "hard"
      "_netdev"
      "nofail"
    ]
    ++ extra;

  # Mountpoints that Docker containers bind into. Docker must wait for the real NFS/iSCSI mounts
  # before starting so it never binds an empty underlying directory (e.g. traefik ssl-certs).
  dockerMountpoints = [
    "/mnt/appdata"
    "/mnt/media"
    "/mnt/immich"
    "/mnt/syncthing"
    "/mnt/nextcloud"
    "/mnt/isos"
    "/mnt/appdb"
  ];
in {
  imports = [
    ./hardware-configuration.nix
    ./disks.nix
  ];

  # Enable stylix theme
  ${namespace}.theme.stylix = {
    enable = true;
    theme = "tokyo-night-storm";
  };

  # Add dockerhost group to match TrueNAS permissions
  users = {
    users.${config.user.name} = {
      uid = lib.mkForce 568; # Match UID from TrueNAS
      isNormalUser = lib.mkForce false;
      isSystemUser = true;
      extraGroups = ["apps" "render"];
    };

    groups.apps = {
      gid = 568; # Match the GID from TrueNAS
    };
  };

  fileSystems."/mnt/appdata" = {
    device = "nas.svc.home.internal:/mnt/flashpool/appdata";
    fsType = "nfs";
    options = nfsMountOpts ["rsize=131072" "wsize=131072"];
  };

  fileSystems."/mnt/media" = {
    device = "nas.svc.home.internal:/mnt/flashpool/data";
    fsType = "nfs";
    options = nfsMountOpts ["rsize=1048576" "wsize=1048576"];
  };

  fileSystems."/mnt/immich" = {
    device = "nas.svc.home.internal:/mnt/flashpool/media/immich";
    fsType = "nfs";
    options = nfsMountOpts ["rsize=1048576" "wsize=1048576"];
  };

  fileSystems."/mnt/syncthing" = {
    device = "nas.svc.home.internal:/mnt/flashpool/syncthing";
    fsType = "nfs";
    options = nfsMountOpts ["rsize=1048576" "wsize=1048576"];
  };

  fileSystems."/mnt/nextcloud" = {
    device = "nas.svc.home.internal:/mnt/flashpool/nextcloud";
    fsType = "nfs";
    options = nfsMountOpts ["rsize=1048576" "wsize=1048576"];
  };

  fileSystems."/mnt/isos" = {
    device = "nas.svc.home.internal:/mnt/rustpool/isos";
    fsType = "nfs";
    options = nfsMountOpts ["rsize=1048576" "wsize=1048576"];
  };

  # SQLite configs for jellyfin + *arr live on an ext4 iSCSI zvol from TrueNAS
  # (flashpool/iscsi/appbox-appdb), because SQLite file locks are unreliable over NFS.
  # No enableAutoLoginOut/discoverPortal: that logs in to *every* target discovered on the
  # portal, and TrueNAS also serves the open steam-library target. iscsi-appdb below logs in
  # to the appbox-appdb target only.
  services.openiscsi = {
    enable = true;
    name = "iqn.2026-10.internal.home:appbox";
    # Queue I/O while TrueNAS is down, like the NFS `hard` mounts. The 120s default
    # returns I/O errors, and ext4 then remounts read-only.
    extraConfig = ''
      node.session.timeo.replacement_timeout = 86400
    '';
  };

  systemd.services.iscsi-appdb = let
    target = "iqn.2005-10.org.freenas.ctl:appbox-appdb";
    portal = "10.10.30.2:3260";
  in {
    description = "Log in to the appbox-appdb iSCSI target on TrueNAS";
    after = ["network-online.target" "iscsid.service"];
    wants = ["network-online.target" "iscsid.service"];
    # A restart logs out the session, which (via Requires=) would also unmount /mnt/appdb
    # and stop Docker mid-switch. Only start it at boot (or from the mount gate).
    restartIfChanged = false;
    path = [config.services.openiscsi.package];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      iscsiadm -m node -T ${target} -p ${portal} > /dev/null 2>&1 \
        || iscsiadm -m node -T ${target} -p ${portal} -o new
      iscsiadm -m session 2>/dev/null | grep -q ${target} \
        || iscsiadm -m node -T ${target} -p ${portal} --login
    '';
    preStop = "iscsiadm -m node -T ${target} -p ${portal} --logout || true";
  };

  fileSystems."/mnt/appdb" = {
    device = "/dev/disk/by-label/appdb";
    fsType = "ext4";
    options = ["_netdev" "nofail" "noatime" "x-systemd.requires=iscsi-appdb.service"];
  };

  # Start Docker after /mnt/appdb mounts; stop Docker before /mnt/appdb unmounts.
  systemd.services.docker.unitConfig.RequiresMountsFor = ["/mnt/appdb"];

  boot = {
    # Track the latest kernel instead of pinning a version: pinned kernels keep
    # getting removed from nixpkgs at EOL, which breaks evaluation entirely
    # (linux_7_0 was removed upstream while appbox was still pinned to it).
    kernelPackages = pkgs.linuxPackages_latest;
  };

  environment.systemPackages = with pkgs; [
    lshw
    pciutils
    t3code # `t3 pair` / `t3 project` CLI for the t3code service below
    # Antigravity provider for T3: point its binary path at /run/current-system/sw/bin/agy_acp_server
    # (a generic downloaded binary likely won't run on NixOS). `agy` is for signing in and testing.
    antigravity-acp
    antigravity-cli
  ];

  hardware = {
    drivers = {
      enable = true;
      hasIntelCpu = true;
      hasIntelGpu = true;
    };

    enableAllFirmware = true;
  };

  networking.hostName = "appbox";
  roles.server.enable = true;

  # Open ports for Docker services running in host mode
  networking.firewall.allowedTCPPorts = [
    2222
    8123
    8096
  ];

  # IoT VLAN 70 (Proxmox net1, ens19) and trusted VLAN 20 (net2, ens20) legs for Matter:
  # matter-server needs L2 to the devices for mDNS and IPv6. No DHCPv4. RA is accepted for
  # prefixes and RIO routes only (SLAAC ULA + on-link route + Thread prefix route, no
  # gateway/DNS) because Matter devices advertise their ULA first; without an on-link route
  # every attempt fails "Network is unreachable" before falling back to link-local. Default
  # route stays on ens18. Sorts before the shared 40-wired (DHCP on en*), so it wins.
  #
  # The Apple Thread border routers live on VLAN 20; the Aqara thermostat on VLAN 70 is also a
  # border router for the same Thread network. Every BR advertises the same on-link ULA, so
  # traffic to Thread devices must leave via ens20 (lower metric): replies come back through
  # the Apple BRs, which can only reach appbox's VLAN 20 address. The on-link ULA route stays
  # on ens19 only, so Wi-Fi Matter devices on VLAN 70 are still reached directly.
  systemd.network.networks = let
    matterLeg = name: metric: onLink: {
      matchConfig.Name = name;
      networkConfig = {
        DHCP = "no";
        LinkLocalAddressing = "ipv6";
        IPv6AcceptRA = true;
      };
      ipv6AcceptRAConfig = {
        UseGateway = false;
        UseRoutePrefix = true;
        UseDNS = false;
        UseDomains = false;
        UseOnLinkPrefix = onLink;
        RouteMetric = metric;
      };
      linkConfig.RequiredForOnline = "no";
    };
  in {
    "30-iot" = matterLeg "ens19" 1024 true;
    "31-trusted" = matterLeg "ens20" 512 false;
  };

  # mDNS + Matter.
  networking.firewall.interfaces.ens19.allowedUDPPorts = [5353 5540];
  networking.firewall.interfaces.ens20.allowedUDPPorts = [5353 5540];

  # Global allowedTCPPorts (and sshd's 22) have no interface match, so they'd also accept IoT
  # devices hitting appbox's ens19/ens20 addresses — switched at L2, bypassing the UDM.
  # Refuse new inbound TCP on both legs ahead of them; Matter is UDP.
  networking.firewall.extraCommands = ''
    ip6tables -I nixos-fw -i ens19 -p tcp -m conntrack --ctstate NEW -j nixos-fw-refuse
    ip6tables -I nixos-fw -i ens20 -p tcp -m conntrack --ctstate NEW -j nixos-fw-refuse
  '';

  # Pin GitHub's host key so agents never block on the interactive trust prompt.
  programs.ssh.knownHosts."github.com".publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl";

  # Generate SSH key for the user if it doesn't exist. Its public key is registered on GitHub as
  # both an authentication and a signing key.
  system.activationScripts.generateUserSSHKey = ''
    if [ ! -f /home/${config.user.name}/.ssh/id_ed25519 ]; then
      mkdir -p /home/${config.user.name}/.ssh
      ${pkgs.openssh}/bin/ssh-keygen -t ed25519 -f /home/${config.user.name}/.ssh/id_ed25519 -N ""
      chown -R ${config.user.name}:users /home/${config.user.name}/.ssh
      chmod 700 /home/${config.user.name}/.ssh
      chmod 600 /home/${config.user.name}/.ssh/id_ed25519
      chmod 644 /home/${config.user.name}/.ssh/id_ed25519.pub
    fi
  '';

  services = {
    virtualisation = {
      docker.enable = true;
      podman.enable = false;
    };
  };

  # Hold Docker until every TrueNAS NFS share and the iSCSI /mnt/appdb is actually mounted, so
  # containers bind the real data instead of empty mountpoints (this is what breaks traefik's
  # ssl-certs, and fails the n8n/zitadel file binds, on boot). The loop actively (re)starts each
  # mount unit until the real mount appears — this is also the retry mechanism for a slow/late
  # TrueNAS after a host reboot (a failed iscsi-appdb.service login is retried the same way, since
  # starting mnt-appdb.mount re-starts it), so we don't need automount. An empty directory is not
  # a mountpoint, so `findmnt --mountpoint` keeps that protection without the NFS-only filter.
  #
  # Gate docker.service only — NOT docker.socket. docker.socket lives in basic.target, and a
  # unit ordered After=network-online.target (which comes after basic.target) can't run before
  # it without creating an ordering cycle. That's fine: the socket may listen early, but dockerd
  # only starts via docker.service, which is gated — a queued connection just waits for it.
  systemd.services.nfs-mounts-ready = {
    description = "Wait for TrueNAS NFS and iSCSI mounts before starting Docker";
    after = ["network-online.target"];
    wants = ["network-online.target"];
    before = ["docker.service"];
    requiredBy = ["docker.service"];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      # TrueNAS (a sibling VM) can take minutes to serve NFS after a host reboot; never let
      # the default 90s start timeout fail the gate and take Docker's dependency down with it.
      TimeoutStartSec = "infinity";
    };
    script = ''
      for m in ${lib.concatStringsSep " " dockerMountpoints}; do
        unit="$(${pkgs.systemd}/bin/systemd-escape -p --suffix=mount "$m")"
        n=0
        until ${pkgs.util-linux}/bin/findmnt --mountpoint "$m" > /dev/null 2>&1; do
          ${pkgs.systemd}/bin/systemctl start "$unit" > /dev/null 2>&1 || true
          ${pkgs.coreutils}/bin/sleep 2
          n=$((n + 1))
          # Surface the stall in `systemctl status nfs-mounts-ready` so a hung docker points at the NAS.
          if [ $((n % 30)) -eq 0 ]; then echo "still waiting for $m after $((n * 2))s (is TrueNAS reachable?)"; fi
        done
      done
    '';
  };

  # T3 Code server: web GUI for Claude Code, reachable from desktop/laptop/phone over the
  # tailnet. Binds loopback only; --tailscale-serve publishes it as HTTPS on the tailnet
  # (works because the tailscale module sets the operator to this user). Serve must stay off
  # 443: it binds the tailnet IP, which makes traefik's 0.0.0.0:443 publish fail to start.
  systemd.services.t3code = {
    description = "T3 Code server";
    after = ["network-online.target" "tailscaled.service"];
    wants = ["network-online.target"];
    wantedBy = ["multi-user.target"];
    # Agents need these on PATH to work in repos; the per-user profile provides `claude`.
    path = with pkgs; [git openssh nix bash coreutils tailscale "/etc/profiles/per-user/${config.user.name}"];
    environment.HOME = "/home/${config.user.name}";
    serviceConfig = {
      User = config.user.name;
      WorkingDirectory = "/home/${config.user.name}";
      ExecStart = "${pkgs.t3code}/bin/t3 serve --host 127.0.0.1 --port 3773 --tailscale-serve --tailscale-serve-port 8443";
      Restart = "always";
      # API keys for the OpenCode instances T3 spawns (OpenRouter / Fireworks / Zen models).
      EnvironmentFile = config.sops.templates."t3code.env".path;
    };
  };

  # appbox decrypts with its SSH host key (not the personal age key, which unlocks every secret),
  # and secrets/appbox.yaml holds only what the agents on this box need.
  sops = {
    age.sshKeyPaths = ["/etc/ssh/ssh_host_ed25519_key"];
    secrets = {
      openrouter-api-key.sopsFile = lib.snowfall.fs.get-file "secrets/appbox.yaml";
      fireworks-api-key.sopsFile = lib.snowfall.fs.get-file "secrets/appbox.yaml";
      opencode-zen-api-key.sopsFile = lib.snowfall.fs.get-file "secrets/appbox.yaml";
    };
    templates."t3code.env" = {
      content = ''
        OPENROUTER_API_KEY=${config.sops.placeholder.openrouter-api-key}
        FIREWORKS_API_KEY=${config.sops.placeholder.fireworks-api-key}
        OPENCODE_API_KEY=${config.sops.placeholder.opencode-zen-api-key}
      '';
      restartUnits = ["t3code.service"];
    };
  };

  system = {
    boot = {
      nixConfigurationLimit = 5;
      secureBoot = false;
    };

    stateVersion = "25.05";
  };
}
