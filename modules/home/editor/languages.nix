# Per-language editing support. `editor.<language>.enable` installs the
# language's `packages` (its toolchain) and, with the development Neovim, its
# `tools`: the language servers, formatters and linters that the Neovim
# config's matching entry (nvim/lua/dotfiles/languages.lua) finds on PATH.
{
  config,
  lib,
  pkgs,
  perSystem,
  ...
}:
let
  cfg = config.dotfiles.editor;

  # Only GCC's own names: `cc`, `c++`, `cpp` and the binutils stay clang's.
  gccCommands = pkgs.runCommand "gcc-commands" { } ''
    mkdir -p "$out/bin"
    ln -s ${pkgs.gcc}/bin/gcc ${pkgs.gcc}/bin/g++ "$out/bin/"
  '';

  # Finds the libraries that builds outside a devshell most often ask for.
  # Set here and not in the session, where a devshell's own pkg-config would
  # find them too.
  pkgConfig = pkgs.writeShellScriptBin "pkg-config" ''
    export PKG_CONFIG_PATH="''${PKG_CONFIG_PATH:+$PKG_CONFIG_PATH:}${
      lib.concatMapStringsSep ":"
        (pkg: "${lib.getDev pkg}/lib/pkgconfig:${lib.getDev pkg}/share/pkgconfig")
        (
          with pkgs;
          [
            bzip2
            libffi
            libusb1
            libxml2
            ncurses
            openssl
            readline
            sqlite
            xz
            zlib
            zstd
          ]
        )
    }"
    exec ${lib.getExe pkgs.pkg-config-unwrapped} "$@"
  '';

  languages = with pkgs; {
    c = {
      description = "C/C++";
      packages = [
        clang
        cmake
        gnumake
        llvm
        man-pages # Linux API man pages (sections 2-7)
        man-pages-posix # POSIX man pages (listen, socket, etc.)
      ]
      # GDB does not run on Apple silicon, and Xcode has a gcc of its own.
      ++ lib.optionals stdenv.hostPlatform.isLinux [
        gccCommands
        gdb
        pkgConfig
        perSystem.pwndbg.pwndbg
      ];
      tools = [ clang-tools ];
    };
    config = {
      description = "config file (YAML/TOML/JSON)";
      tools = [
        prettier
        tombi
        vscode-langservers-extracted
        yaml-language-server
        yamlfmt
      ];
    };
    go = {
      description = "Go";
      packages = [ go ];
      tools = [
        golangci-lint
        gopls
      ];
    };
    javascript = {
      description = "JavaScript/TypeScript";
      packages = [
        bun
        deno
        nodejs
        pnpm
      ];
      tools = [
        prettier
        vscode-langservers-extracted # ESLint's server
        vtsls
      ];
    };
    lua = {
      description = "Lua";
      tools = [
        lua-language-server
        stylua
      ];
    };
    markdown = {
      description = "Markdown and MDX";
      tools = [
        mdx-language-server
        prettier
      ];
    };
    nix = {
      description = "Nix";
      tools = [
        nixd
        nixfmt
      ];
    };
    python = {
      description = "Python";
      packages = [
        # Whatever version the channel provides, with the modules scripts
        # most often import without declaring them.
        (python3.withPackages (p: [
          p.pillow
          # Installing into this Python stays refused, with an error that
          # points to a venv.
          p.pip
          p.pyyaml
        ]))
        uv
      ];
      tools = [
        basedpyright
        ruff
      ];
    };
    rust = {
      description = "Rust";
      # rustup also provides rust-analyzer and rustfmt.
      packages = [ rustup ];
    };
    shell = {
      description = "shell script";
      tools = [
        shellcheck
        shfmt
      ];
    };
    typst = {
      description = "Typst";
      packages = [ typst ];
      # websocat is the WebSocket client of Neovim's live preview.
      tools = [
        tinymist
        typstyle
        websocat
      ];
    };
    zig = {
      description = "Zig";
      packages = [ zig ];
      tools = [ zls ];
    };
  };
in
{
  options.dotfiles.editor = lib.mapAttrs (_: language: {
    enable = lib.mkEnableOption "${language.description} editing support";
  }) languages;

  config.home = {
    packages = lib.concatLists (
      lib.mapAttrsToList (
        name: language:
        lib.optionals cfg.${name}.enable (
          language.packages or [ ]
          ++ lib.optionals (cfg.neovim.enable && cfg.neovim.dev) (language.tools or [ ])
        )
      ) languages
    );

    # `npm install -g` would otherwise write to the store. The folder's bin is
    # last on PATH (dotfiles.shell.userBinPath).
    sessionVariables = lib.mkIf (cfg.javascript.enable && pkgs.stdenv.hostPlatform.isLinux) {
      NPM_CONFIG_PREFIX = "$HOME/.local";
    };
  };
}
