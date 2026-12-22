#!/bin/bash
# Chương 1: dựng mạng thử từ đầu, ghi lại các mốc khởi động, cổng lắng nghe, dịch vụ vận hành,
# khả năng của kênh, và phản ứng của nút sắp thứ tự trước một khả năng lạ.
# Dùng: source <fabric-tools>/env.sh && ./chay.sh      (kết quả ở ket-qua/)
set -eu
: "${FABRIC_TOOLS:?source fabric-tools/env.sh truoc}"
K=$(cd "$(dirname "$0")" && pwd); M=$K/../mangthu; D=$FABRIC_TOOLS/mangthu; O=$K/ket-qua
sach() { sed -E 's/\x1b\[[0-9;]*m//g'; }

"$M/mang.sh" xoa; "$M/mang.sh" tao >/dev/null 2>&1; "$M/mang.sh" chay >/dev/null 2>&1
sleep 8   # chờ Raft bầu lãnh đạo (ElectionTick 10 x TickInterval 500 ms)

{ peer version; echo; orderer version; } | grep -vE '^ *(OS/Arch|Go version|Chaincode|Base Docker|Docker Namespace)' > "$O/phien-ban.txt"

# Các mốc khởi động: giữ giờ, tên hàm và thông điệp.
moc() { sach < "$1" | grep -E "$2" | sed -E 's/^[0-9-]+ ([0-9:.]+) \+[0-9]+ [0-9a-f]+ INFO \[[^]]*\] /\1  /' | cut -c1-150; }
moc "$D/log/peer0.log" 'serve -> (Starting peer:|Starting peer with TLS|Deployed system chaincodes|Discovery service activated|Starting peer with Gateway|Started peer with ID)|DeploySysCC|JoinChain|Created channel|Joining gossip network' > "$O/moc-peer.txt"
moc "$D/log/orderer.log" 'Starting orderer with TLS|Starting without a system channel|Beginning to serve requests|JoinChannel|Starting Raft node|became leader|Raft leader changed|Start accepting requests' > "$O/moc-orderer.txt"

{ for n in orderer peer0; do pid=$(cat "$D/$n.pid"); echo "$n:"; ss -ltnp 2>/dev/null | grep "pid=$pid," | awk '{print "  " $4}' | sort; done; } > "$O/cong.txt"

{ echo "peer /healthz:    $(curl -s 127.0.0.1:18446/healthz | sed -E 's/,"time":"[^"]*"//')"
  echo "peer /version:    $(curl -s 127.0.0.1:18446/version)"
  echo "orderer /healthz: $(curl -s 127.0.0.1:18443/healthz | sed -E 's/,"time":"[^"]*"//')"
  echo "orderer /version: $(curl -s 127.0.0.1:18443/version)"
  echo "orderer /participation/v1/channels: $(curl -s 127.0.0.1:17443/participation/v1/channels)"; } > "$O/van-hanh.txt"

configtxlator proto_decode --type common.Block --input "$D/genesis.block" --output "$D/genesis.json"
python3 - "$D/genesis.json" > "$O/kha-nang.txt" <<'PY'
import json, sys
g = json.load(open(sys.argv[1]))["data"]["data"][0]["payload"]["data"]["config"]["channel_group"]
def kn(node): return ", ".join(sorted(node["values"]["Capabilities"]["value"]["capabilities"]))
print("/Channel/Capabilities:            ", kn(g))
print("/Channel/Orderer/Capabilities:    ", kn(g["groups"]["Orderer"]))
print("/Channel/Application/Capabilities:", kn(g["groups"]["Application"]))
print("ConsensusType:", g["groups"]["Orderer"]["values"]["ConsensusType"]["value"]["type"])
PY

# Khả năng lạ: kênh thứ hai có thêm khả năng Channel "V9_9" mà tệp chạy v3.1.5 không có.
L=$D/la; rm -rf "$L"; mkdir -p "$L"; ln -s "$D/crypto-config" "$L/crypto-config"
sed 's/^    V3_0: true$/    V3_0: true\n    V9_9: true/' "$M/configtx.yaml" > "$L/configtx.yaml"
FABRIC_CFG_PATH=$L configtxgen -profile MangThuRaft -outputBlock "$L/genesis.block" -channelID kenhla >/dev/null 2>&1
{ echo '$ osnadmin channel join --channelID kenhla --config-block genesis.block'
  osnadmin channel join --channelID kenhla --config-block "$L/genesis.block" -o 127.0.0.1:17443 2>&1 || true; } > "$O/kha-nang-la.txt"

"$M/mang.sh" dung
for f in "$O"/*.txt; do echo "== $(basename "$f")"; cat "$f"; done
