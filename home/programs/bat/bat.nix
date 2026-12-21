_: {
  programs.bat = {
    enable = true;

    config = {
      style = "plain";
      # Picks the dark or light theme from the terminal's background.
      theme = "auto";
      # No quotes: Home Manager adds them.
      theme-dark = "Monokai Extended";
      theme-light = "GitHub";
    };
  };

  # Only in a shell you type in. A script that calls `cat` gets the real one.
  home.shellAliases.cat = "bat -p";
}
