{...}: {
  igloo.user = {
    enable = true;
    name = "peter";
  };

  cli.programs.nh.enable = true;
  cli.ai.claude-code.enable = true;
  cli.ai.codex.enable = true;
  cli.ai.opencode.enable = true;
  cli.languages.go.enable = true;
  cli.languages.python.enable = true;
  cli.languages.rust.enable = true;
  cli.languages.typescript.enable = true;

  # Git using the host's generated SSH key (see generateUserSSHKey in the appbox system config)
  # for both auth and commit signing. Not the shared cli.programs.git module: that signs via
  # 1Password, which this headless box lacks.
  programs.git = {
    enable = true;
    settings = {
      user = {
        name = "0xPeterSatoshi";
        email = "dev@ngml.me";
      };
      init.defaultBranch = "main";
      pull.rebase = true;
      url."git@github.com:".insteadOf = "https://github.com/";
      gpg.format = "ssh";
    };
    signing = {
      key = "~/.ssh/id_ed25519.pub";
      signByDefault = true;
    };
  };

  home.stateVersion = "25.05";
}
