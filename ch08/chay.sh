#!/bin/bash
# Chương 8: chạy bộ kiểm tra MVCC tầng hai của Fabric trên khối bốn giao dịch của
# Mục 5.12 và ba biến thể, mà không sửa code-fabric/. Tệp validator_ch08_test.go
# được ghép vào gói core/ledger/kvledger/txmgmt/validation bằng `go test -overlay`.
# Dùng: source ../../../fabric-tools/env.sh && ./chay.sh
set -u
K=$(cd "$(dirname "$0")" && pwd)
: "${FABRIC_SRC:?source fabric-tools/env.sh truoc}"
OUT=$K/ket-qua; mkdir -p "$OUT"
GOI=core/ledger/kvledger/txmgmt/validation
TAM=${TMPDIR:-/tmp}/ch08; mkdir -p "$TAM"   # overlay và nhật ký đầy đủ (có đường dẫn máy) để ngoài kho
OV=$TAM/overlay.json
printf '{"Replace":{"%s/%s/sach_ch08_test.go":"%s/validator_ch08_test.go"}}\n' \
  "$FABRIC_SRC" "$GOI" "$K" > "$OV"
( cd "$FABRIC_SRC" && go test -overlay "$OV" -count=1 -v -run 'TestSach' "./$GOI/" ) > "$TAM/ch08.log" 2>&1
rc=$?
grep -E 'KETQUA|^(--- |FAIL|ok|PASS)' "$TAM/ch08.log" \
  | sed -E 's/^ +[a-z0-9_]+\.go:[0-9]+: //; s/\t[0-9.]+s$//; s/ \([0-9.]+s\)//' > "$OUT/mvcc.txt"
echo "== ch08 (exit $rc)"; cat "$OUT/mvcc.txt"
exit $rc
