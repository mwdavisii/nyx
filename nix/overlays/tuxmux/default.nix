{ ... }:

# Fix tuxmux's build script for cargo's new build directory layout.
#
# tuxmux 0.2.3's build.rs writes completions and man pages to
# `OUT_DIR.ancestors().nth(4)`, expecting that to be `target/<triple>`. Newer
# cargo (seen with 1.100) nests OUT_DIR one level deeper:
#   old: target/<triple>/release/build/tuxmux-<hash>/out
#   new: target/<triple>/release/build/tuxmux/<hash>/out
# so the files land in `target/<triple>/release` and nixpkgs' postInstall can't
# find them. Locate the `build` directory by name instead of counting levels,
# which works with either layout.
#
# Set postPatch outright rather than appending to old.postPatch: standalone
# home-manager hosts apply our overlays twice (pkgsBySystem, then
# nixpkgs.overlays in lib/default.nix), and a second --replace-fail would abort.
#
# Drop this once upstream or nixpkgs fixes it.

_final: prev:

{
  tuxmux = prev.tuxmux.overrideAttrs (_old: {
    postPatch = ''
      substituteInPlace build.rs \
        --replace-fail '.nth(4)' '.skip_while(|p| !p.ends_with("build")).nth(2)'
    '';
  });
}
