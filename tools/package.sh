#!/bin/bash
# Prepara lo que se publica de una versión: Gaviero compilado para Linux, con su instalador.
#   tools/package.sh 0.2.0 [CARPETA]
# Deja en CARPETA (build/, si no se dice) gaviero-0.2.0-linux-x86_64.tar.gz y su SHA-256.
# Hace falta haber usado antes ./install.sh, que deja Blood y wgpu-native.
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")/.."
version=${1:-}
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { sed -n '2,5s/^# //p' "$0"; exit 1; }
out=$(readlink -m "${2:-build}")
wgpu=$HOME/.local/wgpu-native
blood=$HOME/.blood/toolchains/v$(sed -n 's/^BLOOD_VERSION=//p' install.sh)
name=gaviero-$version-linux-x86_64
[ -e "$wgpu/lib/libwgpu_native.a" ] || { echo "ERROR: ejecuta antes ./install.sh" >&2; exit 1; }
clang=$(bash -c '. ./install.sh && find_clang') || { echo "ERROR: falta Clang 19 o más nuevo" >&2; exit 1; }
[ -d "$blood" ] || blood=$HOME/.blood
work=$(mktemp -d)
# El compilador tiene que estar en la carpeta de wgpu-native (tools/wgpu-cc.in).
compiler=$wgpu/bin/gaviero-package-cc
trap 'rm -rf "$work" "$compiler"' EXIT

# Como el de siempre, pero con wgpu-native dentro del programa y sin rutas de este PC: así es un solo archivo.
sed -e "s|@CLANG@|$clang|" -e "s|-lwgpu_native|\"\$prefix/lib/libwgpu_native.a\" -lm -ldl -lpthread|" \
    -e "s|-Xlinker -rpath -Xlinker \"\$prefix/lib\" ||" tools/wgpu-cc.in >"$compiler"
chmod 755 "$compiler"
if ! grep -q libwgpu_native.a "$compiler" || grep -q -e '-Xlinker -rpath' "$compiler"; then
    echo "ERROR: tools/wgpu-cc.in ha cambiado y este script no" >&2
    exit 1
fi
BLOOD_CC="$compiler" "$(command -v "$blood/blood" || command -v blood)" build --release gaviero.main -o "$work/gaviero" >"$work/log" 2>&1 ||
    { cat "$work/log" >&2; exit 1; }
strip --strip-unneeded "$work/gaviero"

dir=$work/$name
mkdir -p "$dir"/{bin,assets,desktop,licenses}
install -m 755 "$work/gaviero" "$dir/bin/gaviero"
install -m 755 install.sh "$dir/install.sh"
cp -R assets/fonts "$dir/assets/"
cp desktop/gaviero.desktop.in desktop/gaviero.svg "$dir/desktop/"
cp LICENSE NOTICE "$dir/"
cp packaging/README.md "$dir/"
cp packaging/wgpu-native-LICENSE.MIT "$dir/licenses/"
for file in LICENSE THIRD-PARTY-NOTICES.md UNICODE-LICENSE.txt; do cp "$blood/$file" "$dir/licenses/blood-$file"; done
find "$dir" -type d -exec chmod 755 {} + -o -type f ! -name install.sh ! -name gaviero -exec chmod 644 {} +

# Nada de este PC dentro del programa, ni bibliotecas que solo estén en él.
if grep -qaF -e "$HOME/.local" -e "$HOME/.blood" -e "$PWD" "$dir/bin/gaviero"; then echo "ERROR: el programa lleva dentro rutas de este PC" >&2; exit 1; fi
if readelf -d "$dir/bin/gaviero" | grep -q 'NEEDED.*wgpu'; then echo "ERROR: wgpu-native no ha quedado dentro" >&2; exit 1; fi

mkdir -p "$out"
tar -C "$work" --sort=name --owner=0 --group=0 --numeric-owner --mtime="@$(git log -1 --format=%ct 2>/dev/null || date +%s)" -cf - "$name" | gzip -9n >"$out/$name.tar.gz"
(cd "$out" && sha256sum "$name.tar.gz" >"$name.tar.gz.sha256")
echo "$out/$name.tar.gz"
glibc=$(objdump -T "$dir/bin/gaviero" | grep -oE 'GLIBC_2\.[0-9]+' | sort -Vu | tail -1)
echo "Necesita ${glibc/_/ } o más nueva"
