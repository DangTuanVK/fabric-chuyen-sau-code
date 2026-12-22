#!/bin/bash
# Chương 5: đề nghị giao dịch, tập đọc và tập ghi, chữ ký chứng thực, kế hoạch chứng thực của Gateway.
# Mạng ba tổ chức, chaincode sotaisan có chính sách AND(Org1, OR(Org2, Org3)).
# Dùng: source <fabric-tools>/env.sh && ./chay.sh      (kết quả ở ket-qua/)
set -u
: "${FABRIC_TOOLS:?source fabric-tools/env.sh truoc}"
K=$(cd "$(dirname "$0")" && pwd); O=$K/ket-qua; D=$FABRIC_TOOLS/ch05; W=$D/lam; KENH=kenh5; CC=sotaisan
TAM=${TMPDIR:-/tmp}/ch05; mkdir -p "$TAM" "$O"
export FABRIC_LOGGING_SPEC=info:grpc=error
s0() { sed -E 's/\x1b\[[0-9;]*m//g; s/^[0-9-]+ [0-9:.]+ \+[0-9]+ [0-9a-f]+ [A-Z]+ \[[^]]*\] [A-Za-z0-9]+ -> //; s/txid \[[0-9a-f]{56}/txid [.../; s/([a-z_0-9]+:)[0-9a-f]{56}/\1.../g' | grep -v 'InitCmdFactory'; }
s() { s0 | fold -s -w 118; }
rg() { sed -E 's/([0-9a-f]{8})[0-9a-f]{48}([0-9a-f]{8})/\1...\2/g' | fold -s -w 118; }   # rút gọn mã 64 ký tự

# 0. Tệp chạy: chaincode, công cụ sachgw, và peer có lệnh in ngăn xếp ở plugin chứng thực và ở bộ mô phỏng.
#    Lệnh in chỉ chạy khi tệp có tên trong biến SACH_VET tồn tại. Mã trong code-fabric/ không bị sửa (-overlay).
G1=$FABRIC_SRC/core/handlers/endorsement/builtin/default_endorsement.go
G2=$FABRIC_SRC/core/ledger/kvledger/txmgmt/txmgr/tx_simulator.go
IN='\tif _, e := os.Stat(os.Getenv("SACH_VET")); e == nil {\n\t\tdebug.PrintStack()\n\t}'
sed -e '0,/^import (/s//import (\n\t"os"\n\t"runtime\/debug"/' -e "/^func (e \*DefaultEndorsement) Endorse(/a\\$IN" "$G1" > "$TAM/default_endorsement.go"
sed -e '0,/^import (/s//import (\n\t"os"\n\t"runtime\/debug"/' -e "/^func (s \*txSimulator) SetState(/a\\$IN" "$G2" > "$TAM/tx_simulator.go"
cat > "$TAM/overlay.json" <<EOF
{"Replace":{"$G1":"$TAM/default_endorsement.go","$G2":"$TAM/tx_simulator.go",
 "$FABRIC_SRC/sachcc/main.go":"$K/chaincode/main.go","$FABRIC_SRC/sachgw/main.go":"$K/congcu/main.go"}}
EOF
( cd "$FABRIC_SRC" && go build -overlay "$TAM/overlay.json" -o "$FABRIC_TOOLS/bin/sachcc5" ./sachcc \
  && go build -overlay "$TAM/overlay.json" -o "$FABRIC_TOOLS/bin/sachgw" ./sachgw ) || exit 1
[ -x "$FABRIC_TOOLS/bin/peer-vet5" ] || ( cd "$FABRIC_SRC" && go build -overlay "$TAM/overlay.json" -buildvcs=false \
    -ldflags "-X github.com/hyperledger/fabric/common/metadata.Version=v3.1.5-vet" -o "$FABRIC_TOOLS/bin/peer-vet5" ./cmd/peer ) || exit 1

# 1. Mạng thử ba peer
"$K/mang5.sh" xoa; "$K/mang5.sh" tao
VET=$D/vet
SACH_VET=$VET PEER_BIN=peer-vet5 LOGSPEC_PEER="${LOGSPEC_PEER:-info:gateway=debug:gateway.responsechecker=debug}" "$K/mang5.sh" chay
sleep 5; mkdir -p "$W"; cd "$W"
ORD="-o 127.0.0.1:17050 --tls --cafile $D/crypto-config/ordererOrganizations/example.com/orderers/orderer.example.com/tls/ca.crt"
cong() { echo $((17041 + 10 * $1)); }
tls() { echo "$D/crypto-config/peerOrganizations/org$1.example.com/peers/peer0.org$1.example.com/tls/ca.crt"; }
PA=""; for i in 1 2 3; do PA="$PA --peerAddresses 127.0.0.1:$(cong $i) --tlsRootCertFiles $(tls $i)"; done
la() { export FABRIC_CFG_PATH=$D/config CORE_PEER_TLS_ENABLED=true CORE_PEER_LOCALMSPID=Org$1MSP CORE_PEER_ADDRESS=127.0.0.1:$(cong $1) \
         CORE_PEER_TLS_ROOTCERT_FILE=$(tls $1) CORE_PEER_MSPCONFIGPATH=$D/crypto-config/peerOrganizations/org$1.example.com/users/Admin@org$1.example.com/msp; }
lc() { peer lifecycle chaincode "$@" 2>&1 | s; }

# 2. Triển khai chaincode: ba gói, ba tiến trình, định nghĩa có chính sách AND(Org1, OR(Org2, Org3))
CS="AND('Org1MSP.peer', OR('Org2MSP.peer','Org3MSP.peer'))"
DN="-C $KENH -n $CC -v 1.0 --sequence 1"
for i in 1 2 3; do
  rm -rf g$i; mkdir g$i
  echo "{\"address\":\"127.0.0.1:$((19000 + i))\",\"dial_timeout\":\"10s\",\"tls_required\":false}" > g$i/connection.json
  echo "{\"type\":\"ccaas\",\"label\":\"${CC}_org$i\"}" > g$i/metadata.json
  ( cd g$i && tar czf code.tar.gz connection.json && tar czf ../${CC}_org$i.tar.gz metadata.json code.tar.gz )
  la $i; ID[$i]=$(peer lifecycle chaincode calculatepackageid ${CC}_org$i.tar.gz)
  lc install ${CC}_org$i.tar.gz > /dev/null
  CHAINCODE_ID=${ID[$i]} CHAINCODE_SERVER_ADDRESS=127.0.0.1:$((19000 + i)) nohup sachcc5 > "$D/log/cc$i.log" 2>&1 & echo $! > "$D/cc$i.pid"
  lc approveformyorg $ORD $DN --package-id "${ID[$i]}" --signature-policy "$CS" > "$D/log/approve$i.txt"
done
la 1; lc commit $ORD $DN --signature-policy "$CS" $PA > "$D/log/commit.txt"; cat "$D/log/commit.txt"
# Chờ gossip giữa ba tổ chức: dịch vụ discovery của peer Org1 phải lập được bố cục chứng thực cho chaincode
PK=$(ls $D/crypto-config/peerOrganizations/org1.example.com/users/User1@org1.example.com/msp/keystore/*)
PC=$(ls $D/crypto-config/peerOrganizations/org1.example.com/users/User1@org1.example.com/msp/signcerts/*)
kham() { discover endorsers --peerTLSCA "$(tls 1)" --userKey "$PK" --userCert "$PC" --MSP Org1MSP --server 127.0.0.1:17051 --channel $KENH --chaincode $CC 2>&1; }
for t in $(seq 1 40); do kham | grep -q '"Layouts"' && break; sleep 3; done; echo "discovery sẵn sàng sau khoảng $((t * 3)) giây"

# Hàm dùng chung cho các thực nghiệm. Người gửi mặc định là User1 của Org1 (vai trò client).
nd() { export SACH_MSPID=Org$1MSP SACH_MSPDIR=$D/crypto-config/peerOrganizations/org$1.example.com/users/${2:-User1}@org$1.example.com/msp; }
dn() { local f=$1; shift; sachgw denghi -kenh $KENH -cc $CC -o "$f" "$@"; }             # dn <tệp> [tùy chọn] hàm đối số...
ct() { local i=$1 f=$2; shift 2; sachgw chungthuc -peer 127.0.0.1:$(cong $i) -ca "$(tls $i)" -i "$f" "$@" 2>&1; }   # ct <tổ chức> <tệp> [tùy chọn]
gw() { local i=$1 l=$2 f=$3; shift 3; sachgw gw -peer 127.0.0.1:$(cong $i) -ca "$(tls $i)" -lenh $l -i "$f" "$@" 2>&1; }
gui() { dn "$TAM/x.bin" "$@" > /dev/null; gw 1 submit "$TAM/x.bin"; }                    # gui hàm đối số...: gửi qua Gateway của Org1
cao() { la $1; peer channel getinfo -c $KENH 2>/dev/null | grep -o '"height":[0-9]*' | cut -d: -f2; }
nd 1

# Dữ liệu ban đầu: a = 100, b = 200 trong hai khối riêng
gui set a 100 > /dev/null; gui set b 200 > /dev/null

# 3. Đề nghị: mã giao dịch, kích thước từng phần
{ echo "\$ sachgw denghi chuyen a b 10"; dn chuyen.bin chuyen a b 10; } | rg > "$O/de-nghi.txt"

# 4. Phản hồi của hai peer cho cùng một đề nghị
{ echo "Peer của Org1:"; ct 1 chuyen.bin -o chuyen.r1 -rwset
  echo "Peer của Org2:"; ct 2 chuyen.bin -o chuyen.r2 | head -6
  echo "Ghép giao dịch từ hai phản hồi:"; sachgw ghep -i chuyen.bin -r chuyen.r1,chuyen.r2
} | rg > "$O/phan-hoi.txt"

# 5. Thứ tự và số mục trong tập đọc, tập ghi
{ dn thutu.bin thutu > /dev/null; ct 1 thutu.bin -rwset | sed -n '/không gian tên "sotaisan"/,$p'; } > "$O/thu-tu.txt"

# 6. Cùng một đề nghị, hai peer ở hai trạng thái khác nhau: đọc khác phiên bản
{ dn lech.bin chuyen a b 10 > /dev/null
  echo "1. Peer của Org1 chứng thực (chiều cao sổ cái $(cao 1)):"; ct 1 lech.bin -o lech.r1 -rwset | grep -E 'Payload|đọc  "[ab]"|ghi'
  echo "2. Một giao dịch khác ghi lại khóa b với cùng giá trị 200:"; gui set b 200 | grep -E 'CommitStatus'
  echo "3. Peer của Org2 chứng thực cùng đề nghị (chiều cao sổ cái $(cao 2)):"; ct 2 lech.bin -o lech.r2 -rwset | grep -E 'Payload|đọc  "[ab]"|ghi'
  echo "4. Ghép giao dịch từ hai phản hồi:"; sachgw ghep -i lech.bin -r lech.r1,lech.r2
} | rg > "$O/lech-phien-ban.txt"
python3 "$K/giaima.py" "$O/lech-phien-ban.txt" $CC > "$O/byte.txt"

# 7. Chaincode không tất định: ghi đồng hồ của máy
{ dn gio.bin giomay t > /dev/null
  echo "\$ Endorse qua Gateway của Org1, hàm giomay:"; gw 1 endorse gio.bin
} | rg > "$O/khong-tat-dinh.txt"
sleep 1
sed -E 's/\x1b\[[0-9;]*m//g' "$D/log/peer1.log" | grep -E 'responsechecker' | tail -12 \
  | sed -E 's/^[0-9-]+ ([0-9:.]+) \+[0-9]+ [0-9a-f]+ ([A-Z]+) \[([^]]*)\] [A-Za-z0-9.]+ -> /\2 /' | rg > "$O/khong-tat-dinh-nhat-ky.txt"

# 8. Mã trạng thái: phản hồi của peer và mã lỗi của Gateway
{ for m in 200 399 400 404 500; do
    dn tt.bin trangthai $m > /dev/null
    echo "trangthai $m, gọi thẳng peer của Org1:"; ct 1 tt.bin | tail -n +2 | grep -v Interest
    echo "trangthai $m, qua Gateway (Endorse):"; gw 1 endorse tt.bin | grep -v 'thời gian'
  done
  dn tt.bin khongco > /dev/null
  echo "hàm không tồn tại (shim.Error), gọi thẳng peer:"; ct 1 tt.bin | tail -n +2 | grep -v Interest
  dn tt.bin get a > /dev/null
  echo "kênh không tồn tại:"; sachgw denghi -kenh kenhkhac -cc $CC -o tt2.bin get a > /dev/null; ct 1 tt2.bin | tail -n +2
  echo "chaincode chưa định nghĩa:"; sachgw denghi -kenh $KENH -cc khongco -o tt3.bin get a > /dev/null; ct 1 tt3.bin | tail -n +2
} | rg > "$O/ma-trang-thai.txt"

# 9. Các kiểm tra trước khi mô phỏng, và việc chứng thực lặp lại
{ dn k.bin -saichuky get a > /dev/null;  echo "chữ ký hỏng:";                 ct 1 k.bin | tail -n +2 | head -2
  dn k.bin -saitxid get a > /dev/null;   echo "mã giao dịch không khớp:";     ct 1 k.bin | tail -n +2 | head -2
  dn k.bin -lech 20m get a > /dev/null;  echo "dấu thời gian lùi 20 phút:";   ct 1 k.bin | tail -n +2 | head -2
  nd 1 Admin; SACH_MSPDIR=$D/crypto-config/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/msp dn k.bin get a > /dev/null
  nd 1;                                  echo "người gửi là một peer (không thỏa Writers):"; ct 1 k.bin | tail -n +2 | head -2
  dn lap.bin set c 1 > /dev/null
  echo "cùng một đề nghị, lần 1:"; ct 1 lap.bin | sed -n '2,3p'
  echo "cùng một đề nghị, lần 2:"; ct 1 lap.bin | sed -n '2,3p'
  echo "gửi giao dịch của đề nghị đó:"; gw 1 submit lap.bin | grep CommitStatus
  echo "cùng một đề nghị, lần 3, sau khi giao dịch đã vào khối:"; ct 1 lap.bin | sed -n '2,3p' | sed -E 's/Creator \[.*/Creator [...]/'
  dn k.bin -lech 20m get a > /dev/null
  echo "đề nghị có dấu thời gian lùi 20 phút, qua Gateway của Org1, peer chứng thực là peer của chính Gateway:"; gw 1 endorse k.bin | grep -v 'thời gian'
  echo "cùng đề nghị đó, yêu cầu nêu tổ chức chứng thực là Org2 (peer ở xa):"; gw 1 endorse k.bin -orgs Org2MSP | grep -v 'thời gian'
  dn k2.bin get a > /dev/null
  echo "ngay sau đó, một đề nghị hợp lệ với tổ chức chứng thực là Org2:"; gw 1 endorse k2.bin -orgs Org2MSP | grep -E 'Endorse:|chi tiết|chứng thực'
  sleep 8
  echo "8 giây sau, lặp lại:"; gw 1 endorse k2.bin -orgs Org2MSP | grep -E 'Endorse:|chi tiết|chứng thực'
} | rg > "$O/kiem-truoc.txt"

# 10. Truy vấn theo khoảng trong một giao dịch có ghi: 40 và 60 khóa
gui dien 100 > /dev/null
{ for n in 40 50 51 60; do
    dn kh.bin khoangghi k0000 k00$n dem > /dev/null
    echo "khoangghi k0000 k00$n ($n khóa):"; ct 1 kh.bin -rwset | grep -E 'results|khoảng'
  done
} > "$O/khoang.txt"

# 11. Evaluate với một hàm có lệnh ghi
{ dn ev.bin set e 1 > /dev/null
  echo "Evaluate set e 1:"; gw 1 evaluate ev.bin | grep -v 'thời gian'
  dn ev2.bin get e > /dev/null
  echo "Evaluate get e:";   gw 1 evaluate ev2.bin | grep -v 'thời gian'
  echo "Evaluate get a:";   dn ev3.bin get a > /dev/null; gw 1 evaluate ev3.bin | grep -v 'thời gian'
} > "$O/evaluate.txt"

# 12. Kế hoạch chứng thực: bộ mô tả của discovery, và Gateway khi chaincode của một tổ chức dừng
la 1
ai() { dn "$TAM/y.bin" set d "$1" > /dev/null; gw 1 submit "$TAM/y.bin" | grep -oE 'chứng thực: .*|mã kiểm tra .*|lỗi gRPC.*' | paste -sd';' | sed 's/;/; /g; s/^/  /'; }
{ echo "\$ discover endorsers --chaincode $CC"
  kham | python3 "$K/rutgon.py"
  echo "1. Ba tiến trình chaincode đang chạy, sáu giao dịch liên tiếp:"; for n in 1 2 3 4 5 6; do ai $n; done
  kill $(cat "$D/cc2.pid"); sleep 1
  echo "2. Chaincode của Org2 dừng, bốn giao dịch liên tiếp:"; for n in 1 2 3 4; do ai $n; done
  kill $(cat "$D/cc3.pid"); sleep 1
  dn kh3.bin set d 3 > /dev/null
  echo "3. Chaincode của Org2 và Org3 dừng:"; gw 1 endorse kh3.bin | sed -E 's/(could not launch chaincode [a-z_0-9]+:[0-9a-f.]+).*/\1: .../'
  dn kh4.bin set d 4 > /dev/null
  echo "4. Yêu cầu nêu rõ tổ chức chứng thực là Org1 (không đủ theo chính sách):"; gw 1 submit kh4.bin -orgs Org1MSP
  dn kh5.bin set d 5 > /dev/null
  echo "5. Yêu cầu nêu tổ chức chứng thực là Org1 và Org2 (chaincode của Org2 dừng):"; gw 1 endorse kh5.bin -orgs Org1MSP,Org2MSP | sed -E 's/(could not launch chaincode [a-z_0-9]+:[0-9a-f.]+).*/\1: .../'
} | rg > "$O/ke-hoach.txt"
for i in 2 3; do CHAINCODE_ID=${ID[$i]} CHAINCODE_SERVER_ADDRESS=127.0.0.1:$((19000 + i)) nohup sachcc5 >> "$D/log/cc$i.log" 2>&1 & echo $! > "$D/cc$i.pid"; done
sleep 2

# 13. Chính sách chứng thực theo khóa
gui set p 5 > /dev/null
loc() { grep -E 'Interest|siêu dữ liệu|chứng thực|CommitStatus|lỗi'; }
{ echo "1. Khóa p chưa có chính sách riêng; giao dịch đặt chính sách theo khóa: chỉ cần Org3"
  dn cs1.bin datcs p Org3MSP > /dev/null; ct 1 cs1.bin -rwset | loc; gw 1 submit cs1.bin | loc
  echo "2. Ghi khóa p sau khi chính sách theo khóa có hiệu lực"
  dn cs2.bin set p 6 > /dev/null; ct 1 cs2.bin | loc; gw 1 submit cs2.bin | loc
  echo "3. Ghi khóa p và khóa q (q không có chính sách riêng)"
  dn cs3.bin chuyen p q 1 > /dev/null; ct 1 cs3.bin | loc; gw 1 submit cs3.bin | loc
  echo "4. Ghi khóa p, yêu cầu nêu tổ chức chứng thực là Org1 và Org2"
  dn cs5.bin set p 7 > /dev/null; gw 1 submit cs5.bin -orgs Org1MSP,Org2MSP | loc
  dn cs4.bin xemcs p > /dev/null; echo "5. xemcs p:"; gw 1 evaluate cs4.bin | grep Evaluate
} | rg > "$O/chinh-sach-khoa.txt"

# 14. Khối chứa một giao dịch: tính lại mã giao dịch, đọc tập đọc và tập ghi
dn kq.bin chuyen a b 10 > "$TAM/kq.txt"; gw 1 submit kq.bin > "$TAM/kq2.txt"
B=$(grep -o 'khối [0-9]*' "$TAM/kq2.txt" | cut -d' ' -f2)
la 1; peer channel fetch $B "$TAM/khoi.block" -c $KENH $ORD > /dev/null 2>&1
configtxlator proto_decode --type common.Block --input "$TAM/khoi.block" --output "$TAM/khoi.json"
{ echo "khối $B, $(stat -c %s "$TAM/khoi.block") byte"; python3 "$K/khoi.py" "$TAM/khoi.json"; } | rg > "$O/khoi.txt"

# 15. Ngăn xếp lời gọi tại bộ mô phỏng (SetState) và tại plugin chứng thực (Endorse)
dn vet.bin set vet 1 > /dev/null
n0=$(wc -l < "$D/log/peer1.log"); touch "$VET"; ct 1 vet.bin > /dev/null; rm -f "$VET"; sleep 1
tail -n +$((n0 + 1)) "$D/log/peer1.log" > "$TAM/vet.log"
python3 "$K/nganxep.py" "$TAM/vet.log" "$FABRIC_SRC" > "$O/lan-theo.txt"

"$K/mang5.sh" dung
ls -la "$O"
