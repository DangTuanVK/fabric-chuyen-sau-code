#!/bin/bash
# Chương 9: chạy các kiểm thử của sách trên mã Fabric v3.1.5 mà không sửa code-fabric/.
# Mỗi tệp *_test.go được ghép vào đúng gói bằng `go test -overlay`.
# Dùng: source ../../../fabric-tools/env.sh && ./chay.sh
set -u
K=$(cd "$(dirname "$0")" && pwd)
: "${FABRIC_SRC:?source fabric-tools/env.sh truoc}"
OUT=$K/ket-qua; mkdir -p "$OUT"
declare -A GOI=(
  [blockhash_test.go]=protoutil
  [statekey_test.go]=core/ledger/kvledger/txmgmt/statedb/stateleveldb
  [historykey_test.go]=core/ledger/kvledger/history
  [blockstream_test.go]=common/ledger/blkstorage
)
TAM=${TMPDIR:-/tmp}/ch09; mkdir -p "$TAM"   # overlay và nhật ký đầy đủ để ngoài kho
OV=$TAM/overlay.json
{ echo '{"Replace":{'; s=""; for f in "${!GOI[@]}"; do printf '%s"%s/%s/sach_%s":"%s/%s"' "$s" "$FABRIC_SRC" "${GOI[$f]}" "$f" "$K" "$f"; s=","$'\n'; done; echo '}}'; } > "$OV"
rc=0
: > "$OUT/ledger.txt"
for f in $(printf '%s\n' "${!GOI[@]}" | sort); do
  ten=${f%_test.go}
  ( cd "$FABRIC_SRC" && go test -overlay "$OV" -count=1 -v -run 'TestSach' "./${GOI[$f]}/" ) > "$TAM/$ten.log" 2>&1
  r=$?; [ $r -ne 0 ] && rc=1
  echo "== $ten (exit $r)" | tee -a "$OUT/ledger.txt"
  grep -E 'KETQUA|^(--- |FAIL|ok|PASS)' "$TAM/$ten.log" | sed -E 's/^ +[a-z0-9_]+_test\.go:[0-9]+: //; s/\t[0-9.]+s$//; s/ \([0-9.]+s\)//' | tee -a "$OUT/ledger.txt"
done
exit $rc
