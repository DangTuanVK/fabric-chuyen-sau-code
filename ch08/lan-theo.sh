#!/bin/bash
# Chương 8, thực hành "lần theo": in ngăn xếp lời gọi tại validateKVRead khi chạy
# khối bốn giao dịch của Mục 5.12, để thấy chuỗi gọi của tầng kiểm tra MVCC.
# Patch debug.PrintStack vào validateKVRead bằng -overlay (chỉ in khi SACH_VET đặt);
# không sửa code-fabric/. Dùng: source ../../../fabric-tools/env.sh && ./lan-theo.sh
set -u
K=$(cd "$(dirname "$0")" && pwd)
: "${FABRIC_SRC:?source fabric-tools/env.sh truoc}"
OUT=$K/ket-qua; mkdir -p "$OUT"
GOI=core/ledger/kvledger/txmgmt/validation
V=$FABRIC_SRC/$GOI/validator.go
TAM=${TMPDIR:-/tmp}/ch08lt; mkdir -p "$TAM"
IN='\tif _, e := os.Stat(os.Getenv("SACH_VET")); e == nil { debug.PrintStack(); os.Setenv("SACH_VET", "") }'
sed -e '0,/^import (/s//import (\n\t"os"\n\t"runtime\/debug"/' \
    -e '/^func (v \*validator) validateKVRead(/a\'"$IN" "$V" > "$TAM/validator.go"
VET=$TAM/vet; : > "$VET"
cat > "$TAM/overlay.json" <<EOF
{"Replace":{"$V":"$TAM/validator.go","$FABRIC_SRC/$GOI/sach_ch08_test.go":"$K/validator_ch08_test.go"}}
EOF
( cd "$FABRIC_SRC" && SACH_VET=$VET go test -overlay "$TAM/overlay.json" -count=1 -v \
    -run 'TestSachKhoiBonGiaoDich' "./$GOI/" ) > "$TAM/lt.log" 2>&1
# Lọc ngăn xếp: ghép mỗi cặp (dòng hàm, dòng tệp:dòng) của gói validation thành một
# dòng "hàm<TAB>tệp:dòng"; bỏ địa chỉ và rút gọn đường dẫn module về dạng tệp gói.
sed -E 's/\x1b\[[0-9;]*m//g' "$TAM/lt.log" \
  | awk '
      /validation\.\(\*validator\)\.|validation\.chayKhoi|validation\.TestSach/ {
        fn=$0; sub(/^.*validation\./, "", fn); sub(/^\(\*validator\)\./, "", fn);
        sub(/\(.*/, "", fn); getline loc;
        sub(/^[[:space:]]+/, "", loc); sub(/ \+0x.*/, "", loc);
        sub(/.*\/validation\//, "", loc); printf "%s\t%s\n", fn, loc }
    ' > "$OUT/lan-theo.txt"
# Nhật ký thật: các dòng cảnh báo của bộ kiểm tra khi loại giao dịch.
sed -E 's/\x1b\[[0-9;]*m//g' "$TAM/lt.log" \
  | grep -oE 'Block \[[0-9]+\] Transaction index \[[0-9]+\] TxId \[[^]]*\] marked as invalid by state validator\. Reason code \[[^]]*\]' \
  > "$OUT/nhat-ky.txt"
echo "== ngăn xếp tại validateKVRead =="; cat "$OUT/lan-theo.txt"
echo "== nhật ký cảnh báo =="; cat "$OUT/nhat-ky.txt"
