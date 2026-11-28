{
  system = "aarch64-darwin"; # use x86_64-darwin for Intel CPU
  # work-atdj profile: common homebrew bundle + work-atdj's own (currently empty) extras,
  # + quicklook.
  darwin = {
    imports = [
      ../modules/darwin/homebrew/common.nix
      ../modules/darwin/homebrew/work-atdj.nix
      ../modules/darwin/quicklook.nix
    ];
  };
  # Home feature modules this host gets (core config is always included).
  # A function module so the extra skills path follows the derived user's home.
  home =
    { config, ... }:
    {
      imports = [
        ../modules/home/zsh.nix
        ../modules/home/git.nix
        ../modules/home/gcloud.nix
        ../modules/home/ai
        ../modules/home/colima.nix
        ../modules/home/docker.nix
        ../modules/home/vscode.nix
        ../modules/home/gitea.nix
        ../modules/home/zscaler.nix
        ../modules/home/cachepurge
      ];
      # Work skills kept outside the shared skills repo; linked beside its skills.
      dotfiles.skills.extraDirs = [ "${config.home.homeDirectory}/Developer/skills-atdj" ];
    };
}
