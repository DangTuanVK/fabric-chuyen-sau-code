#!/bin/bash
# Chương 12: ứng dụng truy xuất nguồn gốc trên mạng ba tổ chức của chương 5 (code/ch05/mang5.sh, dữ liệu
# riêng ở $FABRIC_TOOLS/ch12). Chaincode nguongoc (chaincode/) chạy dạng dịch vụ; ứng dụng sachud (congcu/)
# gọi thẳng các RPC của Gateway. Dùng: source <fabric-tools>/env.sh && ./chay.sh   (khoảng 2 phút)
set -u
: "${FABRIC_TOOLS:?source fabric-tools/env.sh truoc}"
K=$(cd "$(dirname "$0")" && pwd); O=$K/ket-qua; mkdir -p "$O"
GOC=$FABRIC_TOOLS; export FABRIC_TOOLS=$GOC/ch12; mkdir -p "$FABRIC_TOOLS"   # mang5.sh đặt dữ liệu ở $FABRIC_TOOLS/ch05
D=$FABRIC_TOOLS/ch05; W=$D/lam; KENH=kenh5; CC=nguongoc; M=$K/../ch05/mang5.sh
TAM=${TMPDIR:-/tmp}/ch12; mkdir -p "$TAM"
export FABRIC_LOGGING_SPEC=info:grpc=error

# 0. Tệp chạy
echo "{\"Replace\":{\"$FABRIC_SRC/sachcc/main.go\":\"$K/chaincode/main.go\",\"$FABRIC_SRC/sachud/main.go\":\"$K/congcu/main.go\"}}" > "$TAM/ov.json"
( cd "$FABRIC_SRC" && go build -overlay "$TAM/ov.json" -o "$GOC/bin/sachcc12" ./sachcc \
  && go build -overlay "$TAM/ov.json" -o "$GOC/bin/sachud" ./sachud ) || exit 1

# 1. Mạng ba peer, một nút sắp thứ tự
"$M" xoa >/dev/null 2>&1; "$M" tao; "$M" chay
sleep 5; mkdir -p "$W"; cd "$W"
ORD="-o 127.0.0.1:17050 --tls --cafile $D/crypto-config/ordererOrganizations/example.com/orderers/orderer.example.com/tls/ca.crt"
cong() { echo $((17041 + 10 * $1)); }
tls() { echo "$D/crypto-config/peerOrganizations/org$1.example.com/peers/peer0.org$1.example.com/tls/ca.crt"; }
PA=""; for i in 1 2 3; do PA="$PA --peerAddresses 127.0.0.1:$(cong $i) --tlsRootCertFiles $(tls $i)"; done
la() { export FABRIC_CFG_PATH=$D/config CORE_PEER_TLS_ENABLED=true CORE_PEER_LOCALMSPID=Org$1MSP CORE_PEER_ADDRESS=127.0.0.1:$(cong $1) \
         CORE_PEER_TLS_ROOTCERT_FILE=$(tls $1) CORE_PEER_MSPCONFIGPATH=$D/crypto-config/peerOrganizations/org$1.example.com/users/Admin@org$1.example.com/msp; }

# 2. Triển khai chaincode nguongoc, chính sách AND(Org1, OR(Org2, Org3))
CS="AND('Org1MSP.peer', OR('Org2MSP.peer','Org3MSP.peer'))"
DN="-C $KENH -n $CC -v 1.0 --sequence 1"
for i in 1 2 3; do
  rm -rf g$i; mkdir g$i
  echo "{\"address\":\"127.0.0.1:$((19000 + i))\",\"dial_timeout\":\"10s\",\"tls_required\":false}" > g$i/connection.json
  echo "{\"type\":\"ccaas\",\"label\":\"${CC}_org$i\"}" > g$i/metadata.json
  ( cd g$i && tar czf code.tar.gz connection.json && tar czf ../${CC}_org$i.tar.gz metadata.json code.tar.gz )
  la $i; ID=$(peer lifecycle chaincode calculatepackageid ${CC}_org$i.tar.gz)
  peer lifecycle chaincode install ${CC}_org$i.tar.gz > /dev/null 2>&1
  CHAINCODE_ID=$ID CHAINCODE_SERVER_ADDRESS=127.0.0.1:$((19000 + i)) nohup "$GOC/bin/sachcc12" > "$D/log/cc$i.log" 2>&1 & echo $! > "$D/cc$i.pid"
  peer lifecycle chaincode approveformyorg $ORD $DN --package-id "$ID" --signature-policy "$CS" > "$D/log/approve$i.txt" 2>&1
done
la 1; peer lifecycle chaincode commit $ORD $DN --signature-policy "$CS" $PA > "$D/log/commit.txt" 2>&1
PK=$(ls $D/crypto-config/peerOrganizations/org1.example.com/users/User1@org1.example.com/msp/keystore/*)
PC=$(ls $D/crypto-config/peerOrganizations/org1.example.com/users/User1@org1.example.com/msp/signcerts/*)
kham() { discover endorsers --peerTLSCA "$(tls 1)" --userKey "$PK" --userCert "$PC" --MSP Org1MSP --server 127.0.0.1:17051 --channel $KENH --chaincode $CC 2>&1; }
for t in $(seq 1 40); do kham | grep -q '"Layouts"' && break; sleep 3; done

export SACH_MSPID=Org1MSP SACH_MSPDIR=$D/crypto-config/peerOrganizations/org1.example.com/users/User1@org1.example.com/msp
u() { local l=$1; shift; echo "\$ sachud $l $*"; "$GOC/bin/sachud" $l -peer 127.0.0.1:17051 -ca "$(tls 1)" -kenh $KENH -cc $CC "$@" 2>&1; }
cao() { la 1; peer channel getinfo -c $KENH 2>/dev/null | grep -o '"height":[0-9]*' | cut -d: -f2; }

# 3. Một vòng đời lô hàng: tạo, chuyển hai lần, xem, lịch sử, liệt kê theo chủ
H0=$(cao)
{ u gui TaoLo lo1 "cà phê" "nông trại A"
  u gui LoHang:ChuyenLo lo1 "nhà rang B"
  u gui chuyenLo lo1 "cửa hàng C"
  u hoi XemLo lo1
  u hoi LichSu lo1
  u hoi LoCuaChu "cửa hàng C"
} > "$O/vongdoi.txt"

# 4. Lỗi nhìn từ ứng dụng: tạo trùng, hàm không có, thiếu đối số
{ u gui TaoLo lo1 "cà phê" "nông trại A"
  u hoi KhongCo lo1
  u hoi XemLo
  u hoi Khac:XemLo lo1
} > "$O/loi.txt"

# 5. Xung đột MVCC nhìn từ ứng dụng: 8 giao dịch cùng chuyển lo1, so với 8 giao dịch tạo 8 lô khác nhau
{ u dongthoi -n 8 ChuyenLo lo1 "chủ %d"
  u hoi XemLo lo1
  u dongthoi -n 8 TaoLo "lo-moi-%d" "ca cao" "nông trại A"
  u hoi LoCuaChu "nông trại A"
} > "$O/dongthoi.txt"

# 6. Sự kiện chaincode từ khối đầu của thực nghiệm
{ echo "chiều cao trước thực nghiệm: $H0; sau: $(cao)"; u sukien -tu $H0 -giay 3; } > "$O/sukien.txt"

# 7. Dọn
"$M" xoa >/dev/null 2>&1
for f in vongdoi loi dongthoi sukien; do echo "##### $f"; cat "$O/$f.txt"; done
