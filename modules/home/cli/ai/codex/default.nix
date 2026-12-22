{
  config,
  lib,
  namespace,
  pkgs,
  ...
}:
with lib;
with lib.${namespace}; let
  cfg = config.cli.ai.codex;

  isDarwin = pkgs.stdenv.hostPlatform.isDarwin;

  # Codex runs `notify` after each turn, passing the event JSON as the last argument.
  notifyTurn =
    if isDarwin
    then ''
      [ "$(${pkgs.jq}/bin/jq -r '.type' <<<"$1")" = "agent-turn-complete" ] || exit 0
      cwd=$(${pkgs.jq}/bin/jq -r '.cwd // ""' <<<"$1" | ${pkgs.coreutils}/bin/xargs -I{} ${pkgs.coreutils}/bin/basename {})
      /usr/bin/osascript -e "display notification \"Finished in ''${cwd:-session}\" with title \"Codex\" sound name \"Glass\""
    ''
    else ''
      [ "$(${pkgs.jq}/bin/jq -r '.type' <<<"$1")" = "agent-turn-complete" ] || exit 0
      cwd=$(${pkgs.jq}/bin/jq -r '.cwd // ""' <<<"$1" | ${pkgs.coreutils}/bin/xargs -I{} ${pkgs.coreutils}/bin/basename {})
      ${pkgs.libnotify}/bin/notify-send -a "Codex" -u normal -i dialog-information "Codex" "Finished in ''${cwd:-session}"
      ${pkgs.pulseaudio}/bin/paplay ${pkgs.sound-theme-freedesktop}/share/sounds/freedesktop/stereo/complete.oga >/dev/null 2>&1 &
    '';

  notifyScript = pkgs.writeShellScript "codex-notify" notifyTurn;

  # Same skills as Claude Code; each <name>.yaml is a SKILL.md.
  claudeSkills = ../claude/skills;
in {
  options.cli.ai.codex = with types; {
    enable = mkBoolOpt false "Whether or not to enable the codex tui";
  };

  config = mkIf cfg.enable {
    programs.codex = {
      enable = true;
      # Codex writes to config.toml itself (e.g. trusted projects), so merge instead of symlinking.
      mutableSettings = true;
      settings = {
        notify = ["${notifyScript}"];
        # Terminal notification when Codex needs an approval (turn completion is handled by notify).
        tui.notifications = ["approval-requested"];
      };
      skills =
        lib.mapAttrs' (name: _:
          lib.nameValuePair (lib.removeSuffix ".yaml" name) (claudeSkills + "/${name}"))
        (builtins.readDir claudeSkills);
    };
  };
}
