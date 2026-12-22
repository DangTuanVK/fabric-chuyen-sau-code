#!/bin/bash
# Chương 7: cụm sắp thứ tự BFT bốn nút (SmartBFT). Chọn lãnh đạo, ba pha, chữ ký khối, ngưỡng quorum,
# đổi view khi lãnh đạo dừng, và loại giao dịch được vào khối. Không cần peer hay chaincode.
# Mọi giao dịch gửi vào mạng chính có loại ENDORSER_TRANSACTION; phép thử loại MESSAGE làm kẹt cụm
# nên đặt cuối cùng, ngay trước khi xóa mạng.
# Dùng: source <fabric-tools>/env.sh && ./chay.sh      (kết quả ở ket-qua/; khoảng 5 phút)
set -u
: "${FABRIC_TOOLS:?source fabric-tools/env.sh truoc}"
K=$(cd "$(dirname "$0")" && pwd); O=$K/ket-qua; D=$FABRIC_TOOLS/ch07; W=$D/lam; KENH=kenh7
TAM=${TMPDIR:-/tmp}/ch07; mkdir -p "$TAM" "$O"
export FABRIC_LOGGING_SPEC=error
sach() { sed -E 's/\x1b\[[0-9;]*m//g'; }
nk() { sach | sed -E 's/^[0-9-]+ ([0-9:.]+) \+[0-9]+ [0-9a-f]+ ([A-Z]+) \[[^]]*\] ([A-Za-z0-9.]+) -> /\1 \3: /' | fold -s -w 118; }

# 0. Tệp chạy: công cụ sachord7 và orderer có lệnh in ngăn xếp ở chỗ dựng đề xuất và ở chỗ giao khối.
G1=$FABRIC_SRC/orderer/consensus/smartbft/assembler.go
G2=$FABRIC_SRC/orderer/consensus/smartbft/chain.go
IN='\tif _, e := os.Stat(os.Getenv("SACH_VET")); e == nil {\n\t\tdebug.PrintStack()\n\t}'
sed -e '0,/^import (/s//import (\n\t"os"\n\t"runtime\/debug"/' -e "/^func (a \*Assembler) AssembleProposal(/a\\$IN" "$G1" > "$TAM/assembler.go"
sed -e '0,/^import (/s//import (\n\t"os"\n\t"runtime\/debug"/' -e "/^func (c \*BFTChain) Deliver(/a\\$IN" "$G2" > "$TAM/chain.go"
echo "{\"Replace\":{\"$G1\":\"$TAM/assembler.go\",\"$G2\":\"$TAM/chain.go\",\"$FABRIC_SRC/sachord7/main.go\":\"$K/congcu/main.go\"}}" > "$TAM/overlay.json"
( cd "$FABRIC_SRC" && go build -overlay "$TAM/overlay.json" -o "$FABRIC_TOOLS/bin/sachord7" ./sachord7 ) || exit 1
[ -x "$FABRIC_TOOLS/bin/orderer-vet7" ] || ( cd "$FABRIC_SRC" && go build -overlay "$TAM/overlay.json" -buildvcs=false \
    -ldflags "-X github.com/hyperledger/fabric/common/metadata.Version=v3.1.5-vet" -o "$FABRIC_TOOLS/bin/orderer-vet7" ./cmd/orderer ) || exit 1

# 0b. Không cần mạng: bảng quorum tính bằng hàm thật của Fabric, và mô phỏng ba pha với lãnh đạo gian dối
echo "{\"Replace\":{\"$FABRIC_SRC/common/policies/sach_quorum_ch07_test.go\":\"$K/quorum_ch07_test.go\"}}" > "$TAM/ov-test.json"
( cd "$FABRIC_SRC" && go test -overlay "$TAM/ov-test.json" -count=1 -v -run TestSachQuorum ./common/policies/ ) 2>&1 \
  | grep KETQUA | sed -E 's/^ +[a-z0-9_]+_test\.go:[0-9]+: KETQUA //' > "$O/quorum.txt"
python3 "$K/bft_nho.py" > "$O/bft-nho.txt"

# 1. Cụm bốn nút
VET=$D/vet
export SACH_VET=$VET ORDERER_BIN=orderer-vet7
"$K/mang7.sh" xoa; "$K/mang7.sh" tao; "$K/mang7.sh" chay 1 2 3 4; sleep 4
for i in 1 2 3 4; do "$K/mang7.sh" thamgia $i > /dev/null; done
sleep 5; mkdir -p "$W"; cd "$W"
CA=$D/crypto-config/ordererOrganizations/example.com/orderers/orderer1.example.com/tls/ca.crt
cong() { echo $((17200 + 10 * $1)); }
dc() { local s=""; for i in "$@"; do s="$s${s:+,}127.0.0.1:$(cong $i)"; done; echo "$s"; }     # dc 1 2 3 -> danh sách địa chỉ
export SACH_MSPID=Org1MSP SACH_MSPDIR=$D/crypto-config/peerOrganizations/org1.example.com/users/User1@org1.example.com/msp
gui() { local ds=$1; shift; sachord7 gui -ord "$ds" -ca "$CA" -kenh $KENH "$@" 2>&1; }           # gui <danh sách địa chỉ> [tùy chọn]
k() { local i=$1; shift; sachord7 khoi -ord 127.0.0.1:$(cong $i) -ca "$CA" -kenh $KENH "$@" 2>&1; }
so() { curl -s 127.0.0.1:$(( $(cong $1) + 5 ))/metrics; }
vn() { so $1 | grep -E '^consensus_smartbft_view_number\{' | grep -oE '[0-9]+$'; }                # số view hiện tại của một nút
cb() { so $1 | grep -E '^consensus_BFT_committed_block_number\{' | grep -oE '[0-9]+$'; }          # số khối đã ghi của một nút
t0() { export SACH_T0=$(date +%s%3N); }
TATCA=$(dc 1 2 3 4)

# 2. Khởi động: lãnh đạo của view 0
{ echo "bốn nút có mã số 1, 2, 3, 4; view 0; lãnh đạo = nút thứ (0 mod 4) trong danh sách đã sắp = nút 1"
  for i in 1 2 3 4; do grep -hE 'Changing to (leader|follower) role|Starting view with number' "$D/log/o$i.log" | nk | sed "s/^/nút $i: /"; done
} > "$O/khoi-dong.txt"

# 3. Trường hợp thường: 25 giao dịch gửi tới cả bốn nút
{ gui "$TATCA" -n 25 -kt 100 -nhan a; sleep 2
  echo "các khối, đọc từ nút 2:"; k 2 -tu 1 -kieu gon | sed -E 's/^  \+ *[0-9]+ ms/ /'
  echo "khối 1, đầy đủ:"; k 2 -tu 1 -den 1 | grep -v 'Deliver kết thúc'
} > "$O/binh-thuong.txt"

# 4. Cùng một khối đọc từ bốn nút: phần đầu khối giống nhau; tập chữ ký
{ for i in 1 2 3 4; do echo "khối 1 đọc từ nút $i:"; k $i -tu 1 -den 1 | grep -E 'mã băm|chữ ký, của'; done; } > "$O/chu-ky.txt"

# 5. Chỉ phần đầu khối và chữ ký (HEADER_WITH_SIG), như bộ giám sát kiểm duyệt của peer yêu cầu
{ echo "khối 1, nội dung đầy đủ:"; k 2 -tu 1 -den 1 | sed -n '1p'
  echo "khối 1, chỉ phần đầu và chữ ký:"; k 2 -tu 1 -den 1 -chidau | grep -v 'Deliver kết thúc'
} > "$O/chi-dau.txt"

# 6. Thời gian gom lô: 3 giao dịch gửi tới cả bốn nút. BatchTimeout của kênh là 2 giây, RequestBatchMaxInterval là 500 ms.
xem() { k 2 -tu -2 -coi ${1}s -kieu gon > "$TAM/xem.txt" & XEM=$!; sleep 0.4; }
het() { wait $XEM; sort -n -k1.4,1.9 "$TAM/xem.txt" "$TAM/gui.txt" 2>/dev/null; }
{ echo "a) 3 giao dịch gửi tới cả bốn nút:"
  t0; xem 4; gui "$TATCA" -n 3 -kt 100 -nhan b | head -1 > "$TAM/gui.txt"; het
  echo "b) 3 giao dịch chỉ gửi tới nút 3 (không phải lãnh đạo):"
  t0; xem 6; gui "$(dc 3)" -n 3 -kt 100 -nhan c | head -1 > "$TAM/gui.txt"; het
} > "$O/gom-lo.txt"
unset SACH_T0

# 7. Ngăn xếp lời gọi tại chỗ dựng đề xuất và chỗ giao khối (trên nút lãnh đạo, nút 1)
n0=$(wc -l < "$D/log/o1.log"); touch "$VET"; gui "$TATCA" -n 1 -nhan vet > /dev/null; sleep 2; rm -f "$VET"
tail -n +$((n0 + 1)) "$D/log/o1.log" > "$TAM/vet.log"
python3 "$K/nganxep7.py" "$TAM/vet.log" "$FABRIC_SRC" > "$O/lan-theo.txt"

# 8. Số đo của nút lãnh đạo
so 1 | grep -E '^consensus_(BFT_(cluster_size|committed_block_number|is_leader|leader_id)|smartbft_(view_number|blacklist_count|pool_count_of_elements))\{' > "$O/so-do.txt"

# 9. Ngưỡng quorum: dừng một nút theo sau, sau đó dừng thêm một nút
{ H=$(cb 1); "$K/mang7.sh" dung 4; sleep 1
  echo "dừng nút 4 (còn 3 trong 4 nút, quorum là 3); gửi 5 giao dịch tới ba nút còn lại:"
  gui "$(dc 1 2 3)" -n 5 -kt 100 -nhan q | head -1; sleep 2
  echo "  khối đã ghi trên nút 1: trước $H, sau $(cb 1)"
  k 1 -tu -1 -den -1 | grep -E 'chữ ký, của'
  H=$(cb 1); "$K/mang7.sh" dung 3; sleep 1
  echo "dừng thêm nút 3 (còn 2 trong 4 nút); gửi 5 giao dịch tới hai nút còn lại:"
  gui "$(dc 1 2)" -n 5 -kt 100 -nhan r; sleep 6
  echo "  khối đã ghi trên nút 1: trước $H, 6 giây sau $(cb 1)"
  "$K/mang7.sh" chay 3 4; sleep 20
  echo "chạy lại nút 3 và nút 4; 20 giây sau, khối đã ghi: nút 1 = $(cb 1), nút 3 = $(cb 3), nút 4 = $(cb 4)"
  echo "  số giao dịch nhãn r trong sổ cái của nút 1: $(k 1 -tu 1 -kieu gon | grep -c 'r-')"
} > "$O/quorum-mang.txt"

# 10. Dừng lãnh đạo: đổi view. Giao dịch gửi tới ba nút còn lại trong lúc chưa có lãnh đạo.
{ V=$(vn 2); H=$(cb 2)
  echo "trước khi dừng: view $V, lãnh đạo là nút $(( V % 4 + 1 )), khối đã ghi $H"
  a=$(date +%s%3N); "$K/mang7.sh" dung $(( V % 4 + 1 )); sleep 1
  echo "dừng lãnh đạo; 1 giây sau gửi 4 giao dịch nhãn s tới ba nút còn lại:"
  S=""; for i in 1 2 3 4; do [ $i != $(( V % 4 + 1 )) ] && S="$S $i"; done
  gui "$(dc $S)" -n 4 -kt 100 -nhan s | tail -n +2
  C=$(echo $S | cut -d' ' -f1)
  while [ "$(vn $C)" = "$V" ]; do sleep 0.2; done; b=$(date +%s%3N)
  V2=$(vn $C); echo "nút $C chuyển sang view $V2 sau $((b - a)) ms; lãnh đạo mới là nút $(( V2 % 4 + 1 ))"
  while [ "$(cb $C)" = "$H" ]; do sleep 0.2; done; c=$(date +%s%3N)
  echo "khối đầu tiên của view mới được ghi sau $((c - a)) ms kể từ lúc dừng lãnh đạo:"
  k $C -tu $((H + 1)) -den $((H + 1)) | grep -v 'Deliver kết thúc'
  echo "nhật ký của nút $C:"
  grep -hE 'Heartbeat timeout|Starting view change|ViewChanged|Starting view with number|Changing to (leader|follower) role' "$D/log/o$C.log" | nk | tail -6 | sed 's/^/  /'
} > "$O/doi-view.txt"

# 11. Cuối cùng: loại giao dịch. Hai phong bì loại MESSAGE gửi tới các nút đang chạy. Phép thử này làm kẹt cụm.
{ S=""; for i in 1 2 3 4; do [ -e "$D/o$i.pid" ] && S="$S $i"; done; C=$(echo $S | cut -d' ' -f1)
  H=$(cb $C); V=$(vn $C); n0=$(wc -l < "$D/log/o$C.log")
  echo "trước: khối đã ghi $H, view $V; gửi 2 phong bì loại MESSAGE tới các nút$S:"
  gui "$(dc $S)" -n 2 -kt 100 -nhan m -loai message | tail -n +2
  sleep 3; echo "3 giây sau, gửi 5 giao dịch ENDORSER_TRANSACTION hợp lệ:"
  gui "$(dc $S)" -n 5 -kt 100 -nhan n | head -1
  sleep 30
  echo "33 giây sau: khối đã ghi $(cb $C), view $(vn $C), số yêu cầu trong hàng đợi $(so $C | grep -E '^consensus_smartbft_pool_count_of_elements\{' | grep -oE '[0-9]+$')"
  echo "số dòng 'bad proposal' trong nhật ký của nút $C: $(tail -n +$((n0 + 1)) "$D/log/o$C.log" | sach | grep -c 'bad proposal')"
  echo "cảnh báo trong nhật ký (mỗi loại một dòng):"
  tail -n +$((n0 + 1)) "$D/log/o$C.log" | sach | grep -E 'WARN' | grep -E 'not allowed|bad proposal|only endorser' \
    | sed -E 's/^[0-9-]+ [0-9:.]+ \+[0-9]+ [0-9a-f]+ [A-Z]+ \[[^]]*\] ([A-Za-z0-9.]+) -> /\1: /; s/ channel=.*//' | sort -u | fold -s -w 116 | sed 's/^/  /'
} > "$O/loai-message.txt"

if [ -z "${GIU:-}" ]; then "$K/mang7.sh" xoa; fi
ls -la "$O"
