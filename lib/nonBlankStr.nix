{ lib }:

lib.types.addCheck lib.types.str (value: builtins.match "[[:space:]]*" value == null)
// {
  description = "non-blank string";
}
