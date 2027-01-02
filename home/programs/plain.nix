# Programs that are only a package. Each name here is a program like one in
# its own folder: it gets dotfiles.programs.<name>.enable, and a user file
# turns it on. Give a program its own folder once it needs more than its
# package, like a config file or a setting.
#
# There's no `platforms` here, so a program that only runs on one OS gets its
# own folder too, like vlc.
pkgs:
with pkgs;
{
  inherit
    autoconf
    automake
    bc
    btop
    cached-nix-shell
    calibre
    cloudflared
    colima
    cpufetch
    ctop
    curl
    dconf2nix
    devcontainer
    dig
    discord
    dust
    eva
    exiftool
    fastfetch
    fd
    figlet
    flutter
    fop
    fuse
    gcc
    glab
    glow
    gnupg
    gping
    grex
    httpie
    hyperfine
    imagemagick
    inkscape
    jq
    k6
    kamal
    lazysql
    lftp
    libjxl
    libsecret
    localsend
    mpv
    ngrok
    nushell
    obsidian
    onefetch
    ouch
    pandoc
    pdfmixtool
    pinta
    pkg-config
    poppler-utils # pdftotext, pdftohtml, etc
    rclone
    ripgrep
    scc
    shellcheck
    shfmt
    shotcut
    silicon
    slack
    spotify
    stripe-cli
    terminaltexteffects
    terraform
    thunderbird
    tokei
    typora
    typst
    unzip
    watchman
    wget
    zeal
    zellij
    ;

  inherit (llvmPackages_21) clang-tools;
  inherit (unstable) beeper;

  # Named after the program, not the package.
  chrome = google-chrome;
  copilot = github-copilot-cli;
  ffmpeg = ffmpeg-full;
  mysql = mysql84;
  rust = rustup;
  speedtest = ookla-speedtest;
  yq = yq-go;
}
// import ./scripts.nix { inherit pkgs; }
