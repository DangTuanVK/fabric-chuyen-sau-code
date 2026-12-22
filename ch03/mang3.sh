#!/bin/bash
# Chương 3: mạng thử một nút sắp thứ tự, một peer (Org1), kênh kenh3 có ba tổ chức peer.
# Dùng: source <fabric-tools>/env.sh && ./mang3.sh tao|chay|dung|xoa
# Biến ORDERER_BIN, PEER_BIN chọn tệp chạy (mặc định orderer, peer); LOGSPEC chọn mức nhật ký.
set -eu
: "${FABRIC_TOOLS:?source fabric-tools/env.sh truoc}"
K=$(cd "$(dirname "$0")" && pwd)
D=$FABRIC_TOOLS/ch03
KENH=kenh3
OC=$D/crypto-config/ordererOrganizations/example.com/orderers/orderer.example.com
PC=$D/crypto-config/peerOrganizations/org1.example.com
case "${1:-}" in
tao)
  [ -e "$D" ] && { echo "$D da ton tai"; exit 1; }
  mkdir -p "$D/config" "$D/log" "$D/data"
  cp "$FABRIC_SRC"/sampleconfig/core.yaml "$FABRIC_SRC"/sampleconfig/orderer.yaml "$D/config/"
  cp "$K/configtx.yaml" "$D/"
  ( cd "$D" && cryptogen generate --config="$K/crypto-config.yaml" --output=crypto-config >/dev/null
    FABRIC_CFG_PATH=$D configtxgen -profile Kenh3 -outputBlock "$D/genesis.block" -channelID $KENH 2>/dev/null )
  ;;
chay)
  ( export FABRIC_CFG_PATH=$D/config FABRIC_LOGGING_SPEC=${LOGSPEC:-info}
    export ORDERER_GENERAL_LISTENADDRESS=127.0.0.1 ORDERER_GENERAL_LISTENPORT=17050
    export ORDERER_GENERAL_LOCALMSPID=OrdererMSP ORDERER_GENERAL_LOCALMSPDIR=$OC/msp
    export ORDERER_GENERAL_TLS_ENABLED=true ORDERER_GENERAL_TLS_PRIVATEKEY=$OC/tls/server.key
    export ORDERER_GENERAL_TLS_CERTIFICATE=$OC/tls/server.crt ORDERER_GENERAL_TLS_ROOTCAS=$OC/tls/ca.crt
    export ORDERER_GENERAL_BOOTSTRAPMETHOD=none ORDERER_CHANNELPARTICIPATION_ENABLED=true
    export ORDERER_FILELEDGER_LOCATION=$D/data/orderer
    export ORDERER_CONSENSUS_WALDIR=$D/data/orderer/etcdraft/wal ORDERER_CONSENSUS_SNAPDIR=$D/data/orderer/etcdraft/snap
    export ORDERER_OPERATIONS_LISTENADDRESS=127.0.0.1:18443 ORDERER_ADMIN_LISTENADDRESS=127.0.0.1:17443
    nohup "${ORDERER_BIN:-orderer}" > "$D/log/orderer.log" 2>&1 & echo $! > "$D/orderer.pid" )
  ( export FABRIC_CFG_PATH=$D/config FABRIC_LOGGING_SPEC=info CORE_PEER_TLS_ENABLED=true
    export CORE_PEER_TLS_CERT_FILE=$PC/peers/peer0.org1.example.com/tls/server.crt
    export CORE_PEER_TLS_KEY_FILE=$PC/peers/peer0.org1.example.com/tls/server.key
    export CORE_PEER_TLS_ROOTCERT_FILE=$PC/peers/peer0.org1.example.com/tls/ca.crt
    export CORE_PEER_ID=peer0.org1.example.com CORE_PEER_LOCALMSPID=Org1MSP
    export CORE_PEER_ADDRESS=127.0.0.1:17051 CORE_PEER_LISTENADDRESS=127.0.0.1:17051
    export CORE_PEER_CHAINCODEADDRESS=127.0.0.1:17052 CORE_PEER_CHAINCODELISTENADDRESS=127.0.0.1:17052
    export CORE_PEER_GOSSIP_BOOTSTRAP=127.0.0.1:17051 CORE_PEER_GOSSIP_EXTERNALENDPOINT=127.0.0.1:17051
    export CORE_OPERATIONS_LISTENADDRESS=127.0.0.1:18446 CORE_VM_ENDPOINT=
    export CORE_PEER_FILESYSTEMPATH=$D/data/peer0 CORE_LEDGER_SNAPSHOTS_ROOTDIR=$D/data/peer0/snapshots
    export CORE_PEER_MSPCONFIGPATH=$PC/peers/peer0.org1.example.com/msp
    nohup "${PEER_BIN:-peer}" node start > "$D/log/peer0.log" 2>&1 & echo $! > "$D/peer0.pid" )
  sleep 5
  if [ ! -e "$D/da-tham-gia" ]; then
    osnadmin channel join --channelID $KENH --config-block "$D/genesis.block" -o 127.0.0.1:17443 >/dev/null
    sleep 3
    ( export FABRIC_CFG_PATH=$D/config CORE_PEER_TLS_ENABLED=true CORE_PEER_LOCALMSPID=Org1MSP CORE_PEER_ADDRESS=127.0.0.1:17051
      export CORE_PEER_TLS_ROOTCERT_FILE=$PC/peers/peer0.org1.example.com/tls/ca.crt
      export CORE_PEER_MSPCONFIGPATH=$PC/users/Admin@org1.example.com/msp
      peer channel join -b "$D/genesis.block" >/dev/null 2>&1 )
    touch "$D/da-tham-gia"
  fi
  ;;
dung)
  for f in "$D"/orderer.pid "$D"/peer0.pid; do
    if [ -e "$f" ]; then kill "$(cat "$f")" 2>/dev/null || true; rm -f "$f"; fi
  done
  ;;
xoa)
  "$0" dung; sleep 1
  if [ -d "$D" ] && [ "$D" = "$FABRIC_TOOLS/ch03" ]; then rm -rf "$D"; fi
  ;;
*) echo "Dung: $0 tao|chay|dung|xoa"; exit 1 ;;
esac
