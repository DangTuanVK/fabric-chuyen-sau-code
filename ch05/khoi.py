"""In các phần chính của giao dịch đầu tiên trong một khối đã giải mã bằng configtxlator, và tính lại
mã giao dịch từ nonce và creator. Dùng: python3 khoi.py <khối.json>"""
import base64, hashlib, json, sys

b = json.load(open(sys.argv[1]))
env = b["data"]["data"][0]
ch = env["payload"]["header"]["channel_header"]
sh = env["payload"]["header"]["signature_header"]
nonce = base64.b64decode(sh["nonce"])
c = sh["creator"]
# creator = SerializedIdentity{mspid (thẻ 1), id_bytes (thẻ 2)} mã hóa protobuf
def varint(n):
    out = b""
    while True:
        out += bytes([(n & 0x7F) | (0x80 if n > 0x7F else 0)]); n >>= 7
        if not n:
            return out
idb = base64.b64decode(c["id_bytes"]); msp = c["mspid"].encode()
creator = b"\x0a" + varint(len(msp)) + msp + b"\x12" + varint(len(idb)) + idb
print("loại:", ch["type"], " kênh:", ch["channel_id"], " giờ của người gửi:", ch["timestamp"])
print("tx_id trong khối:           ", ch["tx_id"])
print("SHA-256(nonce || creator):  ", hashlib.sha256(nonce + creator).hexdigest())
print(f"nonce {len(nonce)} byte, creator {len(creator)} byte (chứng thư PEM {len(idb)} byte), người gửi thuộc {c['mspid']}")
act = env["payload"]["data"]["actions"]
print("số hành động trong giao dịch:", len(act))
cap = act[0]["payload"]
print("đối số trong giao dịch:", [base64.b64decode(x).decode() for x in
      cap["chaincode_proposal_payload"]["input"]["chaincode_spec"]["input"]["args"]])
ea = cap["action"]
def msp_cua(b64):  # endorser là SerializedIdentity đã mã hóa: thẻ 1 là MSP ID
    raw = base64.b64decode(b64)
    return raw[2:2 + raw[1]].decode()
print("chứng thực:", ", ".join(f"{msp_cua(e['endorser'])} (chữ ký {len(base64.b64decode(e['signature']))} byte)" for e in ea["endorsements"]))
ext = ea["proposal_response_payload"]["extension"]
print("chaincode:", ext["chaincode_id"]["name"], ext["chaincode_id"]["version"], " response.status:", ext["response"]["status"],
      " payload:", base64.b64decode(ext["response"].get("payload") or "").decode())
for ns in ext["results"]["ns_rwset"]:
    rw = ns["rwset"]
    print(f"không gian tên {ns['namespace']}:")
    for r in rw.get("reads", []):
        v = r.get("version")
        print("   đọc ", r["key"], f"phiên bản ({v.get('block_num', '0')}, {v.get('tx_num', '0')})" if v else "phiên bản: không có")
    for w in rw.get("writes", []):
        print("   ghi ", w["key"], "=", base64.b64decode(w.get("value") or "").decode())
