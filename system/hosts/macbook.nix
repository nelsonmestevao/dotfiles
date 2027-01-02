{
  ...
}:
{
  # ── Packages & Homebrew ──────────────────────────────────────────────
  dotfiles.modules.homebrew.enable = true;

  # ── Keyboard ─────────────────────────────────────────────────────────
  # Caps Lock acts as Control.
  system.keyboard.enableKeyMapping = true;
  system.keyboard.remapCapsLockToControl = true;

  # ── Security ─────────────────────────────────────────────────────────
  # sudo takes a fingerprint.
  security.pam.services.sudo_local.touchIdAuth = true;
}
