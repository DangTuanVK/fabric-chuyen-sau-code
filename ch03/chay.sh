#!/bin/bash
# Chương 3: dựng mạng thử, đọc cấu hình kênh, thực hiện hai cập nhật cấu hình (đổi BatchSize,
# thêm Org4) kèm các lần gửi bị từ chối, và ghi ngăn xếp lời gọi tại authorizeUpdate.
# Dùng: source <fabric-tools>/env.sh && ./chay.sh      (kết quả ở ket-qua/)
set -u
: "${FABRIC_TOOLS:?source fabric-tools/env.sh truoc}"
K=$(cd "$(dirname "$0")" && pwd); O=$K/ket-qua; D=$FABRIC_TOOLS/ch03; W=$D/lam; KENH=kenh3
TAM=${TMPDIR:-/tmp}/ch03; mkdir -p "$TAM" "$O"
sach() { sed -E 's/\x1b\[[0-9;]*m//g'; }

# 0. Tệp chạy có lệnh in ngăn xếp tại authorizeUpdate (mã trong code-fabric/ không bị sửa:
#    bản có lệnh in chỉ được dùng lúc biên dịch, qua -overlay).
G=$FABRIC_SRC/common/configtx/update.go
sed -e '0,/^import (/s//import (\n\t"os"\n\t"runtime\/debug"/' \
    -e '/^func (vi \*ValidatorImpl) authorizeUpdate(/a\	if os.Getenv("SACH_VET") != "" {\n\t\tdebug.PrintStack()\n\t}' "$G" > "$TAM/update.go"
echo "{\"Replace\":{\"$G\":\"$TAM/update.go\"}}" > "$TAM/overlay.json"
P=github.com/hyperledger/fabric/common/metadata
for b in orderer peer; do
  [ -x "$FABRIC_TOOLS/bin/$b-vet" ] || ( cd "$FABRIC_SRC" && go build -overlay "$TAM/overlay.json" -buildvcs=false \
    -ldflags "-X $P.Version=v3.1.5-vet" -o "$FABRIC_TOOLS/bin/$b-vet" ./cmd/$b )
done

# 1. Mạng thử
"$K/mang3.sh" xoa; "$K/mang3.sh" tao
SACH_VET=1 ORDERER_BIN=orderer-vet PEER_BIN=peer-vet LOGSPEC='info:policies,cauthdsl=debug' "$K/mang3.sh" chay
sleep 6; mkdir -p "$W"; cd "$W"
export FABRIC_CFG_PATH=$D/config CORE_PEER_TLS_ENABLED=true
ORD="-o 127.0.0.1:17050 --tls --cafile $D/crypto-config/ordererOrganizations/example.com/orderers/orderer.example.com/tls/ca.crt"
la() {  # chọn định danh quản trị viên: la 1|2|3|4|Orderer
  if [ "$1" = Orderer ]; then
    export CORE_PEER_LOCALMSPID=OrdererMSP CORE_PEER_MSPCONFIGPATH=$D/crypto-config/ordererOrganizations/example.com/users/Admin@example.com/msp
  else
    export CORE_PEER_LOCALMSPID=Org$1MSP CORE_PEER_MSPCONFIGPATH=$D/crypto-config/peerOrganizations/org$1.example.com/users/Admin@org$1.example.com/msp
  fi; }
lay() {  # lấy cấu hình hiện hành về $1.json
  la 1; peer channel fetch config "$1.pb" -c $KENH $ORD >/dev/null 2>&1
  configtxlator proto_decode --input "$1.pb" --type common.Block --output "$1_block.json"
  jq '.data.data[0].payload.data.config' "$1_block.json" > "$1.json"; }
phongbi() {  # phongbi <cũ.json> <mới.json> <tên>: tính ConfigUpdate và bọc vào phong bì
  configtxlator proto_encode --input "$1" --type common.Config --output a.pb
  configtxlator proto_encode --input "$2" --type common.Config --output b.pb
  configtxlator compute_update --channel_id $KENH --original a.pb --updated b.pb --output "$3_update.pb"
  configtxlator proto_decode --input "$3_update.pb" --type common.ConfigUpdate --output "$3_update.json"
  echo '{"payload":{"header":{"channel_header":{"channel_id":"'$KENH'","type":2}},"data":{"config_update":'$(cat "$3_update.json")'}}}' > "$3_env.json"
  configtxlator proto_encode --input "$3_env.json" --type common.Envelope --output "$3_env.pb"; }
gui() {  # gui <định danh> <phong bì>: in dòng kết quả của peer channel update
  la "$1"; peer channel update -f "$2" -c $KENH $ORD 2>&1 | sach | grep -E 'Error:|Successfully submitted' \
    | sed -E 's/^[0-9-]+ [0-9:.]+ \+[0-9]+ [0-9a-f]+ INFO \[[^]]*\] [A-Za-z]+ -> //' | fold -s -w 110; }
khoi() {  # số khối, số khối cấu hình gần nhất, số giao dịch và loại giao dịch của khối mới nhất
  la 1; peer channel fetch newest moi.pb -c $KENH $ORD >/dev/null 2>&1
  configtxlator proto_decode --input moi.pb --type common.Block --output moi.json
  python3 - moi.json "$(stat -c %s moi.pb)" <<'PY'
import base64, json, sys
b = json.load(open(sys.argv[1]))
raw = base64.b64decode(b["metadata"]["metadata"][1] or "")   # Metadata{value: LastConfig{index}}
lc = raw[3] if len(raw) >= 4 else 0
h = b["data"]["data"][0]["payload"]["header"]["channel_header"]
ten = {1: "CONFIG", 2: "CONFIG_UPDATE", 3: "ENDORSER_TRANSACTION"}.get(h["type"], str(h["type"]))
print("khối mới nhất: số %s, %s byte, %d giao dịch loại %s, LAST_CONFIG = %d"
      % (b["header"].get("number", 0), sys.argv[2], len(b["data"]["data"]), ten, lc))
PY
}

# 2. Khối khởi đầu và cây cấu hình
lay c0
{ python3 "$K/cauhinh.py" dem c0.json; khoi
  echo "osnadmin channel list: $(curl -s 127.0.0.1:17443/participation/v1/channels/$KENH)"; } > "$O/khoi-dau.txt"
python3 "$K/cauhinh.py" cay c0.json > "$O/cay.txt"
python3 "$K/cauhinh.py" chinhsach c0.json > "$O/chinh-sach.txt"

# 3. Thực nghiệm 1: đổi BatchSize.max_message_count từ 10 thành 20
python3 "$K/cauhinh.py" batch c0.json 20 c0_moi.json
phongbi c0.json c0_moi.json tn1
n0=$(wc -l < "$D/log/orderer.log")
{ echo "TN1a. Quản trị viên Org1 gửi:";                gui 1 tn1_env.pb
  n1=$(wc -l < "$D/log/orderer.log")
  echo "TN1b. Quản trị viên OrdererOrg gửi:";          gui Orderer tn1_env.pb; sleep 4
  echo "TN1c. Quản trị viên OrdererOrg gửi lại cùng phong bì:"; gui Orderer tn1_env.pb
  lay c1; echo "Sau TN1:"; khoi
  python3 "$K/cauhinh.py" cay c1.json | grep -E 'sequence|Orderer/|BatchSize'; } > "$O/tn1.txt"
python3 "$K/cauhinh.py" delta tn1_update.json > "$O/tn1-delta.txt"
# nhật ký đánh giá chính sách của lần gửi bị từ chối (TN1a)
sed -n "$((n0+1)),${n1}p" "$D/log/orderer.log" | sach | grep -E '\[(policies|cauthdsl)\]' \
  | sed -E 's/^[0-9-]+ [0-9:.]+ \+[0-9]+ [0-9a-f]+ DEBU \[([a-z]+)\] /\1 /; s/0x[0-9a-f]+ //g' | cut -c1-150 > "$O/tn1-nhat-ky.txt"

# trích hai đoạn: chính sách Writers của Org1 (thỏa) và chính sách Admins của nhóm Orderer (không thỏa)
python3 - "$O/tn1-nhat-ky.txt" > "$O/tn1-nhat-ky-rut.txt" <<'PY'
import sys
L = open(sys.argv[1], encoding="utf8").read().split("\n")
for ten in ("/Channel/Application/Org1MSP/Writers", "/Channel/Orderer/Admins"):
    a = next(i for i, l in enumerate(L) if "== Evaluating" in l and l.rstrip().endswith(ten + " =="))
    b = next(i for i in range(a, len(L)) if "== Done Evaluating" in L[i] and L[i].rstrip().endswith(ten))
    print("\n".join(l for l in L[a:b + 1] if "it will trigger other" not in l))
    print()
PY

# 4. Thực nghiệm 2: thêm Org4 vào nhóm Application
FABRIC_CFG_PATH=$D configtxgen -printOrg Org4MSP > org4.json 2>/dev/null
python3 "$K/cauhinh.py" themorg c1.json org4.json Org4MSP c1_moi.json
phongbi c1.json c1_moi.json tn2
python3 "$K/cauhinh.py" delta tn2_update.json > "$O/tn2-delta.txt"
{ echo "TN2a. Chỉ quản trị viên Org1 ký và gửi:";       gui 1 tn2_env.pb
  cp tn2_env.pb tn2_ky.pb; la 2; peer channel signconfigtx -f tn2_ky.pb >/dev/null 2>&1
  echo "TN2b. Quản trị viên Org2 ký, quản trị viên Org1 ký và gửi:"; gui 1 tn2_ky.pb; sleep 4
  lay c2; echo "Sau TN2:"; khoi
  python3 "$K/cauhinh.py" cay c2.json | grep -E 'sequence|Application/|MSP/'
  la 1; export CORE_PEER_ADDRESS=127.0.0.1:17051 CORE_PEER_TLS_ROOTCERT_FILE=$D/crypto-config/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/ca.crt
  echo "peer0.org1: $(peer channel getinfo -c $KENH 2>/dev/null | grep -o '"height":[0-9]*')"; } > "$O/tn2.txt"

# 5. Ngăn xếp lời gọi tại authorizeUpdate, ở nút sắp thứ tự và ở peer
python3 - "$D/log/orderer.log" "$D/log/peer0.log" "$FABRIC_SRC" > "$O/lan-theo.txt" <<'PY'
import re, sys
src = sys.argv[3]
for path, ten in ((sys.argv[1], "Nút sắp thứ tự"), (sys.argv[2], "Peer")):
    L = open(path, errors="replace").read().split("\n")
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
                if loc.startswith("common/configtx/update.go:"):   # bù các dòng chèn thêm
                    a, b = loc.split(":"); loc = "%s:%d" % (a, int(b) - (4 if not fr else 2))
                fr.append((f, loc))
            i += 2
        key = tuple(fr)
        if key not in seen:
            seen.append(key)
    for n, st in enumerate(seen, 1):
        print("%s, đường thứ %d:" % (ten, n))
        for f, loc in st:
            print("  %-70s %s" % (f, loc))
PY
{ echo "phong bì cập nhật TN1: $(stat -c %s tn1_env.pb) byte; phong bì TN2 chưa ký: $(stat -c %s tn2_env.pb) byte, đã có chữ ký Org2: $(stat -c %s tn2_ky.pb) byte"
  echo "số chữ ký trong last_update của khối mới nhất: $(jq '.data.data[0].payload.data.last_update.payload.data.signatures | length' moi.json)"; } >> "$O/tn2.txt"
"$K/mang3.sh" dung

# 6. Kiểm thử về đánh giá chính sách, ghép vào mã Fabric bằng -overlay
cat > "$TAM/ov2.json" <<JSON
{"Replace":{
"$FABRIC_SRC/common/cauthdsl/sach_cauthdsl_ch03_test.go":"$K/cauthdsl_ch03_test.go",
"$FABRIC_SRC/common/policies/sach_implicitmeta_ch03_test.go":"$K/implicitmeta_ch03_test.go"}}
JSON
loc() { grep -E 'KETQUA' "$1" | sed -E 's/^ +[a-z0-9_]+_test\.go:[0-9]+: //; s/^KETQUA //'; }
( cd "$FABRIC_SRC" && go test -overlay "$TAM/ov2.json" -count=1 -v -run TestSachCh03 ./common/cauthdsl/ ) > "$TAM/cauthdsl.log" 2>&1; echo "cauthdsl: exit $?"
loc "$TAM/cauthdsl.log" > "$O/chinh-sach-chu-ky.txt"
( cd "$FABRIC_SRC" && go test -overlay "$TAM/ov2.json" -count=1 -v -run TestSachCh03 ./common/policies/ ) > "$TAM/policies.log" 2>&1; echo "policies: exit $?"
loc "$TAM/policies.log" > "$O/chinh-sach-gop.txt"
for f in chinh-sach-chu-ky chinh-sach-gop khoi-dau tn1 tn1-delta tn2-delta tn2 lan-theo; do echo "=== $f"; cut -c1-200 "$O/$f.txt"; done; echo "=== tn1-nhat-ky ($(wc -l < "$O/tn1-nhat-ky.txt") dòng)"; head -30 "$O/tn1-nhat-ky.txt"
