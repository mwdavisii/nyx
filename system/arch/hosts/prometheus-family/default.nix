{ ... }:

# Shared host module for family accounts on prometheus. The flake maps each
# kid account to this module via `config = "prometheus-family"`; identity
# comes from the per-user `users/<name>.nix` file.
{
  imports = [ ../../../../home/shared/profiles/family-desktop.nix ];
}
