{ config, lib, ... }:

# Link a shared, multi-user game disk into $HOME.
#
# Steam (and Heroic) want library folders under the user's home, but the games
# disk is shared by every account on the machine (setgid `games` + default
# ACLs, see setup/arch/README.md). This drops a plain symlink
# ~/<linkName> -> <path> so each account can add the same library.
#
# A direct symlink (not home.file / mkOutOfStoreSymlink, which chains through
# the Nix store) keeps the path Steam records stable across generations.

with lib;
let
  cfg = config.nyx.modules.gaming.sharedLibrary;
in
{
  options.nyx.modules.gaming.sharedLibrary = {
    enable = mkEnableOption "symlink to a shared multi-user game library";
    path = mkOption {
      description = "Mount point of the shared games disk.";
      type = types.str;
      default = "/mnt/games";
    };
    linkName = mkOption {
      description = "Name of the symlink created in $HOME.";
      type = types.str;
      default = "games";
    };
  };

  config = mkIf cfg.enable {
    home.activation.linkSharedGameLibrary = hm.dag.entryAfter [ "writeBoundary" ] ''
      link="$HOME/${cfg.linkName}"
      target=${escapeShellArg cfg.path}
      if [ -L "$link" ]; then
        if [ "$(readlink "$link")" != "$target" ]; then
          run ln -sfn $VERBOSE_ARG "$target" "$link"
        fi
      elif [ -d "$link" ] && [ -z "$(ls -A "$link")" ]; then
        # Empty directory (e.g. a former mount point): replace it with the link.
        run rmdir "$link"
        run ln -s $VERBOSE_ARG "$target" "$link"
      elif [ -e "$link" ]; then
        warnEcho "sharedLibrary: $link exists and is not a symlink; leaving it alone"
      else
        run ln -s $VERBOSE_ARG "$target" "$link"
      fi
    '';
  };
}
