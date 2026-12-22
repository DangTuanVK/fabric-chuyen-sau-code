#!/bin/bash
# Chương 7: cụm sắp thứ tự BFT bốn nút trên một máy, không có peer. Nút i (1..4) nghe ở cổng 17200 + 10i,
# cổng quản trị 17203 + 10i, cổng vận hành 17205 + 10i. Kênh kenh7 có cả bốn nút làm consenter.
# Dùng: source <fabric-tools>/env.sh && ./mang7.sh tao | chay <i>... | dung <i>... | thamgia <i> [khối] | pid <i> | xoa
# Biến ORDERER_BIN chọn tệp chạy; LOGSPEC_ORD chọn mức nhật ký.
set -eu
: "${FABRIC_TOOLS:?source fabric-tools/env.sh truoc}"
K=$(cd "$(dirname "$0")" && pwd)
D=$FABRIC_TOOLS/ch07
KENH=kenh7
oc() { echo "$D/crypto-config/ordererOrganizations/example.com/orderers/orderer$1.example.com"; }
lenh=${1:-}; shift || true
case "$lenh" in
tao)
  [ -e "$D" ] && { echo "$D da ton tai"; exit 1; }
  mkdir -p "$D/config" "$D/log" "$D/data"
  cp "$FABRIC_SRC"/sampleconfig/orderer.yaml "$FABRIC_SRC"/sampleconfig/core.yaml "$D/config/"
  cp "$K/configtx.yaml" "$D/"
  ( cd "$D" && cryptogen generate --config="$K/crypto-config.yaml" --output=crypto-config >/dev/null
    FABRIC_CFG_PATH=$D configtxgen -profile Kenh7 -outputBlock "$D/genesis.block" -channelID $KENH 2>/dev/null )
  ;;
chay)
  for i in "$@"; do
    ( OC=$(oc $i); c=$((17200 + 10 * i))
      export FABRIC_CFG_PATH=$D/config FABRIC_LOGGING_SPEC=${LOGSPEC_ORD:-info}
      export ORDERER_GENERAL_LISTENADDRESS=127.0.0.1 ORDERER_GENERAL_LISTENPORT=$c
      export ORDERER_GENERAL_LOCALMSPID=OrdererMSP ORDERER_GENERAL_LOCALMSPDIR=$OC/msp
      export ORDERER_GENERAL_TLS_ENABLED=true ORDERER_GENERAL_TLS_PRIVATEKEY=$OC/tls/server.key
      export ORDERER_GENERAL_TLS_CERTIFICATE=$OC/tls/server.crt ORDERER_GENERAL_TLS_ROOTCAS=$OC/tls/ca.crt
      export ORDERER_GENERAL_CLUSTER_CLIENTCERTIFICATE=$OC/tls/server.crt ORDERER_GENERAL_CLUSTER_CLIENTPRIVATEKEY=$OC/tls/server.key
      export ORDERER_GENERAL_CLUSTER_ROOTCAS=$OC/tls/ca.crt
      export ORDERER_GENERAL_BOOTSTRAPMETHOD=none ORDERER_CHANNELPARTICIPATION_ENABLED=true
      export ORDERER_FILELEDGER_LOCATION=$D/data/o$i
      export ORDERER_CONSENSUS_WALDIR=$D/data/o$i/etcdraft/wal ORDERER_CONSENSUS_SNAPDIR=$D/data/o$i/etcdraft/snap
      export ORDERER_OPERATIONS_LISTENADDRESS=127.0.0.1:$((c + 5)) ORDERER_ADMIN_LISTENADDRESS=127.0.0.1:$((c + 3))
      export ORDERER_METRICS_PROVIDER=prometheus
      nohup "${ORDERER_BIN:-orderer}" >> "$D/log/o$i.log" 2>&1 & echo $! > "$D/o$i.pid" )
  done
  ;;
dung)
  for i in "$@"; do
    f=$D/o$i.pid
    if [ -e "$f" ]; then kill -9 "$(cat "$f")" 2>/dev/null || true; rm -f "$f"; fi
  done
  ;;
thamgia)
  osnadmin channel join --channelID $KENH --config-block "${2:-$D/genesis.block}" -o 127.0.0.1:$((17203 + 10 * $1)) 2>&1 | tr -d '\n\t'; echo
  ;;
pid) cat "$D/o$1.pid" ;;
xoa)
  for f in "$D"/*.pid; do
    if [ -e "$f" ]; then kill -9 "$(cat "$f")" 2>/dev/null || true; rm -f "$f"; fi
  done
  sleep 1
  if [ -d "$D" ] && [ "$D" = "$FABRIC_TOOLS/ch07" ]; then rm -rf "$D"; fi
  ;;
*) echo "Dung: $0 tao | chay <i>... | dung <i>... | thamgia <i> [khoi] | pid <i> | xoa"; exit 1 ;;
esac
