"""Chương 7: đọc ngăn xếp do orderer-vet7 in, giữ cả khung của thư viện SmartBFT (vendor), trim đường dẫn.
Dùng: python3 nganxep7.py <tệp nhật ký> <thư mục fabric>"""
import re, sys
src = sys.argv[2]
SB = "vendor/github.com/hyperledger-labs/SmartBFT/"
L = open(sys.argv[1], errors="replace").read().split("\n")
seen, i = [], 0
while i < len(L):
    if not L[i].startswith("goroutine "):
        i += 1; continue
    fr, i = [], i + 1
    while i + 1 < len(L) and L[i].strip() and not L[i].startswith("\x1b") and not re.match(r"\d{4}-\d\d-\d\d ", L[i]):
        f, loc = L[i], L[i + 1].strip()
        f = (f[:f.rindex("(")] if f.endswith(")") else f)
        loc = re.sub(r" \+0x[0-9a-f]+.*$", "", loc).replace(src + "/", "")
        if "runtime/debug" in f or "/usr/" in loc or "/go/" in loc.split(":")[0] or "runtime." in f or "Interceptor" in f:
            i += 2; continue
        f = f.replace("github.com/hyperledger/fabric/", "").replace("github.com/hyperledger-labs/SmartBFT/", "SB/")
        loc = loc.replace(SB, "SB/")
        # bỏ hai dòng chèn (import + debug ở các tệp bị overlay): chỉ nhận khung trong mã nguồn thật
        fr.append((f, loc))
        i += 2
    if fr and tuple(fr) not in seen:
        seen.append(tuple(fr))
for n, st in enumerate(seen, 1):
    print(f"Ngăn xếp {n}:")
    for f, loc in st:
        print(f"  {f:<62} {loc}")
