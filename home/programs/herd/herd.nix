{
  pkgs,
  mkSymlink,
  ...
}:
{
  home.packages = with pkgs; [
    (callPackage ./package.nix { })
  ];

  home.file.".agents/skills/herd" = mkSymlink ./skills/herd;
  home.file.".agents/skills/herd-clean" = mkSymlink ./skills/herd-clean;
}
