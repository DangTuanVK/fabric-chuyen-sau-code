#!/bin/bash
# Chạy các kiểm thử xác nhận của sách trên mã Fabric v3.1.5 mà không sửa code-fabric/:
# mỗi tệp *_test.go ở đây được ghép vào đúng gói bằng `go test -overlay`.
# Dùng: source ../../../fabric-tools/env.sh && ./chay.sh
set -u
K=$(cd "$(dirname "$0")" && pwd)
: "${FABRIC_SRC:?source fabric-tools/env.sh truoc}"
OUT=$K/ket-qua; mkdir -p "$OUT"
declare -A GOI=(
  [cauthdsl_thutu_test.go]=common/cauthdsl
  [idemix_v30_test.go]=common/channelconfig
  [msp_admin_thuhoi_test.go]=msp
  [registrar_khoa_test.go]=orderer/common/multichannel
  [pull_btl_test.go]=gossip/privdata
)
TAM=${TMPDIR:-/tmp}/kiemchung; mkdir -p "$TAM"   # overlay và nhật ký đầy đủ (có đường dẫn máy) để ngoài kho
OV=$TAM/overlay.json
{ echo '{"Replace":{'; s=""; for f in "${!GOI[@]}"; do printf '%s"%s/%s/sach_%s":"%s/%s"' "$s" "$FABRIC_SRC" "${GOI[$f]}" "$f" "$K" "$f"; s=","$'\n'; done; echo '}}'; } > "$OV"
rc=0
for f in $(printf '%s\n' "${!GOI[@]}" | sort); do
  ten=${f%_test.go}
  ( cd "$FABRIC_SRC" && go test -overlay "$OV" -count=1 -v -run 'TestSach' "./${GOI[$f]}/" ) > "$TAM/$ten.log" 2>&1
  r=$?; [ $r -ne 0 ] && rc=1
  grep -E 'KETQUA|^(--- |FAIL|ok|PASS)' "$TAM/$ten.log" | sed -E 's/^ +[a-z0-9_]+_test\.go:[0-9]+: //; s/\t[0-9.]+s$//; s/ \([0-9.]+s\)//' > "$OUT/$ten.txt"
  echo "== $ten (exit $r)"; cat "$OUT/$ten.txt"
done
exit $rc
