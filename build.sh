#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
cd -- "$(dirname -- "$0")"
kernel=7.3.0-23-generic
headers=/lib/modules/$kernel/build
if [[ $(uname -m) != aarch64 || $(uname -r) != "$kernel" ]]; then
    echo "仅支持 ARM64 Ubuntu $kernel，拒绝为其他内核构建。" >&2
    exit 1
fi
[[ -f "$headers/Module.symvers" ]] || { echo "缺少 $kernel 的完整内核头文件。" >&2; exit 1; }
grep -Fxq "#define UTS_RELEASE \"$kernel\"" "$headers/include/generated/utsrelease.h" || exit 1
if (( $# == 0 )); then set -- lan bt iris; fi
for part in "$@"; do
    case "$part" in
        lan|bt|iris) ;;
        *) echo "用法：bash build.sh [lan] [bt] [iris]" >&2; exit 2 ;;
    esac
done

# Kbuild 不支持路径中含空格，在独立临时目录中构建。
work=$(mktemp -d /tmp/q8b-build.XXXXXXXX)
output=$PWD/out
trap 'rm -rf -- "$work"' EXIT
for part in "$@"; do
    src=$part
    if [[ $part == lan ]]; then src=q8bnet; fi
    cp -R "$src" "$work/"
    (
        cd "$work/$src"
        if [[ $part == lan ]]; then
            dtc -I dts -O dtb -o q8b_lan.dtbo q8b-lan.dtso
            xxd -i q8b_lan.dtbo > drivers/misc/q8b-lan.h
            modules=(pcs_xpcs.ko stmmac.ko gpio-tc956x.ko tc956x_pci.ko dwmac-tc956x.ko)
            sums=SHA256SUMS
        else
            modules=("q8b_$part.ko")
            sums="q8b_$part.sha256"
        fi
        make -C "$headers" M="$PWD" -j4 modules
        for module in "${modules[@]}"; do
            [[ $(modinfo -F vermagic "./$module") == "$kernel "* ]] || exit 1
        done
        sha256sum "${modules[@]}" > "$sums"
        install -Dm644 -t "$output/$part" "${modules[@]}" "$sums"
    )
done
