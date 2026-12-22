#!/bin/bash
# Chương 11: dịch vụ vận hành, channel participation và hạn chứng thư trên mạng thử một nút sắp thứ tự,
# một peer (code/mangthu/mang.sh, dữ liệu riêng ở $FABRIC_TOOLS/ch11). Không cần Fabric CA: chứng thư
# ngắn hạn của client được ký bằng khóa CA của Org1 do cryptogen sinh, qua openssl.
# Dùng: source <fabric-tools>/env.sh && ./chay.sh      (khoảng 2 phút; kết quả ở ket-qua/)
set -u
: "${FABRIC_TOOLS:?source fabric-tools/env.sh truoc}"
K=$(cd "$(dirname "$0")" && pwd); O=$K/ket-qua; mkdir -p "$O"
GOC=$FABRIC_TOOLS; export FABRIC_TOOLS=$GOC/ch11          # mang.sh đặt dữ liệu ở $FABRIC_TOOLS/mangthu
D=$FABRIC_TOOLS/mangthu; KENH=mangthu; M=$K/../mangthu/mang.sh; mkdir -p "$FABRIC_TOOLS"
OC=$D/crypto-config/ordererOrganizations/example.com/orderers/orderer.example.com
PC=$D/crypto-config/peerOrganizations/org1.example.com
TAM=${TMPDIR:-/tmp}/ch11; mkdir -p "$TAM"
export FABRIC_LOGGING_SPEC=info:grpc=error
s() { sed -E 's/\x1b\[[0-9;]*m//g; s/^[0-9-]+ [0-9:.]+ \+[0-9]+ [0-9a-f]+ ([A-Z]+) \[([^]]*)\] [A-Za-z0-9.]+ -> /\1 [\2] /' | fold -s -w 116; }

# 0. Công cụ sachhan (sachgw đã có từ chương 5)
echo "{\"Replace\":{\"$FABRIC_SRC/sachhan/main.go\":\"$K/congcu/main.go\"}}" > "$TAM/ov.json"
( cd "$FABRIC_SRC" && go build -overlay "$TAM/ov.json" -o "$GOC/bin/sachhan" ./sachhan ) || exit 1

# 1. Dựng mạng, bật đo lường Prometheus ở cả hai nút
"$M" xoa >/dev/null 2>&1; "$M" tao >/dev/null 2>&1
CORE_METRICS_PROVIDER=prometheus ORDERER_METRICS_PROVIDER=prometheus "$M" chay > "$TAM/chay.log" 2>&1
sleep 4

# 2. Nhật ký theo dõi hạn chứng thư lúc khởi động (logger certmonitor)
{ echo "== peer"; grep certmonitor "$D/log/peer0.log" | s; echo "== nút sắp thứ tự"; grep certmonitor "$D/log/orderer.log" | s; } > "$O/certmonitor.txt"

# 3. Dịch vụ vận hành: peer ở 18446, nút sắp thứ tự ở 18443 (không bật TLS trên mạng thử)
c() { curl -s -m 5 -w '  [HTTP %{http_code}]\n' "$@"; }
{ echo "== GET peer /healthz";  c http://127.0.0.1:18446/healthz
  echo "== GET peer /version";  c http://127.0.0.1:18446/version
  echo "== GET peer /logspec";  c http://127.0.0.1:18446/logspec
  echo "== PUT peer /logspec {\"spec\":\"gossip=debug:info\"}"; c -X PUT -d '{"spec":"gossip=debug:info"}' http://127.0.0.1:18446/logspec
  echo "== GET peer /logspec";  c http://127.0.0.1:18446/logspec
  echo "== GET nút sắp thứ tự /healthz"; c http://127.0.0.1:18443/healthz
} > "$O/vanhanh.txt"
{ echo "== peer /metrics (trích)"; curl -s http://127.0.0.1:18446/metrics | grep -E '^(ledger_blockchain_height|fabric_version|ledger_transaction_count|gossip_membership_total_peers_known)' 
  echo "== nút sắp thứ tự /metrics (trích)"; curl -s http://127.0.0.1:18443/metrics | grep -E '^(consensus_etcdraft_(is_leader|cluster_size|committed_block_number|active_nodes)|participation_(status|consensus_relation)|fabric_version)'
  echo "== số dòng đo lường"; echo "peer: $(curl -s http://127.0.0.1:18446/metrics | grep -vc '^#')  nút sắp thứ tự: $(curl -s http://127.0.0.1:18443/metrics | grep -vc '^#')"
} > "$O/metrics.txt"

# 4. Channel participation qua osnadmin (cổng quản trị 17443, không TLS trên mạng thử)
a() { echo "\$ osnadmin $*"; osnadmin "$@" -o 127.0.0.1:17443 2>&1; }
{ a channel list; a channel list --channelID $KENH
  a channel join --channelID $KENH --config-block "$D/genesis.block"
  a channel remove --channelID khongco
} > "$O/osnadmin.txt"

# 5. Chứng thư client ngắn hạn: ký bằng khóa CA của Org1, có hiệu lực 60 giây
H=$TAM/han; rm -rf "$H"; mkdir -p "$H/msp/signcerts" "$H/msp/keystore" "$H/msp/cacerts"
U=$PC/users/User1@org1.example.com/msp
cp "$U/cacerts/"* "$H/msp/cacerts/"; cp "$U/config.yaml" "$H/msp/"
openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$H/msp/keystore/han_sk" 2>/dev/null
openssl req -new -key "$H/msp/keystore/han_sk" -subj "/C=US/ST=California/L=San Francisco/OU=client/CN=han@org1.example.com" -out "$H/han.csr"
printf 'keyUsage=critical,digitalSignature\nbasicConstraints=critical,CA:FALSE\nauthorityKeyIdentifier=keyid\n' > "$H/ext"
HET=$(( $(date +%s) + 60 ))
openssl x509 -req -in "$H/han.csr" -CA "$PC/ca/ca.org1.example.com-cert.pem" -CAkey "$PC/ca/priv_sk" -CAcreateserial \
  -not_after "$(date -u -d @$HET +%Y%m%d%H%M%SZ)" -extfile "$H/ext" -out "$H/msp/signcerts/han-cert.pem" 2>/dev/null
PT=$PC/peers/peer0.org1.example.com/tls/ca.crt; OT=$OC/tls/ca.crt
export SACH_MSPID=Org1MSP SACH_MSPDIR=$H/msp
gp() { sachgw chungthuc -peer 127.0.0.1:17051 -ca "$PT" -i "$1" 2>&1 | grep -vE '^ProcessProposal' | cut -c1-230; }
go_() { sachhan gui -ord 127.0.0.1:17050 -ca "$OT" -i "$1" 2>&1; }
{ echo "== chứng thư của client"; openssl x509 -in "$H/msp/signcerts/han-cert.pem" -noout -subject -dates | sed 's/^/  /'
  sachgw denghi -kenh $KENH -cc qscc -o "$H/p.bin" GetChainInfo $KENH > /dev/null 2>&1
  sachhan tao -kenh $KENH -o "$H/e.bin" > /dev/null 2>&1
  echo "== còn hạn (còn $(( HET - $(date +%s) )) giây): gửi đề nghị tới peer"; gp "$H/p.bin"
  echo "== còn hạn: gửi phong bì tới nút sắp thứ tự"; go_ "$H/e.bin"
  sleep $(( HET - $(date +%s) + 3 ))
  echo "== hết hạn được $(( $(date +%s) - HET )) giây: gửi lại đúng đề nghị đã ký"; gp "$H/p.bin"
  echo "== hết hạn: gửi lại đúng phong bì đã ký"; go_ "$H/e.bin"
  echo "== hết hạn: ký một đề nghị mới ở phía client"; sachgw denghi -kenh $KENH -cc qscc -o "$H/p2.bin" GetChainInfo $KENH 2>&1 | cut -c1-200
} > "$O/hethan.txt"

# 6. Cửa sổ thời gian: đề nghị của một danh tính còn hạn nhưng dấu thời gian lùi 20 phút
export SACH_MSPDIR=$U
{ echo "== dấu thời gian lùi 20 phút (peer.authentication.timewindow = 15m)"
  sachgw denghi -kenh $KENH -cc qscc -o "$H/p3.bin" -lech 20m GetChainInfo $KENH > /dev/null 2>&1; gp "$H/p3.bin"
  echo "== dấu thời gian lùi 10 phút"
  sachgw denghi -kenh $KENH -cc qscc -o "$H/p4.bin" -lech 10m GetChainInfo $KENH > /dev/null 2>&1; gp "$H/p4.bin"
} > "$O/cuaso.txt"

# 7. Dọn
"$M" xoa >/dev/null 2>&1
for f in certmonitor vanhanh metrics osnadmin hethan cuaso; do echo "##### $f"; cat "$O/$f.txt"; done
