#!/bin/bash
# Chương 2: chạy mọi thực nghiệm của chương, ghi kết quả vào ket-qua/.
# Dùng: source <fabric-tools>/env.sh && ./chay.sh
set -u
: "${FABRIC_SRC:?source fabric-tools/env.sh truoc}"
K=$(cd "$(dirname "$0")" && pwd); O=$K/ket-qua; mkdir -p "$O"
TAM=${TMPDIR:-/tmp}/ch02; mkdir -p "$TAM"
PY=$(command -v python3.12 || command -v python3.11 || command -v python3.9 || echo python3)

# 1. ECDSA trên đường cong nhỏ (bậc 19)
"$PY" "$K/ecdsa_nho.py" > "$O/ecdsa-nho.txt"

# 2. Kiểm thử trên mã Fabric qua overlay. Tệp mspimplvalidate.go được thay bằng bản có thêm
#    lệnh in ngăn xếp tại validateCertAgainstChain khi đặt biến môi trường SACH_VET.
G=$FABRIC_SRC/msp/mspimplvalidate.go
sed -e '0,/^import (/s//import (\n\t"os"\n\t"runtime\/debug"/' \
    -e '/^func (msp \*bccspmsp) validateCertAgainstChain(/a\	if os.Getenv("SACH_VET") != "" {\n\t\tdebug.PrintStack()\n\t}' "$G" > "$TAM/mspimplvalidate.go"
cat > "$TAM/overlay.json" <<JSON
{"Replace":{
"$FABRIC_SRC/msp/sach_msp_ch02_test.go":"$K/msp_ch02_test.go",
"$FABRIC_SRC/msp/cache/sach_cache_ch02_test.go":"$K/cache_ch02_test.go",
"$G":"$TAM/mspimplvalidate.go"}}
JSON
loc() { grep -E 'KETQUA|^(--- |FAIL|ok|PASS)' "$1" | sed -E 's/^ +[a-z0-9_]+_test\.go:[0-9]+: //; s/^KETQUA //; s/\t[0-9.]+s$//; s/ \([0-9.]+s\)//'; }
rc=0
( cd "$FABRIC_SRC" && go test -overlay "$TAM/overlay.json" -count=1 -v -run 'TestSachCh02' ./msp/ ) > "$TAM/msp.log" 2>&1 || rc=1
for t in LowS Sanitize Han VaiTro ChaLaLa ThuHoi Ed25519; do
  awk -v T="TestSachCh02$t" '$0 ~ "^=== RUN +" T "$" {on=1; next} /^=== RUN/ {on=0} on' "$TAM/msp.log" > "$TAM/$t.log"
  loc "$TAM/$t.log" | grep -v '^--- \|^PASS\|^ok\|^FAIL' > "$O/$(echo $t | tr 'A-Z' 'a-z').txt"
done
( cd "$FABRIC_SRC" && go test -overlay "$TAM/overlay.json" -count=1 -v -run 'TestSachCh02SecondChance' ./msp/cache/ ) > "$TAM/cache.log" 2>&1 || rc=1
loc "$TAM/cache.log" | grep -v '^--- \|^PASS\|^ok' > "$O/second-chance.txt"
( cd "$FABRIC_SRC" && go test -overlay "$TAM/overlay.json" -count=1 -v -run 'TestSachCh02LanTheo' ./msp/cache/ ) > "$TAM/lantheo.log" 2>&1 || rc=1
# Ngăn xếp: giữ tên hàm và tệp:dòng tính từ gốc kho fabric, bỏ khung của runtime và testing.
awk '/^goroutine /{on=1; next} /^=== |^--- |^PASS|^ok/{on=0} on' "$TAM/lantheo.log" \
  | sed -E "s#^\t$FABRIC_SRC/##; s# \+0x[0-9a-f]+\$##; s#\(0x[0-9a-f, x?.{}]*\)#()#; s#github.com/hyperledger/fabric/##" \
  | paste - - | grep -v 'runtime/debug\|^testing\.\|^created by\|/go/src/' \
  | awk -F'\t' '{ split($2, a, ":"); if (a[1] == "msp/mspimplvalidate.go") { a[2] -= (NR == 1 ? 4 : 2) }  # bù các dòng chèn thêm
      printf "%-62s %s:%d\n", $1, a[1], a[2] }' > "$O/lan-theo.txt"
grep -E '^(--- |FAIL|ok)' "$TAM"/msp.log "$TAM"/cache.log "$TAM"/lantheo.log | sed "s#$TAM/##"

# 3. Thư mục MSP thật của peer trong mạng thử (cần đã chạy code/mangthu/mang.sh tao).
D=$FABRIC_TOOLS/mangthu/crypto-config/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/msp
if [ -d "$D" ]; then
  { ( cd "$D" && find . -type f | sort | sed -E 's#[0-9a-f]{64}_sk#<SKI>_sk#' ); echo; echo "config.yaml:"; cat "$D/config.yaml"; } > "$O/thu-muc-msp.txt"
  { echo "Chứng thư của peer (signcerts/):"
    openssl x509 -in "$D/signcerts/"*.pem -noout -text \
      | grep -E -A1 'Signature Algorithm|Issuer:|Subject:|Not Before|Not After|Public Key Algorithm|ASN1 OID|Key Usage|Basic Constraints|Authority Key Identifier' \
      | grep -vE '^--$|Validity|Subject Public Key Info|Public-Key|^ +pub:|X509v3 extensions|^ +[0-9a-f:]{20,}$|Not After :.*\n' | sed -E 's/^ +/  /' | awk '!seen[$0]++' | head -14
    echo "Chứng thư của CA (cacerts/):"
    openssl x509 -in "$D/cacerts/"*.pem -noout -text | grep -E -A1 'Subject:|Basic Constraints|Subject Key Identifier|X509v3 Key Usage' \
      | grep -vE '^--$|Subject Public Key Info' | sed -E 's/^ +/  /'; } > "$O/chung-thu-peer.txt"
fi
exit $rc
