{
  system = "aarch64-darwin"; # use x86_64-darwin for Intel CPU
  # Personal profile: pick the homebrew bundles this host gets.
  darwin = {
    imports = [
      ../modules/darwin/homebrew/common.nix
      ../modules/darwin/homebrew/personal.nix
      ../modules/darwin/quicklook.nix
    ];
  };
  # Home feature modules this host gets (core config is always included).
  home = {
    imports = [
      ../modules/home/zsh.nix
      ../modules/home/git.nix
      ../modules/home/mise.nix
      ../modules/home/herdr.nix
      ../modules/home/gcloud.nix
      ../modules/home/ai
      ../modules/home/colima.nix
      ../modules/home/docker.nix
      ../modules/home/vscode.nix
      ../modules/home/zed.nix
      ../modules/home/langfuse.nix
      ../modules/home/cachepurge
    ];
    # Plenty of personal quota: always Opus instead of the shared opusplan.
    dotfiles.claude.model = "opus";
  };
}
