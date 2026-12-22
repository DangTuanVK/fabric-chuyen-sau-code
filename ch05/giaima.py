"""Giải mã hai ProposalResponsePayload (base64) trong thông báo lỗi của CreateSignedTx và in từng byte
của tập đọc, tập ghi thuộc không gian tên của chaincode. Dùng: python3 giaima.py <lech-phien-ban.txt> <tên chaincode>"""
import base64, hashlib, re, sys


def truong(b):
    """Tách một thông điệp protobuf thành danh sách (số thẻ, kiểu dây, giá trị)."""
    i, out = 0, []
    while i < len(b):
        k = b[i]; i += 1
        tag, wt = k >> 3, k & 7
        if wt == 0:
            v = 0; s = 0
            while True:
                v |= (b[i] & 0x7F) << s; s += 7; i += 1
                if b[i - 1] < 0x80:
                    break
            out.append((tag, wt, v))
        else:
            n = b[i]; i += 1
            if n >= 0x80:
                n = (n & 0x7F) | (b[i] << 7); i += 1
            out.append((tag, wt, b[i:i + n])); i += n
    return out


def lay(b, tag):
    return [v for t, _, v in truong(b) if t == tag]


txt = "".join(open(sys.argv[1]).read().split())
hai = re.findall(r"'([A-Za-z0-9+/=]{100,})'", txt)
ten = sys.argv[2].encode()
ds = []
for nhan, s in zip(("peer của Org2 (đọc sau)", "peer của Org1 (đọc trước)"), hai):
    prp = base64.b64decode(s)
    action = lay(prp, 2)[0]                 # ProposalResponsePayload.extension = ChaincodeAction
    results = lay(action, 1)[0]             # ChaincodeAction.results = TxReadWriteSet
    for ns in lay(results, 2):              # TxReadWriteSet.ns_rwset
        if lay(ns, 1)[0] == ten:
            kv = lay(ns, 2)[0]              # NsReadWriteSet.rwset = KVRWSet
    ds.append((nhan, prp, kv))
for nhan, prp, kv in reversed(ds):
    print(f"{nhan}: ProposalResponsePayload {len(prp)} byte, SHA-256 {hashlib.sha256(prp).hexdigest()[:16]}...")
    print(f"  KVRWSet của {ten.decode()}, {len(kv)} byte:")
    for t, _, v in truong(kv):
        print(f"    {'reads ' if t == 1 else 'writes'} {t << 3 | 2:02x} {len(v):02x} | {v.hex(' ')}")
a, b = ds[1][1], ds[0][1]
khac = [i for i in range(min(len(a), len(b))) if a[i] != b[i]]
print(f"hai payload cùng dài {len(a)} byte, khác nhau ở {len(khac)} byte, tại vị trí {khac} (đếm từ 0): {a[khac[0]]:02x} và {b[khac[0]]:02x}")
