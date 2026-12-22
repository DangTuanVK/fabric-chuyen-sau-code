#!/bin/bash
# Chương 4: triển khai chaincode dạng dịch vụ qua đủ vòng đời, kèm các lần bị từ chối; thử khóa ghép,
# truy vấn theo khoảng, mã trả về, thời hạn thực thi, nâng cấp định nghĩa; ghi ngăn xếp lời gọi.
# Dùng: source <fabric-tools>/env.sh && ./chay.sh      (kết quả ở ket-qua/)
set -u
: "${FABRIC_TOOLS:?source fabric-tools/env.sh truoc}"
K=$(cd "$(dirname "$0")" && pwd); O=$K/ket-qua; D=$FABRIC_TOOLS/ch04; W=$D/lam; KENH=kenh4; CC=sotaisan
TAM=${TMPDIR:-/tmp}/ch04; mkdir -p "$TAM" "$O"
export FABRIC_LOGGING_SPEC=info:grpc=error
s0() { sed -E 's/\x1b\[[0-9;]*m//g; s/^[0-9-]+ [0-9:.]+ \+[0-9]+ [0-9a-f]+ [A-Z]+ \[[^]]*\] [A-Za-z0-9]+ -> //; s/txid \[[0-9a-f]{56}/txid [.../; s/([a-z_0-9]+:)[0-9a-f]{56}/\1.../g; s/transaction [0-9a-f]{56}/transaction .../; s/ID: [0-9a-f]{56}/ID: .../' | grep -v 'InitCmdFactory'; }
s() { s0 | fold -s -w 118; }

# 0. Tệp chạy: chaincode (biên dịch trong module fabric để dùng shim có sẵn trong vendor/) và
#    peer có lệnh in ngăn xếp tại Handler.Execute. Mã trong code-fabric/ không bị sửa (-overlay).
G=$FABRIC_SRC/core/chaincode/handler.go
sed -e '0,/^import (/s//import (\n\t"os"\n\t"runtime\/debug"/' \
    -e '/^func (h \*Handler) Execute(/a\	if os.Getenv("SACH_VET") != "" \&\& txParams.ChannelID != "" \&\& msg.Type == pb.ChaincodeMessage_TRANSACTION {\n\t\tdebug.PrintStack()\n\t}' "$G" > "$TAM/handler.go"
echo "{\"Replace\":{\"$G\":\"$TAM/handler.go\",\"$FABRIC_SRC/sachcc/main.go\":\"$K/chaincode/main.go\"}}" > "$TAM/overlay.json"
( cd "$FABRIC_SRC" && go build -overlay "$TAM/overlay.json" -o "$FABRIC_TOOLS/bin/sachcc" ./sachcc ) || exit 1
[ -x "$FABRIC_TOOLS/bin/peer-vet4" ] || ( cd "$FABRIC_SRC" && go build -overlay "$TAM/overlay.json" -buildvcs=false \
    -ldflags "-X github.com/hyperledger/fabric/common/metadata.Version=v3.1.5-vet" -o "$FABRIC_TOOLS/bin/peer-vet4" ./cmd/peer ) || exit 1

# 1. Mạng thử: hai peer, mức nhật ký debug cho thành phần chaincode, thời hạn thực thi 5 giây
"$K/mang4.sh" xoa; "$K/mang4.sh" tao
SACH_VET=1 PEER_BIN=peer-vet4 LOGSPEC_PEER='info:chaincode=debug' EXECUTETIMEOUT=5s "$K/mang4.sh" chay
sleep 5; mkdir -p "$W"; cd "$W"
ORD="-o 127.0.0.1:17050 --tls --cafile $D/crypto-config/ordererOrganizations/example.com/orderers/orderer.example.com/tls/ca.crt"
tls() { echo "$D/crypto-config/peerOrganizations/org$1.example.com/peers/peer0.org$1.example.com/tls/ca.crt"; }
P1="--peerAddresses 127.0.0.1:17051 --tlsRootCertFiles $(tls 1)"; P2="--peerAddresses 127.0.0.1:17061 --tlsRootCertFiles $(tls 2)"
la() { export FABRIC_CFG_PATH=$D/config CORE_PEER_TLS_ENABLED=true CORE_PEER_LOCALMSPID=Org$1MSP CORE_PEER_ADDRESS=127.0.0.1:$((17041 + 10 * $1)) \
         CORE_PEER_TLS_ROOTCERT_FILE=$(tls $1) CORE_PEER_MSPCONFIGPATH=$D/crypto-config/peerOrganizations/org$1.example.com/users/Admin@org$1.example.com/msp; }
lc() { peer lifecycle chaincode "$@" 2>&1 | s; }
goi_ham() {  # goi_ham <đích chứng thực> <đối số JSON>: gửi giao dịch và chờ kết quả cam kết
  peer chaincode invoke $ORD -C $KENH -n $CC $1 --waitForEvent --waitForEventTimeout 20s -c "$2" 2>&1 | s | sed -E 's/txid \[[0-9a-f]{56}/txid [.../'; }
hoi() { peer chaincode query -C $KENH -n $CC -c "$1" 2>&1 | s; }

# 2. Đóng gói: mỗi tổ chức một gói, khác nhau ở nhãn và địa chỉ của tiến trình chaincode
goi() { rm -rf g$1; mkdir g$1
  echo "{\"address\":\"127.0.0.1:$2\",\"dial_timeout\":\"10s\",\"tls_required\":false}" > g$1/connection.json
  echo "{\"type\":\"ccaas\",\"label\":\"${CC}_org$1\"}" > g$1/metadata.json
  ( cd g$1 && tar czf code.tar.gz connection.json && tar czf ../${CC}_org$1.tar.gz metadata.json code.tar.gz ); }
goi 1 19001; goi 2 19002; la 1
ID1=$(peer lifecycle chaincode calculatepackageid ${CC}_org1.tar.gz); ID2=$(peer lifecycle chaincode calculatepackageid ${CC}_org2.tar.gz)
{ echo "\$ tar tzf ${CC}_org1.tar.gz"; tar tzf ${CC}_org1.tar.gz
  echo "\$ cat metadata.json"; cat g1/metadata.json
  echo "\$ tar xzOf code.tar.gz connection.json"; cat g1/connection.json
  echo "\$ peer lifecycle chaincode calculatepackageid ${CC}_org1.tar.gz"; echo "$ID1"
  echo "\$ sha256sum ${CC}_org1.tar.gz"; sha256sum ${CC}_org1.tar.gz | cut -d' ' -f1
  echo "\$ peer lifecycle chaincode calculatepackageid ${CC}_org2.tar.gz"; echo "$ID2"
  echo "kích thước: $(stat -c %s ${CC}_org1.tar.gz) byte"; } > "$O/goi.txt"

# 3. Cài: không qua nút sắp thứ tự; peer chạy detect, build, release của builder ngoài
{ la 1; echo "Org1\$ peer lifecycle chaincode install ${CC}_org1.tar.gz"; lc install ${CC}_org1.tar.gz | grep -v 'payload:'
  la 2; echo "Org2\$ peer lifecycle chaincode install ${CC}_org2.tar.gz"; lc install ${CC}_org2.tar.gz | grep -v 'payload:'
  la 1; echo "Org1\$ peer lifecycle chaincode install ${CC}_org1.tar.gz   (lần hai)"; lc install ${CC}_org1.tar.gz
  echo "Tệp trên đĩa của peer Org1:"; ( cd "$D/data/peer1" && find lifecycle externalbuilder -type f | sort | sed -E 's/[0-9a-f]{56}([.-])/...\1/g; s/^/  /' )
  echo "chiều cao sổ cái sau khi cài: $(peer channel getinfo -c $KENH 2>/dev/null | grep -o '"height":[0-9]*')"; } > "$O/cai.txt"

# tiến trình chaincode: mỗi tổ chức một tiến trình, nhận package ID của gói mà peer tổ chức đó đã cài
CHAINCODE_ID=$ID1 CHAINCODE_SERVER_ADDRESS=127.0.0.1:19001 nohup sachcc > "$D/log/cc1.log" 2>&1 & echo $! > "$D/cc1.pid"
CHAINCODE_ID=$ID2 CHAINCODE_SERVER_ADDRESS=127.0.0.1:19002 nohup sachcc > "$D/log/cc2.log" 2>&1 & echo $! > "$D/cc2.pid"
sleep 1

# 4. Phê duyệt và cam kết định nghĩa, kèm các lần bị từ chối
DN="-C $KENH -n $CC -v 1.0"
{ la 1; echo "Org1\$ approveformyorg --sequence 1 --package-id <gói của Org1>"; lc approveformyorg $ORD $DN --sequence 1 --package-id "$ID1"
  echo "Org1\$ checkcommitreadiness --sequence 1"; lc checkcommitreadiness $DN --sequence 1 --output json | tr -d '\n\t' | sed 's/$/\n/'
  echo "Org1\$ commit --sequence 1   (Org2 chưa phê duyệt)"; lc commit $ORD $DN --sequence 1 $P1 $P2
  la 2; echo "Org2\$ approveformyorg --sequence 3"; lc approveformyorg $ORD $DN --sequence 3 --package-id "$ID2"
  echo "Org2\$ approveformyorg --sequence 1 --package-id <gói của Org2>"; lc approveformyorg $ORD $DN --sequence 1 --package-id "$ID2"
  echo "Org2\$ approveformyorg --sequence 1   (lặp lại, không đổi gì)"; lc approveformyorg $ORD $DN --sequence 1 --package-id "$ID2"
  la 1; echo "Org1\$ commit --sequence 1"; lc commit $ORD $DN --sequence 1 $P1 $P2
  echo "Org1\$ querycommitted"; lc querycommitted -C $KENH -n $CC
  echo "Org1\$ commit --sequence 1   (lần hai)"; lc commit $ORD $DN --sequence 1 $P1 $P2
  echo "chiều cao sổ cái: $(peer channel getinfo -c $KENH 2>/dev/null | grep -o '"height":[0-9]*')"; } 2>&1 | sed -E 's/txid \[[0-9a-f]{56}/txid [.../' > "$O/vong-doi.txt"
sleep 3

# 5. Gọi hàm: đọc, ghi, khóa ghép, truy vấn theo khoảng
{ la 1
  echo "set a 1:";                         goi_ham "$P1 $P2" '{"Args":["set","a","1"]}' | grep -v 'committed with status'
  echo "get a: $(hoi '{"Args":["get","a"]}')"
  echo "ghidoc a 2: $(hoi '{"Args":["ghidoc","a","2"]}')"
  echo "thongtin: $(hoi '{"Args":["thongtin"]}' | sed -E 's/txid=[0-9a-f]{56}/txid=.../')"
  for x in "blue a1 5" "blue a2 7" "red a3 9"; do set -- $x
    echo "setghep asset $1 $2 $3 -> khóa (hex): $(peer chaincode invoke $ORD -C $KENH -n $CC $P1 $P2 --waitForEvent -c "{\"Args\":[\"setghep\",\"asset\",\"$1\",\"$2\",\"$3\"]}" 2>&1 | s | grep -o 'payload:.*' )"; done
  echo "tiento asset blue: $(hoi '{"Args":["tiento","asset","blue"]}')"
  echo "tiento asset blu:  $(hoi '{"Args":["tiento","asset","blu"]}')"
  echo "tiento asset:      $(hoi '{"Args":["tiento","asset"]}')"
  echo "khoang \"\" \"\":      $(hoi '{"Args":["khoang","",""]}')"
  goi_ham "$P1 $P2" '{"Args":["dien","250"]}' >/dev/null
  n0=$(grep -c 'handling QUERY_STATE_NEXT' "$D/log/peer1.log"); r0=$(grep -c 'handling GET_STATE_BY_RANGE' "$D/log/peer1.log")
  echo "sau dien 250, khoang \"\" \"\":  $(hoi '{"Args":["khoang","",""]}')"
  echo "thông điệp peer Org1 nhận cho truy vấn này: GET_STATE_BY_RANGE $(( $(grep -c 'handling GET_STATE_BY_RANGE' "$D/log/peer1.log") - r0 )), QUERY_STATE_NEXT $(( $(grep -c 'handling QUERY_STATE_NEXT' "$D/log/peer1.log") - n0 ))"
} > "$O/goi-ham.txt"

# 6. Mã trả về và sự kiện
{ la 1
  for m in 200 300 399 400 499 500; do echo "trangthai $m:"; peer chaincode invoke $ORD -C $KENH -n $CC $P1 $P2 --waitForEvent -c "{\"Args\":[\"trangthai\",\"$m\"]}" 2>&1 | s | grep -v 'committed with status' | sed 's/^/  /'; done
} > "$O/trang-thai.txt"

# 7. Thời hạn thực thi (5 giây): chaincode ngủ 8 giây
{ la 1; echo "ngu 8 (thời hạn thực thi 5s):"; t0=$(date +%s); goi_ham "$P1" '{"Args":["ngu","8"]}' | sed 's/^/  /'; echo "  lệnh trả về sau $(( $(date +%s) - t0 )) giây"
  sleep 5; echo "nhật ký của tiến trình chaincode sau đó:"; grep 'ngu 8s' "$D/log/cc1.log" | sed 's/^/  /' | fold -s -w 118; } > "$O/thoi-han.txt"

# 8. Chính sách chứng thực: thiếu chứng thực, sau đó cam kết định nghĩa mới (sequence 2) với chính sách khác
{ la 1
  echo "set b 1, chỉ peer của Org1 chứng thực (chính sách mặc định: đa số tổ chức):"; goi_ham "$P1" '{"Args":["set","b","1"]}' | sed 's/^/  /'
  echo "get b: [$(hoi '{"Args":["get","b"]}')]"
  CS="--signature-policy OR('Org1MSP.peer')"
  echo "Org1\$ approveformyorg --sequence 2 --signature-policy \"OR('Org1MSP.peer')\""; lc approveformyorg $ORD $DN --sequence 2 --package-id "$ID1" $CS
  la 2; echo "Org2\$ approveformyorg --sequence 2 (cùng chính sách)"; lc approveformyorg $ORD $DN --sequence 2 --package-id "$ID2" $CS
  la 1; echo "Org1\$ commit --sequence 2"; lc commit $ORD $DN --sequence 2 $CS $P1 $P2
  echo "Org1\$ querycommitted"; peer lifecycle chaincode querycommitted -C $KENH -n $CC 2>&1 | s0 | tail -1 | fold -s -w 118
  sleep 3
  echo "set b 1, chỉ peer của Org1 chứng thực (chính sách mới):"; goi_ham "$P1" '{"Args":["set","b","1"]}' | sed 's/^/  /'
  echo "get b: [$(hoi '{"Args":["get","b"]}')]"
  echo "số lần tiến trình chaincode của Org1 được khởi động: $(grep -c 'lắng nghe' "$D/log/cc1.log")"
} 2>&1 | sed -E 's/txid \[[0-9a-f]{56}/txid [.../' > "$O/nang-cap.txt"

# 9. Bắt tay: nhật ký của peer Org1 từ lúc khối chứa giao dịch cam kết định nghĩa được ghi tới lúc chaincode sẵn sàng
sed -E 's/\x1b\[[0-9;]*m//g' "$D/log/peer1.log" | awk '/Updating cached definition for chaincode/{on=1} on' \
  | grep -E '\[lifecycle\] update|\[chaincode\] (handleMessage|HandleRegister|Register|sendReady|Launch)|Committed block' | head -11 \
  | sed -E 's/^[0-9-]+ ([0-9:.]+) \+[0-9]+ [0-9a-f]+ ([A-Z]+) \[([^]]*)\] /\1 \3 /; s/[0-9a-f]{56}/.../g; s/ in [0-9]+ms.*//' | cut -c1-150 > "$O/bat-tay.txt"

# 10. Ngăn xếp lời gọi: phía chaincode (hàm nganxep trả về ngăn xếp của chính tiến trình) và phía peer
{ echo "Phía chaincode:"; la 1; peer chaincode query -C $KENH -n $CC -c '{"Args":["nganxep"]}' 2>&1 | s0 | grep -v '^goroutine\|^$' | paste - - \
    | sed -E "s#\t\s*#\t#; s#$FABRIC_SRC/##; s# \+0x[0-9a-f]+##; s#\([^()]*\)\t#\t#; s#github.com/hyperledger/fabric-chaincode-go/v2/##; s#vendor/github.com/hyperledger/fabric-chaincode-go/v2/#(shim) #; s# in goroutine [0-9]+##" \
    | grep -v 'runtime/debug' | awk -F'\t' '{printf "  %-52s %s\n", $1, $2}'
  python3 - "$D/log/peer1.log" "$FABRIC_SRC" <<'PY'
import re, sys
src = sys.argv[2]
L = open(sys.argv[1], errors="replace").read().split("\n")
seen, i = [], 0
while i < len(L):
    if not L[i].startswith("goroutine "):
        i += 1
        continue
    fr, i = [], i + 1
    while i + 1 < len(L) and L[i].strip() and not L[i].startswith("\x1b"):
        f, loc = L[i], L[i + 1].strip()
        f = (f[:f.rindex("(")] if f.endswith(")") else f).replace("github.com/hyperledger/fabric/", "")
        loc = re.sub(r" \+0x[0-9a-f]+$", "", loc).replace(src + "/", "")
        if "runtime/debug" not in f and "/go/src/" not in loc and "vendor/" not in loc and not f.startswith("created by") and "Interceptor" not in f:
            if loc.startswith("core/chaincode/handler.go:"):
                a, b = loc.split(":"); loc = "%s:%d" % (a, int(b) - (4 if not fr else 2))
            fr.append((f, loc))
        i += 2
    if tuple(fr) not in seen:
        seen.append(tuple(fr))
for n, st in enumerate(seen, 1):
    print("Phía peer, đường thứ %d:" % n)
    for f, loc in st:
        print("  %-64s %s" % (f, loc))
PY
} > "$O/lan-theo.txt"
"$K/mang4.sh" dung
for f in goi cai vong-doi goi-ham trang-thai thoi-han nang-cap bat-tay lan-theo; do echo "=== $f"; cut -c1-200 "$O/$f.txt"; done
