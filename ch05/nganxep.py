"""Đọc các ngăn xếp lời gọi do peer-vet5 in ra nhật ký và in gọn từng ngăn xếp khác nhau.
Dùng: python3 nganxep.py <tệp nhật ký> <thư mục mã nguồn fabric> [tệp=dòng khai báo hàm ...]
Hai tệp bị chèn lệnh in lúc biên dịch có số dòng lệch; khung thuộc hai tệp đó được ghi bằng số dòng
khai báo hàm trong mã gốc."""
import re, sys

src = sys.argv[2]
GOC = {"core/handlers/endorsement/builtin/default_endorsement.go": "func (e *DefaultEndorsement) Endorse(",
       "core/ledger/kvledger/txmgmt/txmgr/tx_simulator.go": "func (s *txSimulator) SetState("}


for x in sys.argv[3:]:  # chương khác truyền thêm "tệp=dòng khai báo hàm" để thay bảng mặc định của chương 5
    if sys.argv[3:].index(x) == 0:
        GOC = {}
    t, f = x.split("=", 1)
    GOC[t] = f


def dong_goc(tep):
    for n, l in enumerate(open(f"{src}/{tep}"), 1):
        if l.startswith(GOC[tep]):
            return n


L = open(sys.argv[1], errors="replace").read().split("\n")
seen, i = [], 0
while i < len(L):
    if not L[i].startswith("goroutine "):
        i += 1
        continue
    fr, i = [], i + 1
    while i + 1 < len(L) and L[i].strip() and not L[i].startswith("\x1b") and not re.match(r"\d{4}-\d\d-\d\d ", L[i]):
        f, loc = L[i], L[i + 1].strip()
        tao = f.startswith("created by")
        f = (f[:f.rindex("(")] if f.endswith(")") else f).replace("github.com/hyperledger/fabric/", "")
        f = re.sub(r" in goroutine \d+$", "", f)
        loc = re.sub(r" \+0x[0-9a-f]+$", "", loc).replace(src + "/", "")
        if "runtime/debug" not in f and "/go/src/" not in loc and "vendor/" not in loc and "Interceptor" not in f:
            tep, dong = loc.split(":")[0], int(loc.split(":")[1])
            if tep in GOC:  # tệp bị chèn 2 dòng import ở đầu và 3 dòng in ngay sau dòng khai báo hàm
                d = dong_goc(tep)
                loc = f"{tep}:{dong - 2 if dong <= d + 2 else d if dong <= d + 5 else dong - 5}"
            fr.append((f, loc))
        i += 2
    if fr and tuple(fr) not in seen:
        seen.append(tuple(fr))
for n, st in enumerate(seen, 1):
    print(f"Ngăn xếp {n}:")
    for f, loc in st:
        print(f"  {f:<66} {loc}")
