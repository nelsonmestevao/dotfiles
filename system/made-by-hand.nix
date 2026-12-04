# What a host needs that no switch can make: a secret, or something that lives
# outside this repo. A NixOS config adds it to these lists, next to what needs
# it:
#
#   dotfiles.madeByHand.files = [
#     {
#       path = "/home/me/.config/restic/restic.pw";
#       what = "The password of the Restic repositories.";
#       how = "Write the password in it, on one line.";
#     }
#   ];
#
# The lists go to /etc/dotfiles/made-by-hand.json. bin/doctor reads that file
# on the machine and says what is missing and how to make it.
{
  config,
  lib,
  ...
}:
let
  # A file or a folder: where it is, what it is, and how to make it.
  thing = lib.types.submodule {
    options = {
      path = lib.mkOption {
        type = lib.types.str;
        example = "/home/me/.config/restic/restic.pw";
        description = "Where it is.";
      };
      what = lib.mkOption {
        type = lib.types.str;
        example = "The password of the Restic repositories.";
        description = "What it is, in a sentence.";
      };
      how = lib.mkOption {
        type = lib.types.str;
        example = "Write the password in it, on one line.";
        description = "How to make it.";
      };
    };
  };
in
{
  options.dotfiles.madeByHand = {
    files = lib.mkOption {
      type = lib.types.listOf thing;
      default = [ ];
      description = "The files this host needs made by hand.";
    };
    folders = lib.mkOption {
      type = lib.types.listOf thing;
      default = [ ];
      description = "The folders this host needs made by hand.";
    };
    rcloneRemotes = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "gdrive" ];
      description = "The rclone remotes this host needs, by name. `rclone config` makes one.";
    };
  };

  config.environment.etc."dotfiles/made-by-hand.json".text =
    builtins.toJSON config.dotfiles.madeByHand;
}
