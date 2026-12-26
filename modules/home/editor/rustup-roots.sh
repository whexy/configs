# rustup-roots.sh DIR: keep one GC root in DIR for each store path the
# installed toolchains need, and drop those of removed toolchains.
set -uo pipefail
shopt -s nullglob
dir=$1
mkdir -p "$dir"
status=0
declare -A wanted=()

for toolchain in "${RUSTUP_HOME:-$HOME/.rustup}"/toolchains/*/; do
  files=("$toolchain"bin/rustc "$toolchain"lib/rustlib/*/bin/gcc-ld/ld.lld)
  while read -r path; do
    wanted[${path##*/}]=$path
  done < <(grep -ahoE '/nix/store/[a-z0-9]{32}-[A-Za-z0-9+._?=-]+' "${files[@]}" 2>/dev/null)
done

for name in "${!wanted[@]}"; do
  nix-store --realise "${wanted[$name]}" --add-root "$dir/$name" >/dev/null || status=1
done

for root in "$dir"/*; do
  [ -n "${wanted[${root##*/}]-}" ] || rm "$root"
done
exit "$status"
