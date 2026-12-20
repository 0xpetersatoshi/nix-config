{...}: {
  igloo.user = {
    enable = true;
    name = "peter";
  };

  cli.programs.nh.enable = true;
  cli.ai.claude-code.enable = true;
  cli.languages.python.enable = true;

  home.stateVersion = "25.05";
}
