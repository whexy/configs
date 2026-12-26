# Shell lines that append the folders user installs land in to PATH, after
# every managed one, so an install never shadows what Nix provides. Each folder
# is added once, however many startup files run these lines.
''
  for userBin in "$HOME/.local/bin" "$HOME/.cargo/bin" "$HOME/go/bin" "$HOME/.bun/bin" /usr/local/bin; do
    case ":$PATH:" in
    *":$userBin:"*) ;;
    *) export PATH="$PATH:$userBin" ;;
    esac
  done
  unset userBin
''
