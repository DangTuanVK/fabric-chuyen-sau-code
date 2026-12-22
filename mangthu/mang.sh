#!/bin/bash
# Mạng thử nhỏ nhất của sách: một nút sắp thứ tự (Raft), một peer, chạy bằng tiến trình thường,
# chỉ nghe trên 127.0.0.1. Dữ liệu nằm ở $FABRIC_TOOLS/mangthu, không nằm trong kho sách.
# Dùng: source <fabric-tools>/env.sh && ./mang.sh tao|chay|dung|xoa|trangthai
set -eu
: "${FABRIC_TOOLS:?source fabric-tools/env.sh truoc}"
K=$(cd "$(dirname "$0")" && pwd)
D=$FABRIC_TOOLS/mangthu
KENH=mangthu
OC=$D/crypto-config/ordererOrganizations/example.com/orderers/orderer.example.com
PC=$D/crypto-config/peerOrganizations/org1.example.com

moitruong_peer() {
  export FABRIC_CFG_PATH=$D/config CORE_PEER_TLS_ENABLED=true
  export CORE_PEER_TLS_CERT_FILE=$PC/peers/peer0.org1.example.com/tls/server.crt
  export CORE_PEER_TLS_KEY_FILE=$PC/peers/peer0.org1.example.com/tls/server.key
  export CORE_PEER_TLS_ROOTCERT_FILE=$PC/peers/peer0.org1.example.com/tls/ca.crt
  export CORE_PEER_ID=peer0.org1.example.com CORE_PEER_LOCALMSPID=Org1MSP
  export CORE_PEER_ADDRESS=127.0.0.1:17051 CORE_PEER_LISTENADDRESS=127.0.0.1:17051
  export CORE_PEER_CHAINCODEADDRESS=127.0.0.1:17052 CORE_PEER_CHAINCODELISTENADDRESS=127.0.0.1:17052
  export CORE_PEER_GOSSIP_BOOTSTRAP=127.0.0.1:17051 CORE_PEER_GOSSIP_EXTERNALENDPOINT=127.0.0.1:17051
  export CORE_OPERATIONS_LISTENADDRESS=127.0.0.1:18446
  export CORE_PEER_FILESYSTEMPATH=$D/data/peer0 CORE_LEDGER_SNAPSHOTS_ROOTDIR=$D/data/peer0/snapshots
  export CORE_VM_ENDPOINT=   # không dùng Docker
}

case "${1:-}" in
tao)
  [ -e "$D" ] && { echo "$D da ton tai; chay './mang.sh xoa' truoc"; exit 1; }
  mkdir -p "$D/config" "$D/log" "$D/data"
  cp "$FABRIC_SRC"/sampleconfig/core.yaml "$FABRIC_SRC"/sampleconfig/orderer.yaml "$D/config/"
  cp "$K/configtx.yaml" "$D/"
  ( cd "$D" && cryptogen generate --config="$K/crypto-config.yaml" --output=crypto-config
    FABRIC_CFG_PATH=$D configtxgen -profile MangThuRaft -outputBlock "$D/genesis.block" -channelID $KENH )
  ;;
chay)
  ( export FABRIC_CFG_PATH=$D/config
    export ORDERER_GENERAL_LISTENADDRESS=127.0.0.1 ORDERER_GENERAL_LISTENPORT=17050
    export ORDERER_GENERAL_LOCALMSPID=OrdererMSP ORDERER_GENERAL_LOCALMSPDIR=$OC/msp
    export ORDERER_GENERAL_TLS_ENABLED=true ORDERER_GENERAL_TLS_PRIVATEKEY=$OC/tls/server.key
    export ORDERER_GENERAL_TLS_CERTIFICATE=$OC/tls/server.crt ORDERER_GENERAL_TLS_ROOTCAS=$OC/tls/ca.crt
    export ORDERER_GENERAL_BOOTSTRAPMETHOD=none ORDERER_CHANNELPARTICIPATION_ENABLED=true
    export ORDERER_FILELEDGER_LOCATION=$D/data/orderer
    export ORDERER_CONSENSUS_WALDIR=$D/data/orderer/etcdraft/wal ORDERER_CONSENSUS_SNAPDIR=$D/data/orderer/etcdraft/snap
    export ORDERER_OPERATIONS_LISTENADDRESS=127.0.0.1:18443 ORDERER_ADMIN_LISTENADDRESS=127.0.0.1:17443
    nohup orderer > "$D/log/orderer.log" 2>&1 & echo $! > "$D/orderer.pid" )
  ( moitruong_peer; export CORE_PEER_MSPCONFIGPATH=$PC/peers/peer0.org1.example.com/msp
    nohup peer node start > "$D/log/peer0.log" 2>&1 & echo $! > "$D/peer0.pid" )
  sleep 5
  if [ ! -e "$D/da-tham-gia" ]; then
    osnadmin channel join --channelID $KENH --config-block "$D/genesis.block" -o 127.0.0.1:17443
    sleep 3
    ( moitruong_peer; export CORE_PEER_MSPCONFIGPATH=$PC/users/Admin@org1.example.com/msp
      peer channel join -b "$D/genesis.block" )
    touch "$D/da-tham-gia"
  fi
  ;;
trangthai)
  osnadmin channel list --channelID $KENH -o 127.0.0.1:17443
  ( moitruong_peer; export CORE_PEER_MSPCONFIGPATH=$PC/users/Admin@org1.example.com/msp
    peer channel getinfo -c $KENH )
  ;;
dung)
  for f in "$D"/orderer.pid "$D"/peer0.pid; do
    if [ -e "$f" ]; then kill "$(cat "$f")" 2>/dev/null || true; rm -f "$f"; fi
  done
  ;;
xoa)
  "$0" dung
  sleep 1
  if [ -d "$D" ] && [ "$D" = "$FABRIC_TOOLS/mangthu" ]; then rm -rf "$D"; fi
  ;;
*) echo "Dung: $0 tao|chay|dung|xoa|trangthai"; exit 1 ;;
esac
