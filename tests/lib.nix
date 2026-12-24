# Tests for the helpers in lib/ and home/lib/, against the small made-up
# repository in ./fixtures. They only evaluate: nothing is built, and no real
# home is touched.
#
# This returns the cases in nix-unit's shape. The flake gives them as
# `lib.tests`, and nix-unit runs them in the check `lib-tests`, which
# `bin/check --eval` builds. It names each case that fails, even one that
# throws.
{ nixpkgs, home-manager }:
let
  inherit (nixpkgs) lib;

  # ── Fixtures ───────────────────────────────────────────────────────────────

  # Three hosts: box (a NixOS desktop), shed (home-manager only, no roles) and
  # mac (a Mac). alice has a home on box and shed, bob on mac.
  repo = ./fixtures/repo;
  hosts = import (repo + "/config/hosts.nix");
  users = import (repo + "/config/users.nix");

  # One entry changed: `set` adds or replaces fields, `drop` removes one.
  edit =
    entries: name: change:
    entries // { ${name} = change entries.${name}; };
  set = fields: entry: entry // fields;
  drop = field: entry: removeAttrs entry [ field ];

  # True when one sentence holds every word.
  mentions =
    words: sentences: lib.any (sentence: lib.all (word: lib.hasInfix word sentence) words) sentences;

  # ── The data check ─────────────────────────────────────────────────────────

  schema = import ../lib/schema.nix { inherit lib; };
  isMac = system: (import ../lib/roles.nix { inherit lib; }).osOf system == "darwin";
  dataOf = hosts: users: {
    inherit hosts users;
    root = repo;
  };
  check = hosts: users: schema.check (dataOf hosts users);
  problems = hosts: users: schema.problems (dataOf hosts users);
  # The check hands the data back when it passes, and throws when it doesn't.
  passes = hosts: users: check hosts users ? hosts;
  hostProblems = name: change: problems (edit hosts name change) users;

  # The fixture with one mistake.
  brokenHosts = edit hosts "box" (set {
    platform = "nixoss";
  });

  # ── Building the configurations ────────────────────────────────────────────

  # lib/default.nix over some data. Home Manager is replaced by a function
  # that hands back what it was given, so a test can read what a home gets
  # without building it. No test builds a system or a home's modules, so the
  # other inputs are never read and can be left out.
  assemble =
    hosts: users:
    import ../lib {
      inherit hosts users;
      root = repo;
      overlays = [ ];
      inputs = {
        inherit nixpkgs;
        home-manager.lib.homeManagerConfiguration = lib.id;
      };
    };

  # The checks lib/checks.nix makes for a system, by name.
  checksOn =
    hosts: system:
    let
      assembly = assemble hosts users;
    in
    lib.attrNames (
      import ../lib/checks.nix {
        inputs = {
          inherit nixpkgs home-manager;
          self = repo;
        };
        inherit (assembly)
          checkedData
          nixosConfigs
          darwinConfigs
          homeConfigs
          ;
      } system
    );

  # What the modules of a home, like "alice@box", get.
  argsOf =
    home: hosts: users:
    (assemble hosts users).homeConfigs.${home}.extraSpecialArgs;
  onBox = argsOf "alice@box" hosts users;
  onShed = argsOf "alice@shed" hosts users;
  onMac = argsOf "bob@mac" hosts users;

  # ── Modules ────────────────────────────────────────────────────────────────

  importModules = import ../lib/importModules.nix { inherit lib; };
  mkHomeModule = import ../home/lib/mkHomeModule.nix;
  mkGnomeExtensionModule = import ../home/lib/mkGnomeExtensionModule.nix;
  mkSystemModule = import ../system/lib/mkSystemModule.nix;

  # The fixture programs, by the folder importModules finds them in.
  programs = "tests/fixtures/programs";
  namesIn = importModules ({ name, ... }: _: name);
  filesIn = importModules ({ file, ... }: _: file);

  # A tiny home on a fixture host, with the fixture programs in the real
  # wrapper and the named ones turned on. homeOn gives its config.
  evalHomeOn =
    hostname: enabled:
    let
      host = hosts.${hostname};
      pkgs = nixpkgs.legacyPackages.${host.system};
    in
    home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      # As lib/mkHomeConfig.nix passes them.
      extraSpecialArgs = {
        inherit hostname;
        isDarwin = isMac host.system;
        isLinux = !isMac host.system;
      };
      modules = [
        ../home/lib
        {
          home.username = "alice";
          home.homeDirectory = if isMac host.system then "/Users/alice" else "/home/alice";
          home.stateVersion = host.stateVersion;
          dotfiles.programs = lib.genAttrs enabled (_: {
            enable = true;
          });
        }
      ]
      ++ importModules mkHomeModule programs
      ++ import ../home/lib/plainPrograms.nix { inherit lib pkgs; }
      ++ import ../home/lib/gnomeExtensions.nix { inherit lib pkgs; };
    };
  homeOn = hostname: enabled: (evalHomeOn hostname enabled).config;

  # Evaluated once: Home Manager checks every assertion of a home it hands
  # back, so each evaluation costs the same as a whole home.
  boxEval = evalHomeOn "box" [
    "demo"
    "links"
  ];
  boxHome = boxEval.config;
  macHome = homeOn "mac" [ "mac-only" ];
  wrongOsHome = homeOn "box" [ "mac-only" ];
  brokenLinkHome = homeOn "box" [ "broken-link" ];
  plainHome = homeOn "box" [ "tokei" ];

  # boxHome with one more module, not wrapped like the fixture programs.
  boxHomeWith = module: (boxEval.extendModules { modules = [ module ]; }).config;
  checkoutDirectory = directory: (boxHomeWith { dotfiles.directory = directory; }).dotfiles.directory;

  # The helpers every home module gets, and the link mkSymlink must make: one
  # out of the store, to `target` in the checkout.
  inherit (boxEval._module.args) checkoutPath mkSymlink;
  linksTo =
    target: entry: entry.source.outPath == (boxHome.lib.file.mkOutOfStoreSymlink target).outPath;

  # GNOME (a fixture that imports the real program) with one of the real
  # extensions in plain.nix turned on.
  gnomeHome = boxHomeWith {
    dotfiles.programs.gnome.enable = true;
    dotfiles.programs.gnome.extensions.vitals.enable = true;
  };
  inherit (nixpkgs.legacyPackages.x86_64-linux.gnomeExtensions) vitals printers;

  shortcutBinding =
    binding:
    (boxHomeWith {
      dotfiles.programs.gnome.shortcuts.terminal = {
        inherit binding;
        name = "Terminal";
        command = "ghostty";
      };
    }).dotfiles.programs.gnome.shortcuts.terminal.binding;

  # Give the real zsh module its switches without installing the tools.
  zshTools = [
    "docker"
    "git"
    "elixir"
    "fzf"
  ];
  # Real programs whose hooks go in ~/.zshrc.
  hookPrograms = [
    "zoxide"
    "mise"
    "direnv"
  ];
  realProgram =
    name:
    let
      file = "home/programs/${name}/${name}.nix";
    in
    mkHomeModule { inherit name file; } (import (../. + "/${file}"));
  zshWith =
    enabled:
    boxHomeWith {
      imports = map realProgram hookPrograms;
      options.dotfiles.programs = lib.genAttrs zshTools (name: {
        enable = lib.mkEnableOption name;
      });
      config.dotfiles.programs = lib.genAttrs ([ "zsh" ] ++ enabled) (_: {
        enable = true;
      });
    };
  zshHome = zshWith (zshTools ++ hookPrograms);
  noZshHome = homeOn "box" [ ];
  zshrc = zshHome.home.file."./.zshrc".text;
  # Where a step starts in ~/.zshrc.
  at = step: lib.stringLength (lib.head (lib.splitString step zshrc));

  gitHome =
    profile:
    boxHomeWith {
      imports = [
        (realProgram "git")
        profile
      ];
      _module.args.user.name = "Alice";
      dotfiles.programs.git.enable = true;
    };
  gitSigning =
    settings:
    let
      home = gitHome { dotfiles.programs.git = settings; };
    in
    {
      inherit (home.dotfiles.programs.git) signingKey signingProgram;
    };

  # A system module that sets one value, turned on or off.
  systemWith =
    enabled:
    (lib.evalModules {
      specialArgs.pkgs = { };
      modules = [
        { options.environment = lib.mkOption { type = lib.types.attrs; }; }
        { environment.ALWAYS = "on"; }
        { dotfiles.modules.demo.enable = enabled; }
        (mkSystemModule
          {
            name = "demo";
            file = "tests/fixtures/demo.nix";
          }
          (_: {
            environment.DEMO = "on";
          })
        )
      ];
    }).config.environment;

  # ── Scripts ────────────────────────────────────────────────────────────────

  # The kind of a script in ./fixtures/scripts: one of each kind, and a Python
  # one, which is neither.
  scriptKind = import ../lib/scriptKind.nix { inherit lib; } ./fixtures/scripts;

  # ── Cases ──────────────────────────────────────────────────────────────────

  # An expression and the value it must have.
  values = {
    signingOptionsAcceptNull = {
      expr =
        (gitSigning { signingKey = null; }).signingKey == null && (gitSigning { }).signingProgram == null;
      expected = true;
    };
    # The values reach the Git config whole, spaces and all.
    signingOptionsKeepSpaces =
      let
        git =
          (gitHome {
            dotfiles.programs.git = {
              signingKey = "~/.ssh/signing key.pub";
              signingProgram = "/Applications/Signing App/sign";
            };
          }).programs.git.iniContent;
      in
      {
        expr = {
          inherit (git.user) signingKey;
          signingProgram = git.gpg.ssh.program;
        };
        expected = {
          signingKey = "~/.ssh/signing key.pub";
          signingProgram = "/Applications/Signing App/sign";
        };
      };
    # A profile changes one Git setting and keeps the rest of its section.
    aGitSettingOverridesOnlyItself =
      let
        inherit ((gitHome { programs.git.settings.alias.st = "status --short"; }).programs.git.iniContent)
          alias
          ;
      in
      {
        expr = {
          inherit (alias) st;
          keepsTheRest = lib.length (lib.attrNames alias) > 1;
        };
        expected = {
          st = "status --short";
          keepsTheRest = true;
        };
      };
    aCheckoutBesideTheStore = {
      expr = checkoutDirectory "${builtins.storeDir}house/dots";
      expected = "${builtins.storeDir}house/dots";
    };
    # `nix run nixpkgs#…` in a home uses the nixpkgs the home is built from.
    aHomeNamesItsNixpkgsInTheRegistry = {
      expr = lib.any (
        module: lib.isAttrs module && (module.nix.registry.nixpkgs.flake or null) == nixpkgs
      ) (assemble hosts users).homeConfigs."alice@box".modules;
      expected = true;
    };

    enableForPicksByHostOrRole = {
      expr = {
        host = onBox.enableFor [ "box" ];
        anotherHost = onShed.enableFor [ "box" ];
        role = onBox.enableFor [ "desktop" ];
        aRoleTheHostLacks = onShed.enableFor [ "desktop" ];
        aMix = onShed.enableFor [
          "desktop"
          "shed"
        ];
        disableFor = onBox.disableFor [ "desktop" ];
      };
      expected = {
        host = true;
        anotherHost = false;
        role = true;
        aRoleTheHostLacks = false;
        aMix = true;
        disableFor = false;
      };
    };
    everyHostGetsItsOsAsARole = {
      expr = {
        nixos = onBox.enableFor [ "linux" ];
        homeOnly = onShed.enableFor [ "linux" ];
        mac = onMac.enableFor [ "darwin" ];
        macIsNotLinux = onMac.enableFor [ "linux" ];
        darwinWithNoMacLeft = (argsOf "alice@box" (removeAttrs hosts [ "mac" ]) users).enableFor [
          "darwin"
        ];
      };
      expected = {
        nixos = true;
        homeOnly = true;
        mac = true;
        macIsNotLinux = false;
        darwinWithNoMacLeft = false;
      };
    };
    leftOutFieldsGetTheirDefaults = {
      expr = {
        inherit ((check hosts users).hosts.shed) platform roles darwinStateVersion;
        inherit ((check hosts users).users.bob) extraGroups;
      };
      expected = {
        platform = null;
        roles = [ ];
        darwinStateVersion = null;
        extraGroups = [ ];
      };
    };
    theRulesListEverythingTheyFind = {
      expr = lib.length (
        problems (edit hosts "shed" (set {
          users = [ "alicia" ];
          roles = [ "box" ];
        })) (users // { carol.name = "Carol"; })
      );
      # alicia is unknown, box is a host, and carol has no home file.
      expected = 3;
    };
    theConfigurationsOfTheFixture = {
      expr =
        let
          assembly = assemble hosts users;
        in
        {
          homes = lib.attrNames assembly.homeConfigs;
          nixos = lib.attrNames assembly.nixosConfigs;
          darwin = lib.attrNames assembly.darwinConfigs;
          systems = assembly.hostSystems;
        };
      expected = {
        homes = [
          "alice@box"
          "alice@shed"
          "bob@mac"
        ];
        nixos = [ "box" ];
        darwin = [ "mac" ];
        systems = [
          "x86_64-linux"
          "aarch64-darwin"
        ];
      };
    };
    nixosGetsTheSystemThroughTheHost = {
      expr =
        let
          mkNixos = import ../lib/mkNixosConfig.nix {
            inputs.nixpkgs.lib.nixosSystem =
              args:
              assert !(args ? system);
              args.specialArgs.host.system;
            pkgsFor = { };
          };
        in
        mkNixos "box" {
          host = hosts.box;
          inherit users;
        };
      expected = "x86_64-linux";
    };
    aHomeGetsItsEntries = {
      expr = {
        hostSystem = onBox.host.system;
        userName = onBox.user.name;
      };
      expected = {
        hostSystem = "x86_64-linux";
        userName = "Alice";
      };
    };
    eachSystemGetsItsChecks = {
      expr = {
        linux = checksOn hosts "x86_64-linux";
        mac = checksOn hosts "aarch64-darwin";
      };
      expected = {
        linux = [
          "alice@box"
          "alice@shed"
          "lib-tests"
          "lint"
          "nixos-box"
        ];
        mac = [
          "bob@mac"
          "darwin-mac"
          "lib-tests"
          "lint"
        ];
      };
    };
    # checkoutPath gives the place in the checkout as a string, for scripts.
    aCheckoutPathIsInTheCheckout = {
      expr = checkoutPath ./fixtures/programs/links/folder/inside.conf;
      expected = "/home/alice/.dotfiles/tests/fixtures/programs/links/folder/inside.conf";
    };
    # A wrapped module gets every module arg it names, not only the ones its
    # wrapper names.
    aWrappedModuleGetsAnyModuleArg = {
      expr =
        (boxHomeWith {
          imports = [
            (mkHomeModule {
              name = "greeter";
              file = "tests/lib.nix";
            } ({ greeting, ... }: { home.sessionVariables.GREETING = greeting; }))
          ];
          _module.args.greeting = "hello";
          dotfiles.programs.greeter.enable = true;
        }).home.sessionVariables.GREETING;
      expected = "hello";
    };
    aProgramReadsItsSettingsAsCfg = {
      expr =
        (boxHomeWith {
          imports = [
            (mkHomeModule
              {
                name = "greeter";
                file = "tests/lib.nix";
              }
              (
                { lib, cfg, ... }: {
                  options.greeting = lib.mkOption {
                    type = lib.types.str;
                    default = "hi";
                  };
                  home.sessionVariables.GREETING = cfg.greeting;
                }
              )
            )
          ];
          dotfiles.programs.greeter = {
            enable = true;
            greeting = "hello";
          };
        }).home.sessionVariables.GREETING;
      expected = "hello";
    };
    anExtensionReadsItsSettingsAsCfg = {
      expr =
        (boxHomeWith {
          imports = [
            (mkGnomeExtensionModule
              {
                name = "greeter";
                file = "tests/lib.nix";
              }
              (
                {
                  lib,
                  pkgs,
                  cfg,
                  ...
                }:
                {
                  package = pkgs.hello;
                  options.greeting = lib.mkOption {
                    type = lib.types.str;
                    default = "hi";
                  };
                  dconf.settings."test/greeter".greeting = cfg.greeting;
                }
              )
            )
          ];
          dotfiles.programs.gnome.enable = true;
          dotfiles.programs.gnome.extensions.greeter = {
            enable = true;
            greeting = "hello";
          };
        }).dconf.settings."test/greeter".greeting;
      expected = "hello";
    };
    everyHomeKnowsItsOs = {
      expr = {
        inherit (onBox) isDarwin isLinux;
        mac = { inherit (onMac) isDarwin isLinux; };
      };
      expected = {
        isDarwin = false;
        isLinux = true;
        mac = {
          isDarwin = true;
          isLinux = false;
        };
      };
    };
    # The stray notes.md and the `_draft` folder are left out.
    modulesAreFoundByFolder = {
      expr = namesIn programs;
      expected = [
        "broken-link"
        "demo"
        "gnome"
        "idle"
        "links"
        "mac-only"
        "zsh"
      ];
    };
    zshPluginsFollowTheTools =
      let
        minimal = (zshWith [ ]).programs.zsh;
        base = [
          "colored-man-pages"
          "command-not-found"
          "extract"
        ];
      in
      {
        expr = {
          alone = minimal.oh-my-zsh.plugins;
          fzfTab = lib.any (plugin: plugin.name == "fzf-tab") minimal.plugins;
          gitOnly = (zshWith [ "git" ]).programs.zsh.oh-my-zsh.plugins;
          all = zshHome.programs.zsh.oh-my-zsh.plugins;
        };
        expected = {
          alone = base;
          fzfTab = false;
          gitOnly = base ++ [
            "git"
            "gitignore"
          ];
          all = [
            "colored-man-pages"
            "command-not-found"
            "docker-compose"
            "extract"
            "git"
            "gitignore"
            "mix"
          ];
        };
      };
    # ~/.zshrc loads in the order the shell needs: the instant prompt first,
    # zshrc (sourced from the checkout, so an edit needs no rebuild) before
    # oh-my-zsh, zoxide's hook right after oh-my-zsh, fzf-tab after compinit
    # and before the plugins that wrap widgets, the jump to the `chwd` folder
    # after zoxide's hook so it lands on the folder stack and in zoxide, and
    # syntax highlighting last.
    zshLoadsInOrder =
      let
        steps = [
          "p10k-instant-prompt"
          "source /home/alice/.dotfiles/home/programs/zsh/zshrc"
          "source $ZSH/oh-my-zsh.sh"
          "zoxide init zsh"
          "fzf-tab/fzf-tab.plugin.zsh"
          "zsh-autosuggestions/zsh-autosuggestions.plugin.zsh"
          "&& gtwd"
          "zsh-syntax-highlighting.zsh"
        ];
      in
      {
        expr = lib.sort (a: b: at a < at b) (lib.filter (step: lib.hasInfix step zshrc) steps);
        expected = steps;
      };
    # So mise wraps the command-not-found handler in handlers.zsh.
    miseHookLoadsAfterZshrc = {
      expr = {
        loads = lib.hasInfix "mise activate zsh" zshrc;
        afterZshrc = at "source /home/alice/.dotfiles/home/programs/zsh/zshrc" < at "mise activate zsh";
      };
      expected = {
        loads = true;
        afterZshrc = true;
      };
    };
    # direnv's hook comes from its Home Manager module, not from oh-my-zsh.
    direnvHookLoads = {
      expr = lib.hasInfix "direnv hook zsh" zshrc;
      expected = true;
    };
    aProgramAppliesOnlyWhereItIsOn = {
      expr = {
        enabled = boxHome.home.sessionVariables.DEMO or null;
        disabled = boxHome.home.sessionVariables ? IDLE;
        onItsOwnOs = macHome.home.sessionVariables.MAC_ONLY or null;
      };
      expected = {
        enabled = "on";
        disabled = false;
        onItsOwnOs = "on";
      };
    };
    gitWithoutAKeyKeepsSigningOff =
      let
        git = (gitHome { }).programs.git;
      in
      {
        expr = {
          inherit (git) includes;
          inherit (git.iniContent.user) name useConfigOnly;
          email = git.iniContent.user.email or null;
          signer = git.iniContent.gpg.ssh.program or null;
          signs = git.iniContent.commit.gpgSign or false;
          lfs = git.iniContent.filter.lfs.required;
          lfsClean = git.iniContent.filter.lfs.clean;
          imageDiff = git.iniContent.diff ? image;
        };
        expected = {
          includes = [ ];
          name = "Alice";
          useConfigOnly = true;
          email = null;
          signer = null;
          signs = false;
          lfs = true;
          lfsClean = "git-lfs clean -- %f";
          imageDiff = false;
        };
      };
    gitWithASignerAndDiffTools =
      let
        git =
          (gitHome {
            dotfiles.programs.git = {
              diffTools = true;
              email = "alice@example.com";
              emailByDirectory."~/Code/Work/" = "alice@work.example.com";
              signingKey = "~/.ssh/test.pub";
              signingProgram = "/test/signer";
            };
          }).programs.git;
      in
      {
        expr = {
          includes = map (entry: { inherit (entry) condition contents; }) git.includes;
          inherit (git.iniContent.user) email signingKey;
          inherit (git.iniContent.gpg) format;
          signer = git.iniContent.gpg.ssh.program;
          signs = git.iniContent.commit.gpgSign && git.iniContent.tag.gpgSign;
          imageDiff = git.iniContent.diff.image.cacheTextconv;
        };
        expected = {
          includes = [
            {
              condition = "gitdir:~/Code/Work/";
              contents.user.email = "alice@work.example.com";
            }
          ];
          email = "alice@example.com";
          signingKey = "~/.ssh/test.pub";
          format = "ssh";
          signer = "/test/signer";
          signs = true;
          imageDiff = true;
        };
      };
    aPlainProgramIsAProgramToo = {
      expr = {
        on = lib.elem nixpkgs.legacyPackages.x86_64-linux.tokei plainHome.home.packages;
        off = lib.elem nixpkgs.legacyPackages.x86_64-linux.gvfs plainHome.home.packages;
      };
      expected = {
        on = true;
        off = false;
      };
    };
    # An extension in plain.nix is an extension like one with a folder: turned
    # on, GNOME enables it and its package is installed.
    aPlainExtensionIsAnExtensionToo = {
      expr = {
        enabled = map (extension: extension.id) gnomeHome.programs.gnome-shell.extensions;
        installed = lib.elem vitals gnomeHome.home.packages;
        off = lib.elem printers gnomeHome.home.packages;
      };
      expected = {
        enabled = [ vitals.extensionUuid ];
        installed = true;
        off = false;
      };
    };
    aShortcutKeepsItsBinding = {
      expr = shortcutBinding "<Super>Return";
      expected = "<Super>Return";
    };
    aSystemModuleAppliesOnlyWhenItIsOn = {
      expr = {
        on = systemWith true;
        off = systemWith false;
      };
      expected = {
        on = {
          ALWAYS = "on";
          DEMO = "on";
        };
        off.ALWAYS = "on";
      };
    };
    aShellScript = {
      expr = scriptKind "shell";
      expected = "shell";
    };
    aXonshScript = {
      expr = scriptKind "xonsh";
      expected = "xonsh";
    };
  };

  # Each must be true. Most read the sentence a rule of the schema writes.
  holds = {
    theFixturePasses = passes hosts users;
    aLessCommonSystemPasses = passes (edit hosts "shed" (set {
      system = "riscv64-linux";
    })) users;
    aHomeOnlyHostNeedsNoSystemFiles = problems (hosts // { loft = hosts.shed; }) users == [ ];

    # Turning zsh on adds no activation step, so a switch fetches nothing.
    zshAddsNoActivationStep =
      lib.attrNames zshHome.home.activation == lib.attrNames noZshHome.home.activation;

    anUnknownUserIsNamed = mentions [ "config/hosts.nix: shed.users has \"alicia\"" ] (
      hostProblems "shed" (set {
        users = [ "alicia" ];
      })
    );
    aPlatformMustFitTheSystem =
      mentions
        [ "box.platform is \"darwin\", which needs a darwin system, but box.system is \"x86_64-linux\"" ]
        (
          hostProblems "box" (set {
            platform = "darwin";
            darwinStateVersion = 6;
          })
        );
    aMacNeedsDarwinStateVersion = mentions [ "mac is a Mac, so it needs `darwinStateVersion`" ] (
      hostProblems "mac" (drop "darwinStateVersion")
    );
    anOsRoleMustFitTheSystem =
      mentions [ "shed.roles" "darwin" "x86_64-linux" ] (
        hostProblems "shed" (set {
          roles = [
            "desktop"
            "darwin"
          ];
        })
      )
      && mentions [ "mac.roles" "linux" "aarch64-darwin" ] (
        hostProblems "mac" (set {
          roles = [ "linux" ];
        })
      );
    listingTheActualOsStillWorks = passes (edit hosts "box" (set {
      roles = [
        "desktop"
        "linux"
      ];
    })) users;
    aRoleCannotBeNamedLikeAHost = mentions [ "\"shed\" is both a host and a role" ] (
      hostProblems "box" (set {
        roles = [ "shed" ];
      })
    );
    aHostCannotBeNamedLikeAnOsRole = mentions [ "\"linux\" is both a host and a role" ] (
      problems (hosts // { linux = hosts.shed; }) users
    );
    aUserNeedsAHomeFile = mentions [ "config/users.nix: carol needs home/users/carol.nix" ] (
      problems hosts (users // { carol.name = "Carol"; })
    );
    aNixosHostNeedsItsFiles =
      let
        found = problems (hosts // { attic = hosts.box; }) users;
      in
      mentions [ "attic needs system/hosts/attic.nix" ] found
      && mentions [ "attic needs system/hosts/attic/hardware.nix" ] found;

    # importModules hands each wrapper the module's file, from the repo root,
    # for messages. Each one must be there.
    aModuleKnowsItsFile =
      let
        files = filesIn programs;
      in
      lib.elem "tests/fixtures/programs/links/links.nix" files
      && lib.all (file: builtins.readFileType (../. + "/${file}") == "regular") files;

    aLinkPointsIntoTheCheckout =
      linksTo "/home/alice/.dotfiles/tests/fixtures/programs/links/linked.conf"
        boxHome.home.file.".linked";
    aFolderCanBeLinkedAndForced =
      linksTo "/home/alice/.dotfiles/tests/fixtures/programs/links/folder"
        boxHome.home.file.".linked-folder"
      && boxHome.home.file.".linked-folder".force;
    # A checkout somewhere else gets links to it, not to ~/.dotfiles.
    aLinkFollowsTheDotfilesDirectory =
      linksTo "/srv/dots/tests/fixtures/programs/links/linked.conf"
        (boxHomeWith { dotfiles.directory = "/srv/dots"; }).home.file.".linked";
    # Every home module can take mkSymlink, wrapped or not.
    aModuleOutsideTheWrapperCanLink =
      linksTo "/home/alice/.dotfiles/tests/fixtures/programs/links/linked.conf"
        (boxHomeWith (
          { mkSymlink, ... }:
          {
            home.file.".bare" = mkSymlink ./fixtures/programs/links/linked.conf;
          }
        )).home.file.".bare";
  };

  # Each must stop the evaluation with an error that `expectedError.msg`, a
  # regular expression, finds. The text keeps a fixture that breaks for some
  # other reason from passing as a caught mistake.
  stops = {
    anEmptyUserName = {
      expr = check hosts (
        edit users "alice" (set {
          name = "";
        })
      );
      expectedError.msg = "users\\.alice\\.name' is not of type";
    };
    aBlankUserName = {
      expr = check hosts (
        edit users "alice" (set {
          name = "\r\n";
        })
      );
      expectedError.msg = "users\\.alice\\.name' is not of type";
    };
    aRelativeCheckout = {
      expr = checkoutDirectory "dots";
      expectedError.msg = "dotfiles\\.directory' is not of type";
    };
    aCheckoutInTheStore = {
      expr = checkoutDirectory (toString nixpkgs);
      expectedError.msg = "dotfiles\\.directory' is not of type";
    };
    theStoreRootAsCheckout = {
      expr = checkoutDirectory builtins.storeDir;
      expectedError.msg = "dotfiles\\.directory' is not of type";
    };
    theStoreRootWithATrailingSlashAsCheckout = {
      expr = checkoutDirectory "${builtins.storeDir}/";
      expectedError.msg = "dotfiles\\.directory' is not of type";
    };
    anAliasForTheStoreRootAsCheckout = {
      expr = checkoutDirectory "${builtins.storeDir}/../${baseNameOf builtins.storeDir}";
      expectedError.msg = "dotfiles\\.directory' is not of type";
    };
    aNonStoreObjectUnderTheStoreAsCheckout = {
      expr = checkoutDirectory "${builtins.storeDir}/.links";
      expectedError.msg = "dotfiles\\.directory' is not of type";
    };
    anEmptySigningKey = {
      expr = (gitSigning { signingKey = ""; }).signingKey;
      expectedError.msg = "git\\.signingKey' is not of type";
    };
    anEmptySigningProgram = {
      expr = (gitSigning { signingProgram = ""; }).signingProgram;
      expectedError.msg = "git\\.signingProgram' is not of type";
    };
    aBlankSigningKey = {
      expr = (gitSigning { signingKey = "\r"; }).signingKey;
      expectedError.msg = "git\\.signingKey' is not of type";
    };
    anEmptyEmail = {
      expr = (gitHome { dotfiles.programs.git.email = ""; }).dotfiles.programs.git.email;
      expectedError.msg = "git\\.email' is not of type";
    };
    aBlankDirectoryEmail = {
      expr =
        (gitHome { dotfiles.programs.git.emailByDirectory."~/Code/Work/" = " "; })
        .dotfiles.programs.git.emailByDirectory."~/Code/Work/";
      expectedError.msg = "git\\.emailByDirectory.*is not of type";
    };
    aBlankSigningProgram = {
      expr = (gitSigning { signingProgram = "\r\n"; }).signingProgram;
      expectedError.msg = "git\\.signingProgram' is not of type";
    };
    # The four typos that used to pass in silence, and others like them.
    aMisspelledPlatform = {
      expr = check brokenHosts users;
      expectedError.msg = "hosts\\.box\\.platform' is not of type";
    };
    aMisspelledField = {
      expr = check (edit hosts "box" (set {
        rolse = [ "desktop" ];
      })) users;
      expectedError.msg = "hosts\\.box\\.rolse' does not exist";
    };
    aMisspelledSystem = {
      expr = check (edit hosts "shed" (set {
        system = "x86-64-linux";
      })) users;
      expectedError.msg = "hosts\\.shed\\.system' is not of type";
    };
    aMissingStateVersion = {
      expr = check (edit hosts "shed" (drop "stateVersion")) users;
      expectedError.msg = "hosts\\.shed\\.stateVersion' was accessed but has no value";
    };
    aUserListedTwice = {
      expr = check (edit hosts "shed" (set {
        users = [
          "alice"
          "alice"
        ];
      })) users;
      expectedError.msg = "hosts\\.shed\\.users' is not of type .*each listed once";
    };
    aRoleListedTwice = {
      expr = check (edit hosts "box" (set {
        roles = [
          "desktop"
          "desktop"
        ];
      })) users;
      expectedError.msg = "hosts\\.box\\.roles' is not of type .*each listed once";
    };
    # A field the schema doesn't know, in a user entry: a typo, or one it has
    # dropped.
    anUnknownUserField = {
      expr = check hosts (
        edit users "alice" (set {
          extraSpecialArgs.tea = "yes";
        })
      );
      expectedError.msg = "users\\.alice\\.extraSpecialArgs' does not exist";
    };
    brokenDataStopsTheHomes = {
      expr = lib.attrNames (assemble brokenHosts users).homeConfigs;
      expectedError.msg = "hosts\\.box\\.platform' is not of type";
    };
    brokenDataStopsTheChecks = {
      expr = checksOn brokenHosts "x86_64-linux";
      expectedError.msg = "hosts\\.box\\.platform' is not of type";
    };

    anUnknownNameInEnableFor = {
      expr = onBox.enableFor [ "dekstop" ];
      expectedError.msg = "unknown host or role dekstop";
    };
    aHostWhereTheUserHasNoHome = {
      expr = onBox.enableFor [ "mac" ];
      expectedError.msg = "mac is a host where alice has no home";
    };

    anEmptyShortcutBinding = {
      expr = shortcutBinding "";
      expectedError.msg = "shortcuts\\.terminal\\.binding' is not of type";
    };
    aBlankShortcutBinding = {
      expr = shortcutBinding " \t\r\n";
      expectedError.msg = "shortcuts\\.terminal\\.binding' is not of type";
    };

    aFolderWithoutItsModule = {
      expr = namesIn "tests/fixtures/broken-modules";
      expectedError.msg = "broken-modules/half-made has no half-made\\.nix";
    };
    aWrongOsProgramNamesItselfAndTheHost = {
      expr = wrongOsHome.home.sessionVariables;
      expectedError.msg = "dotfiles.programs.mac-only only runs on darwin, but it's enabled on box [(]linux[)]";
    };
    aLinkToAMissingFile = {
      expr = brokenLinkHome.home.file.".missing".source;
      expectedError.msg = "broken-link/not-here\\.conf does not exist";
    };
    # The old way, `mkSymlink "file"`, must stop the build.
    aLinkFromAString = {
      expr = (mkSymlink "linked.conf").source;
      expectedError.msg = "mkSymlink takes a path like \\./config [(]no quotes[)]";
    };
    # A path outside the repo has no place in the checkout. The message names
    # the helper, not lib.path.
    aLinkFromOutsideTheRepo = {
      expr = (mkSymlink /nowhere/config).source;
      expectedError.msg = "mkSymlink: /nowhere/config is not in this repo";
    };
    aCheckoutPathToAMissingFile = {
      expr = checkoutPath ./fixtures/programs/links/not-here;
      expectedError.msg = "checkoutPath: tests/fixtures/programs/links/not-here does not exist";
    };

    aScriptOfNeitherKind = {
      expr = scriptKind "python";
      expectedError.msg = "python is neither a shell nor a xonsh script";
    };
  };

  # Every case under the name nix-unit reports it by, like
  # "test values: enableForPicksByHostOrRole". nix-unit runs only the
  # attributes whose name starts with "test".
  casesOf =
    kind: toCase: lib.mapAttrs' (name: case: lib.nameValuePair "test ${kind}: ${name}" (toCase case));
in
casesOf "values" lib.id values
// casesOf "holds" (expr: {
  inherit expr;
  expected = true;
}) holds
// casesOf "stops" lib.id stops
# The docs checks in ./docs.nix, each a list of problems that must be empty.
// casesOf "docs" (problems: {
  expr = problems;
  expected = [ ];
}) (import ./docs.nix { inherit lib; })
