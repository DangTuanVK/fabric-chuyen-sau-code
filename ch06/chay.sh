#!/bin/bash
# Chương 6: cụm sắp thứ tự Raft ba nút. Cắt khối, chuyển tiếp tới lãnh đạo, chữ ký khối, đổi lãnh đạo,
# giao dịch mất sau SUCCESS, mất quorum, snapshot, thêm và bớt nút. Không cần peer hay chaincode.
# Dùng: source <fabric-tools>/env.sh && ./chay.sh      (kết quả ở ket-qua/; khoảng 6 phút)
set -u
: "${FABRIC_TOOLS:?source fabric-tools/env.sh truoc}"
K=$(cd "$(dirname "$0")" && pwd); O=$K/ket-qua; D=$FABRIC_TOOLS/ch06; W=$D/lam; KENH=kenh6
TAM=${TMPDIR:-/tmp}/ch06; mkdir -p "$TAM" "$O"
export FABRIC_LOGGING_SPEC=error
sach() { sed -E 's/\x1b\[[0-9;]*m//g'; }
nk() { sach | sed -E 's/^[0-9-]+ ([0-9:.]+) \+[0-9]+ [0-9a-f]+ ([A-Z]+) \[[^]]*\] ([A-Za-z0-9.]+) -> /\1 \3: /' | fold -s -w 118; }   # rút gọn dòng nhật ký

# 0. Tệp chạy: công cụ sachord và orderer có lệnh in ngăn xếp ở bộ cắt khối và ở chỗ ghi khối.
#    (hàm Ordered của bộ cắt khối và hàm writeBlock của etcdraft). Lệnh in chỉ chạy khi tệp có tên trong biến SACH_VET tồn tại. Mã trong code-fabric/ không bị sửa (-overlay).
G1=$FABRIC_SRC/orderer/common/blockcutter/blockcutter.go
G2=$FABRIC_SRC/orderer/consensus/etcdraft/chain.go
IN='\tif _, e := os.Stat(os.Getenv("SACH_VET")); e == nil {\n\t\tdebug.PrintStack()\n\t}'
sed -e '0,/^import (/s//import (\n\t"os"\n\t"runtime\/debug"/' -e "/^func (r \*receiver) Ordered(/a\\$IN" "$G1" > "$TAM/blockcutter.go"
sed -e '0,/^import (/s//import (\n\t"os"\n\t"runtime\/debug"/' -e "/^func (c \*Chain) writeBlock(/a\\$IN" "$G2" > "$TAM/chain.go"
echo "{\"Replace\":{\"$G1\":\"$TAM/blockcutter.go\",\"$G2\":\"$TAM/chain.go\",\"$FABRIC_SRC/sachord/main.go\":\"$K/congcu/main.go\"}}" > "$TAM/overlay.json"
( cd "$FABRIC_SRC" && go build -overlay "$TAM/overlay.json" -o "$FABRIC_TOOLS/bin/sachord" ./sachord ) || exit 1
[ -x "$FABRIC_TOOLS/bin/orderer-vet6" ] || ( cd "$FABRIC_SRC" && go build -overlay "$TAM/overlay.json" -buildvcs=false \
    -ldflags "-X github.com/hyperledger/fabric/common/metadata.Version=v3.1.5-vet" -o "$FABRIC_TOOLS/bin/orderer-vet6" ./cmd/orderer ) || exit 1

# 0b. Hai phần không cần mạng: mô phỏng Raft cho ví dụ ba nút, và bộ cắt khối thật của Fabric trên ví dụ tính tay
python3 "$K/raft_nho.py" > "$O/raft-nho.txt"
echo "{\"Replace\":{\"$FABRIC_SRC/orderer/common/blockcutter/sach_blockcutter_ch06_test.go\":\"$K/blockcutter_ch06_test.go\"}}" > "$TAM/ov-test.json"
( cd "$FABRIC_SRC" && go test -overlay "$TAM/ov-test.json" -count=1 -v -run TestSachCatKhoi ./orderer/common/blockcutter/ ) 2>&1 \
  | grep KETQUA | sed -E 's/^ +[a-z0-9_]+_test\.go:[0-9]+: KETQUA //' > "$O/cat-khoi-vi-du.txt"

# 1. Cụm ba nút
VET=$D/vet
export SACH_VET=$VET ORDERER_BIN=orderer-vet6
"$K/mang6.sh" xoa; "$K/mang6.sh" tao; "$K/mang6.sh" chay 1 2 3; sleep 3
for i in 1 2 3; do "$K/mang6.sh" thamgia $i > /dev/null; done
mkdir -p "$W"; cd "$W"
CA=$D/crypto-config/ordererOrganizations/example.com/orderers/orderer1.example.com/tls/ca.crt
cong() { echo $((17100 + 10 * $1)); }
export SACH_MSPID=Org1MSP SACH_MSPDIR=$D/crypto-config/peerOrganizations/org1.example.com/users/User1@org1.example.com/msp
g() { local i=$1; shift; sachord gui -ord 127.0.0.1:$(cong $i) -ca "$CA" -kenh $KENH "$@" 2>&1; }      # g <nút> [tùy chọn]
k() { local i=$1; shift; sachord khoi -ord 127.0.0.1:$(cong $i) -ca "$CA" -kenh $KENH "$@" 2>&1; }     # k <nút> [tùy chọn]
so() { curl -s 127.0.0.1:$(( $(cong $1) + 5 ))/metrics; }                                               # số đo Prometheus của một nút
ld() { for i in 1 2 3 4; do so $i | grep -q "^consensus_etcdraft_is_leader{channel=\"$KENH\"} 1" && echo $i; done | head -1; }
cho_ld() { local t=0; while [ -z "$(ld)" ] && [ $t -lt 300 ]; do sleep 0.1; t=$((t + 1)); done; ld; }   # chờ tới khi có lãnh đạo
khac() { for i in 1 2 3; do [ $i != "$1" ] && echo $i; done | head -1; }                               # một nút khác nút đã cho
nkmax() { grep -h 'became leader at term' "$D"/log/o*.log | sach | grep -o 'term [0-9]*' | cut -d' ' -f2 | sort -n | tail -1; }   # nhiệm kỳ lớn nhất đã có lãnh đạo
cao() { k $1 -tu -1 -den -1 -kieu gon | grep -o 'khối [0-9]*' | cut -d' ' -f2; }
t0() { export SACH_T0=$(date +%s%3N); }
L=$(cho_ld)

# 2. Khởi động: nút được chọn khởi xướng bầu cử, và lãnh đạo đầu tiên
{ python3 - $KENH <<'PY'
import hashlib, sys
h = hashlib.sha256(sys.argv[1].encode()).digest()[24:]
n, s = 0, 0
for b in h:                       # varint: 7 bit mỗi byte, byte cuối có bit cao bằng 0
    n |= (b & 0x7F) << s; s += 7
    if b < 0x80: break
print(f"SHA-256('{sys.argv[1]}')[24:] = {h.hex()}, varint = {n}, {n} mod 3 + 1 = {n % 3 + 1}")
PY
  for i in 1 2 3; do grep -hE 'picked to start campaign|became leader|Raft leader changed|Start accepting requests' "$D/log/o$i.log" | nk | sed "s/^/nút $i: /"; done
} > "$O/khoi-dong.txt"

# 3. Cắt khối. Tham số của kênh: 10 thông điệp, PreferredMaxBytes 20 KB, AbsoluteMaxBytes 100 KB, BatchTimeout 2 giây.
F=$(khac $L)
xem() { k $F -tu -2 -coi ${1}s -kieu gon > "$TAM/xem.txt" & XEM=$!; sleep 0.4; }      # bắt đầu theo dõi khối mới trên một nút không phải lãnh đạo
het() { wait $XEM; sort -n -k1.4,1.9 "$TAM/xem.txt" "$TAM/gui.txt" 2>/dev/null; }
{ echo "a) 25 thông điệp nhỏ gửi liền nhau:"
  t0; xem 4; g $L -n 25 -kt 100 -nhan a > "$TAM/gui.txt"; het
  echo "b) 3 thông điệp nhỏ:"
  t0; xem 4; g $L -n 3 -kt 100 -nhan b > "$TAM/gui.txt"; het
  echo "c) 5 thông điệp 6.000 byte (PreferredMaxBytes = 20.480):"
  t0; xem 4; g $L -n 5 -kt 6000 -nhan c > "$TAM/gui.txt"; het
  echo "d) 2 thông điệp nhỏ, sau đó 1 thông điệp 30.000 byte:"
  t0; xem 4; { g $L -n 2 -kt 100 -nhan d; g $L -n 1 -kt 30000 -nhan D; } > "$TAM/gui.txt"; het
  echo "e) 2 thông điệp 6.000 byte, nghỉ 1,5 giây, thêm 2 thông điệp 6.000 byte:"
  t0; xem 6; { g $L -n 2 -kt 6000 -nhan e; sleep 1.5; g $L -n 2 -kt 6000 -nhan E; } > "$TAM/gui.txt"; het
} > "$O/cat-khoi.txt"
unset SACH_T0

# 4. Mã trạng thái của Broadcast và Deliver
{ echo "thông điệp 120.000 byte (AbsoluteMaxBytes = 102.400):"; g $L -n 1 -kt 120000 | tail -n +2
  echo "kênh không tồn tại, Broadcast:"; sachord gui -ord 127.0.0.1:$(cong $L) -ca "$CA" -kenh kenhkhac -n 1 2>&1 | tail -n +2
  echo "kênh không tồn tại, Deliver:"; sachord khoi -ord 127.0.0.1:$(cong $L) -ca "$CA" -kenh kenhkhac 2>&1
  echo "người gửi là một peer (không thỏa Writers), Broadcast:"
  SACH_MSPDIR=$D/crypto-config/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/msp g $L -n 1 | tail -n +2
  echo "2 thông điệp 120.000 byte trên cùng một luồng:"; g $L -n 2 -kt 120000 | tail -n +2
  echo "Deliver với khối đầu lớn hơn chiều cao:"; k $L -tu 9999 -den 9999
} | fold -s -w 118 > "$O/ma-trang-thai.txt"
sleep 3

# 5. Gửi tới một nút không phải lãnh đạo
{ echo "lãnh đạo là nút $L; gửi 12 thông điệp tới nút $F:"; H=$(cao $L); g $F -n 12 -kt 100 -nhan f; sleep 3
  k $L -tu $((H + 1)) -kieu gon | sed -E 's/^  \+ *[0-9]+ ms/ /'
} > "$O/chuyen-tiep.txt"

# 6. Cùng một khối đọc từ ba nút: đầu khối giống nhau, chữ ký khác nhau
{ for i in 1 2 3; do echo "đọc khối 1 từ nút $i:"; k $i -tu 1 -den 1 | grep -v 'Deliver kết thúc'; done; } > "$O/chu-ky.txt"

# 7. Số đo của nút lãnh đạo
so $L | grep -E '^consensus_etcdraft_(is_leader|active_nodes|cluster_size|committed_block_number|leader_changes|proposal_failures|snapshot_block_number)' > "$O/so-do.txt"

# 8. Ngăn xếp lời gọi tại bộ cắt khối và tại chỗ ghi khối (trên nút lãnh đạo)
n0=$(wc -l < "$D/log/o$L.log"); touch "$VET"; g $L -n 1 -nhan vet > /dev/null; sleep 3; rm -f "$VET"
tail -n +$((n0 + 1)) "$D/log/o$L.log" > "$TAM/vet.log"
python3 "$K/../ch05/nganxep.py" "$TAM/vet.log" "$FABRIC_SRC" "orderer/common/blockcutter/blockcutter.go=func (r *receiver) Ordered(" \
  "orderer/consensus/etcdraft/chain.go=func (c *Chain) writeBlock(" > "$O/lan-theo.txt"

# 9. Dừng nút lãnh đạo: thời gian tới khi có lãnh đạo mới, năm lần
{ for lan in 1 2 3 4 5; do
    L=$(cho_ld); T1=$(grep -h 'became leader at term' "$D"/log/o$L.log | sach | tail -1 | grep -o 'term [0-9]*')
    for i in 1 2 3; do n0[$i]=$(wc -l < "$D/log/o$i.log"); done
    a=$(date +%s%3N); "$K/mang6.sh" dung $L
    if [ $lan = 1 ]; then sleep 1; echo "  gửi tới một nút còn lại 1 giây sau khi dừng lãnh đạo:"; g $(khac $L) -n 1 | tail -n +2 | sed 's/^/  /'; fi
    while :; do N=$(ld); [ -n "$N" ] && [ "$N" != "$L" ] && break; sleep 0.05; done
    b=$(date +%s%3N); T2=$(grep -h 'became leader at term' "$D"/log/o$N.log | sach | tail -1 | grep -o 'term [0-9]*')
    v=$(tail -n +$((n0[$N] + 1)) "$D/log/o$N.log" | grep -c 'is starting a new election')
    echo "lần $lan: dừng nút $L (lãnh đạo ở $T1); nút $N thành lãnh đạo ở $T2 sau $((b - a)) ms, sau $v lần ứng cử"
    "$K/mang6.sh" chay $L; sleep 7
  done
} > "$O/doi-lanh-dao.txt"

# 10. Giao dịch đã nhận SUCCESS nhưng không vào khối: dừng lãnh đạo trước khi hết BatchTimeout
{ L=$(cho_ld); H=$(cao $L)
  echo "gửi 4 thông điệp nhãn mat tới lãnh đạo (nút $L), dừng nút đó sau 0,5 giây:"
  g $L -n 4 -kt 100 -nhan mat | tail -n +2; sleep 0.5; "$K/mang6.sh" dung $L
  sleep 12; N=$(cho_ld); echo "lãnh đạo mới: nút $N"
  "$K/mang6.sh" chay $L; sleep 7
  g $N -n 10 -kt 100 -nhan sau > /dev/null; sleep 3
  echo "các khối sau khối $H, đọc từ nút $L sau khi chạy lại:"; k $L -tu $((H + 1)) -kieu gon | sed -E 's/^  \+ *[0-9]+ ms/ /'
  echo "số thông điệp nhãn mat trong sổ cái: $(k $L -tu 1 -kieu gon | grep -c 'mat-')"
} > "$O/mat-giao-dich.txt"

# 11. Mất quorum: còn một trong ba nút
{ L=$(cho_ld); C=$(khac $L); nq=$(wc -l < "$D/log/o$C.log"); for i in 1 2 3; do [ $i != $C ] && "$K/mang6.sh" dung $i; done
  echo "lãnh đạo ở nhiệm kỳ $(nkmax); dừng hai nút, chỉ còn nút $C chạy; chờ 25 giây"; sleep 25
  echo "Broadcast tới nút $C:"; g $C -n 1 | tail -n +2
  echo "Deliver khối 1 từ nút $C, error_response mặc định (STRICT):"; k $C -tu 1 -den 1 -kieu gon
  echo "Deliver khối 1 từ nút $C, error_response = BEST_EFFORT:"; k $C -tu 1 -den 1 -kieu gon -noluc | sed -E 's/^  \+ *[0-9]+ ms/ /'
  echo "nhật ký của nút $C trong 25 giây đó:"
  tail -n +$((nq + 1)) "$D/log/o$C.log" | grep -hE 'became pre-candidate|became candidate|is starting a new election' | nk | sed 's/^/  /'
  for i in 1 2 3; do [ $i != $C ] && "$K/mang6.sh" chay $i; done; sleep 10
  echo "sau khi chạy lại hai nút: lãnh đạo là nút $(cho_ld), nhiệm kỳ $(nkmax)"
} > "$O/mat-quorum.txt"

# 12. Snapshot: SnapshotIntervalSize = 200 KB. Dừng một nút, ghi khoảng 830 KB, chạy lại nút đó.
{ L=$(cho_ld); C=$(khac $L); "$K/mang6.sh" dung $C; H=$(cao $L)
  echo "dừng nút $C ở khối $H; gửi 120 thông điệp 6.000 byte tới nút $L"
  g $L -n 120 -kt 6000 -nhan s | tail -n +2; sleep 3
  echo "nhật ký của nút $L:"; grep -h 'taking snapshot at block' "$D/log/o$L.log" | nk | sed -E 's/, current nodes.*//; s/^/  /' | fold -s -w 118
  echo "nút $L: khối mới nhất $(cao $L); thư mục snapshot và WAL:"
  ( cd "$D/data/o$L/etcdraft" && ls -l snap/$KENH wal/$KENH | awk 'NF>=9{printf "  %10d  %s\n", $5, $9} /:$/{print " " $0}' )
  n0=$(wc -l < "$D/log/o$C.log"); "$K/mang6.sh" chay $C; sleep 10
  echo "nhật ký của nút $C sau khi chạy lại:"
  tail -n +$((n0 + 1)) "$D/log/o$C.log" | grep 'channel=' | grep -E 'snapshot|Snapshot|catch|Catch|pull|Pull|Restarting raft' | nk | head -14 | sed 's/^/  /'
  echo "khối mới nhất: nút $L = $(cao $L), nút $C = $(cao $C)"
} > "$O/snapshot.txt"

# 13. Thêm và bớt nút. Dùng lệnh peer channel (không cần tiến trình peer) và configtxlator.
export FABRIC_CFG_PATH=$D/config CORE_PEER_TLS_ENABLED=true
export CORE_PEER_LOCALMSPID=OrdererMSP CORE_PEER_MSPCONFIGPATH=$D/crypto-config/ordererOrganizations/example.com/users/Admin@example.com/msp
ordl() { echo "-o 127.0.0.1:$(cong $(cho_ld)) --tls --cafile $CA"; }
lay() { FABRIC_LOGGING_SPEC=error peer channel fetch config "$1.pb" -c $KENH $(ordl) >/dev/null 2>&1
  configtxlator proto_decode --input "$1.pb" --type common.Block --output "$1_block.json"
  jq '.data.data[0].payload.data.config' "$1_block.json" > "$1.json"; }
capnhat() {  # capnhat <cũ.json> <mới.json> <tên>: tính ConfigUpdate, gửi bằng quản trị viên của OrdererOrg
  configtxlator proto_encode --input "$1" --type common.Config --output a.pb
  configtxlator proto_encode --input "$2" --type common.Config --output b.pb
  configtxlator compute_update --channel_id $KENH --original a.pb --updated b.pb --output "$3_update.pb"
  configtxlator proto_decode --input "$3_update.pb" --type common.ConfigUpdate --output "$3_update.json"
  echo '{"payload":{"header":{"channel_header":{"channel_id":"'$KENH'","type":2}},"data":{"config_update":'$(cat "$3_update.json")'}}}' > "$3_env.json"
  configtxlator proto_encode --input "$3_env.json" --type common.Envelope --output "$3_env.pb"
  FABRIC_LOGGING_SPEC=info peer channel update -f "$3_env.pb" -c $KENH $(ordl) 2>&1 | sach | grep -E 'Error:|Successfully submitted' \
    | sed -E 's/^[0-9-]+ [0-9:.]+ \+[0-9]+ [0-9a-f]+ INFO \[[^]]*\] [A-Za-z]+ -> //; s/^/  /' | fold -s -w 116; }
them() {  # them <i> <cũ.json> <mới.json>: thêm nút i vào tập consenter và vào danh sách địa chỉ
  local c; c=$(base64 -w0 "$D/crypto-config/ordererOrganizations/example.com/orderers/orderer$1.example.com/tls/server.crt")
  jq --arg c "$c" --argjson p $(cong $1) '.channel_group.groups.Orderer.values.ConsensusType.value.metadata.consenters += [{"client_tls_cert":$c,"host":"127.0.0.1","port":$p,"server_tls_cert":$c}]
     | .channel_group.groups.Orderer.groups.OrdererOrg.values.Endpoints.value.addresses += ["127.0.0.1:\($p)"]' "$2" > "$3"; }
bot() {   # bot <i> <cũ.json> <mới.json>
  jq --argjson p $(cong $1) '.channel_group.groups.Orderer.values.ConsensusType.value.metadata.consenters |= map(select(.port != $p))
     | .channel_group.groups.Orderer.groups.OrdererOrg.values.Endpoints.value.addresses |= map(select(. != "127.0.0.1:\($p)"))' "$2" > "$3"; }
tap() { k $1 -tu -1 -den -1 | grep -o 'consenter_ids.*'; }
{ L=$(cho_ld); C=$(khac $L)
  echo "1. Thêm nút 4 khi nút $C đang dừng (2 trong 3 nút hoạt động):"
  "$K/mang6.sh" dung $C; sleep 8; lay c1; them 4 c1.json c1m.json; capnhat c1.json c1m.json t1
  "$K/mang6.sh" chay $C; sleep 10
  echo "2. Thêm nút 4 khi cả ba nút hoạt động:"
  lay c2; them 4 c2.json c2m.json; capnhat c2.json c2m.json t2; sleep 3
  echo "  khối mới nhất, đọc từ nút $(cho_ld): $(tap $(cho_ld))"
  peer channel fetch config c2cfg.pb -c $KENH $(ordl) >/dev/null 2>&1
  "$K/mang6.sh" chay 4; sleep 3; echo "  osnadmin channel join trên nút 4: $("$K/mang6.sh" thamgia 4 "$W/c2cfg.pb")"
  sleep 12; echo "  12 giây sau: $(osnadmin channel list --channelID $KENH -o 127.0.0.1:$(( $(cong 4) + 3 )) 2>&1 | tr -d '\n\t' | grep -o '{.*')"
  echo "  số đo của lãnh đạo: $(so $(cho_ld) | grep -E '^consensus_etcdraft_(cluster_size|active_nodes)' | tr '\n' ' ')"
  echo "3. Thay hai nút trong một cập nhật (bớt nút 2 và nút 3):"
  lay c3; bot 2 c3.json c3a.json; bot 3 c3a.json c3m.json; capnhat c3.json c3m.json t3
  echo "4. Bớt nút 1:"
  L=$(cho_ld); lay c4; bot 1 c4.json c4m.json; n1=$(wc -l < "$D/log/o1.log"); capnhat c4.json c4m.json t4; sleep 12
  N=$(cho_ld); echo "  lãnh đạo trước cập nhật: nút $L; sau cập nhật: nút $N; khối mới nhất: $(tap $N)"
  echo "  nhật ký của nút 1:"; tail -n +$((n1 + 1)) "$D/log/o1.log" | grep -E 'evict|Evict|halt|Halt|removed|follower|Follower|abdicat|Abdicat|transfer' | nk | head -8 | sed 's/^/    /'
  echo "  osnadmin channel list trên nút 1: $(osnadmin channel list --channelID $KENH -o 127.0.0.1:$(( $(cong 1) + 3 )) 2>&1 | tr -d '\n\t' | grep -o '{.*')"
  echo "5. Thêm lại nút 1:"
  lay c5; them 1 c5.json c5m.json; capnhat c5.json c5m.json t5; sleep 12
  echo "  khối mới nhất: $(tap $(cho_ld))"
  echo "  osnadmin channel list trên nút 1: $(osnadmin channel list --channelID $KENH -o 127.0.0.1:$(( $(cong 1) + 3 )) 2>&1 | tr -d '\n\t' | grep -o '{.*')"
} > "$O/them-bot-nut.txt" 2>&1

if [ -z "${GIU:-}" ]; then "$K/mang6.sh" xoa; fi
ls -la "$O"
