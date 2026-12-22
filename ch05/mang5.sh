#!/bin/bash
# Chương 5: mạng thử một nút sắp thứ tự và ba peer (Org1, Org2, Org3), kênh kenh5; chaincode chạy dạng
# dịch vụ qua builder ngoài của chương 4 (../ch04/builder). Dùng: source <fabric-tools>/env.sh && ./mang5.sh tao|chay|dung|xoa
# Biến PEER_BIN chọn tệp chạy của peer; LOGSPEC_PEER chọn mức nhật ký; EXECUTETIMEOUT đặt thời hạn thực thi.
set -eu
: "${FABRIC_TOOLS:?source fabric-tools/env.sh truoc}"
K=$(cd "$(dirname "$0")" && pwd)
D=$FABRIC_TOOLS/ch05
KENH=kenh5
OC=$D/crypto-config/ordererOrganizations/example.com/orderers/orderer.example.com
pc() { echo "$D/crypto-config/peerOrganizations/org$1.example.com"; }
peer_env() {  # peer_env <số tổ chức>: biến môi trường chung cho tiến trình peer và lệnh peer
  local P; P=$(pc "$1"); local c=$((17041 + 10 * $1))
  export FABRIC_CFG_PATH=$D/config CORE_PEER_TLS_ENABLED=true CORE_PEER_LOCALMSPID=Org$1MSP
  export CORE_PEER_TLS_ROOTCERT_FILE=$P/peers/peer0.org$1.example.com/tls/ca.crt
  export CORE_PEER_ADDRESS=127.0.0.1:$c
}
case "${1:-}" in
tao)
  [ -e "$D" ] && { echo "$D da ton tai"; exit 1; }
  mkdir -p "$D/config" "$D/log" "$D/data"
  cp "$FABRIC_SRC"/sampleconfig/orderer.yaml "$D/config/"
  # core.yaml: thay builder ngoài mẫu bằng builder của sách
  sed -e "s#name: ccaas_builder#name: sach_ccaas#" -e "s#path: /opt/hyperledger/ccaas_builder#path: $K/../ch04/builder#" \
      "$FABRIC_SRC"/sampleconfig/core.yaml > "$D/config/core.yaml"
  cp "$K/configtx.yaml" "$D/"
  ( cd "$D" && cryptogen generate --config="$K/crypto-config.yaml" --output=crypto-config >/dev/null
    FABRIC_CFG_PATH=$D configtxgen -profile Kenh5 -outputBlock "$D/genesis.block" -channelID $KENH 2>/dev/null )
  ;;
chay)
  ( export FABRIC_CFG_PATH=$D/config FABRIC_LOGGING_SPEC=info
    export ORDERER_GENERAL_LISTENADDRESS=127.0.0.1 ORDERER_GENERAL_LISTENPORT=17050
    export ORDERER_GENERAL_LOCALMSPID=OrdererMSP ORDERER_GENERAL_LOCALMSPDIR=$OC/msp
    export ORDERER_GENERAL_TLS_ENABLED=true ORDERER_GENERAL_TLS_PRIVATEKEY=$OC/tls/server.key
    export ORDERER_GENERAL_TLS_CERTIFICATE=$OC/tls/server.crt ORDERER_GENERAL_TLS_ROOTCAS=$OC/tls/ca.crt
    export ORDERER_GENERAL_BOOTSTRAPMETHOD=none ORDERER_CHANNELPARTICIPATION_ENABLED=true
    export ORDERER_FILELEDGER_LOCATION=$D/data/orderer
    export ORDERER_CONSENSUS_WALDIR=$D/data/orderer/etcdraft/wal ORDERER_CONSENSUS_SNAPDIR=$D/data/orderer/etcdraft/snap
    export ORDERER_OPERATIONS_LISTENADDRESS=127.0.0.1:18443 ORDERER_ADMIN_LISTENADDRESS=127.0.0.1:17443
    nohup orderer > "$D/log/orderer.log" 2>&1 & echo $! > "$D/orderer.pid" )
  for i in 1 2 3; do
    ( peer_env $i; P=$(pc $i); c=$((17041 + 10 * i))
      export FABRIC_LOGGING_SPEC=${LOGSPEC_PEER:-info}
      export CORE_PEER_TLS_CERT_FILE=$P/peers/peer0.org$i.example.com/tls/server.crt
      export CORE_PEER_TLS_KEY_FILE=$P/peers/peer0.org$i.example.com/tls/server.key
      export CORE_PEER_ID=peer0.org$i.example.com CORE_PEER_LISTENADDRESS=127.0.0.1:$c
      export CORE_PEER_CHAINCODEADDRESS=127.0.0.1:$((c + 1)) CORE_PEER_CHAINCODELISTENADDRESS=127.0.0.1:$((c + 1))
      export CORE_PEER_GOSSIP_BOOTSTRAP=127.0.0.1:$c CORE_PEER_GOSSIP_EXTERNALENDPOINT=127.0.0.1:$c
      export CORE_OPERATIONS_LISTENADDRESS=127.0.0.1:$((18436 + 10 * i)) CORE_VM_ENDPOINT=
      export CORE_PEER_FILESYSTEMPATH=$D/data/peer$i CORE_LEDGER_SNAPSHOTS_ROOTDIR=$D/data/peer$i/snapshots
      export CORE_PEER_MSPCONFIGPATH=$P/peers/peer0.org$i.example.com/msp
      [ -n "${EXECUTETIMEOUT:-}" ] && export CORE_CHAINCODE_EXECUTETIMEOUT=$EXECUTETIMEOUT
      nohup "${PEER_BIN:-peer}" node start > "$D/log/peer$i.log" 2>&1 & echo $! > "$D/peer$i.pid" )
  done
  sleep 5
  if [ ! -e "$D/da-tham-gia" ]; then
    osnadmin channel join --channelID $KENH --config-block "$D/genesis.block" -o 127.0.0.1:17443 >/dev/null
    sleep 3
    for i in 1 2 3; do
      ( peer_env $i; export CORE_PEER_MSPCONFIGPATH=$(pc $i)/users/Admin@org$i.example.com/msp
        peer channel join -b "$D/genesis.block" >/dev/null 2>&1 )
    done
    touch "$D/da-tham-gia"
  fi
  ;;
dung)
  for f in "$D"/*.pid; do
    if [ -e "$f" ]; then kill "$(cat "$f")" 2>/dev/null || true; rm -f "$f"; fi
  done
  ;;
xoa)
  "$0" dung; sleep 1
  if [ -d "$D" ] && [ "$D" = "$FABRIC_TOOLS/ch05" ]; then rm -rf "$D"; fi
  ;;
*) echo "Dung: $0 tao|chay|dung|xoa"; exit 1 ;;
esac
