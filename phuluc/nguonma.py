"""Gắn nguồn cho các khối mã trích trong 12 chương: tìm mỗi khối minted (go, protobuf,
yaml) trong các kho mã ở đúng phiên bản của sách và chèn ngay sau khối một dòng

    \\nguonma{kho}{đường dẫn}{dòng bắt đầu}

Chạy từ thư mục gốc của sách:

    python3 code/phuluc/nguonma.py          # chèn hoặc cập nhật
    python3 code/phuluc/nguonma.py --kiem   # chỉ báo cáo, không sửa tệp

Chương trình xóa các dòng \\nguonma cũ trước khi chèn, nên chạy lại được sau khi đổi phiên
bản Fabric hoặc sửa nội dung chương. Khối không tìm được nguồn được liệt kê ở cuối."""
import collections, glob, os, re, sys

CHECK = "--kiem" in sys.argv
E = "code-fabric"
# kho -> (thư mục gốc, mẫu tệp, các tiền tố bỏ qua)
REPOS = {
    "fabric": (f"{E}/fabric", ["**/*.go", "sampleconfig/*.yaml"], ("integration/",)),
    "protos": (f"{E}/fabric-protos", ["**/*.proto"], ()),
    "ccgo": (f"{E}/fabric-chaincode-go", ["**/*.go"], ()),
    "capi": (f"{E}/fabric-contract-api-go", ["**/*.go"], ()),
    "gw": (f"{E}/fabric-gateway", ["pkg/**/*.go"], ()),
    "ca": (f"{E}/fabric-ca", ["**/*.go"], ("vendor/",)),
    "samples": (f"{E}/fabric-samples", ["**/*.go"], ()),
}
# Các kho chỉ dùng qua bảng TAY, \\nguonalg hoặc \\nguondn, không dò tự động.
KHAC = {"rfcs": f"{E}/fabric-rfcs", "fabx": f"{E}/fabric-x"}
LANG_REPOS = {"go": ("fabric", "ccgo", "capi", "gw", "ca", "samples"), "protobuf": ("protos",), "yaml": ("fabric",)}
THANG = ("python", "yaml")  # ngôn ngữ dùng # làm chú thích


def norm(line, lang):
    """Chuẩn hóa một dòng mã: bỏ chú thích cuối dòng và khoảng trắng thừa."""
    s = line.replace("\t", " ")
    cut = "#" if lang in THANG else "//"
    i = s.find(cut)
    if i >= 0 and (lang not in THANG or s[:i].count('"') % 2 == 0):
        s = s[:i]
    return re.sub(r"\s+", " ", s).strip()


def significant(s):
    if s.startswith(("pragma ", "package ", "import ")) or "SPDX-License" in s:
        return False  # dòng khuôn mẫu, tệp nào cũng có
    return len(s) >= 10 and "..." not in s and not re.fullmatch(r"[{}()\[\];, ]*", s)


index = collections.defaultdict(lambda: collections.defaultdict(list))  # kho -> dòng -> [(tệp, số dòng)]
for repo, (root, pats, skip) in REPOS.items():
    for pat in pats:
        for path in glob.glob(f"{root}/{pat}", recursive=True):
            rel = path[len(root) + 1:]
            if rel.startswith(skip) or rel.endswith("_test.go"):
                continue
            lang = "yaml" if rel.endswith((".yaml", ".py")) else "go"
            try:
                lines = open(path, encoding="utf8").read().split("\n")
            except UnicodeDecodeError:
                continue
            for n, line in enumerate(lines, 1):
                s = norm(line, lang)
                if significant(s):
                    index[repo][s].append((rel, n))


def locate(block, lang):
    sig = [s for s in (norm(l, lang) for l in block) if significant(s)]
    if len(sig) < 2:
        return None, sig
    best = None
    for repo in LANG_REPOS[lang]:
        idx = index[repo]
        per_file = collections.Counter()
        for s in sorted(set(sig)):  # thứ tự cố định, để các lần chạy cho cùng kết quả
            for f in sorted({f for f, _ in idx.get(s, [])}, key=lambda f: (f.startswith("vendor/"), f)):
                per_file[f] += 1
        for f, cnt in per_file.most_common(3):
            # vị trí bắt đầu: lần xuất hiện của dòng khớp đầu tiên có nhiều dòng sau đó nằm gần nhất
            first = next(s for s in sig if any(g == f for g, _ in idx.get(s, [])))
            cand = [n for g, n in idx[first] if g == f]
            others = [[n for g, n in idx.get(s, []) if g == f] for s in set(sig)]
            score, start = max((sum(any(p <= n <= p + 400 for n in o) for o in others), -p) for p in cand)
            key = (score, repo == LANG_REPOS[lang][0])
            if best is None or key > best[0]:
                best = (key, repo, f, -start, score)
    if best is None:
        return None, sig
    _, repo, f, start, score = best
    if score < max(2, (len(set(sig)) + 1) // 2):
        return None, sig
    return (repo, f, start, score, len(set(sig))), sig


# Khối bị rút gọn, ngắt dòng lại, hoặc có dòng đầu quá ngắn để dò tự động:
# (chương, đoạn văn bản có trong khối) -> [(kho, tệp, dấu hiệu, độ dời so với dòng chứa dấu hiệu)].
TAY = {
    (2, "type BCCSP interface {"): [("fabric", "vendor/github.com/hyperledger/fabric-lib-go/bccsp/bccsp.go", "type BCCSP interface {", 0)],
    (1, "// start the peer server"): [("fabric", "internal/peer/node/start.go", "// start the peer server", 0)],
    (1, "registrar := multichannel.NewRegistrar("): [("fabric", "orderer/common/server/main.go", "registrar := multichannel.NewRegistrar(", 0)],
    (4, "func (h *Handler) handleTransaction(msg"): [("ccgo", "shim/handler.go", "func (h *Handler) handleTransaction(msg", 0)],
    (4, "func CreateCompositeKey(objectType"): [("ccgo", "shim/stub.go", "func CreateCompositeKey(objectType", 0)],
    (5, "case res.Status >= shim.ERROR:"): [("fabric", "core/endorser/endorser.go", "case res.Status >= shim.ERROR:", -1)],
    (6, "batches = append(batches, []*common.Envelope{msg.Payload})"): [("fabric", "orderer/consensus/etcdraft/chain.go", "batches = append(batches, []*common.Envelope{msg.Payload})", -5)],
    (6, "case len(result.AddedNodes) == 1 && len(result.RemovedNodes) == 1:"): [("fabric", "orderer/consensus/etcdraft/membership.go", "case len(result.AddedNodes) == 1 && len(result.RemovedNodes) == 1:", -1)],
    # ch8: ép gói v20 (v14 có hàm cùng tên) và ghim dòng bắt đầu chính xác.
    (8, "results := make(chan *blockValidationResult)"): [("fabric", "core/committer/txvalidator/v20/validator.go", "results := make(chan *blockValidationResult)", 0)],
    (8, "func markTXIdDuplicates(txids []string"): [("fabric", "core/committer/txvalidator/v20/validator.go", "func markTXIdDuplicates(txids []string", 0)],
    (8, "marked as valid by state validator"): [("fabric", "core/ledger/kvledger/txmgmt/validation/validator.go", "marked as valid by state validator", -9)],
    (8, "if no key-level validation parameter has been specified"): [("fabric", "core/common/validation/statebased/validator_keylevel.go", "if no key-level validation parameter has been specified", 0)],
    (8, "validatorPoolSize:"): [("fabric", "sampleconfig/core.yaml", "validatorPoolSize:", -5)],
    # ch9: constructDataKey trùng bốn dòng đầu với constructRangeScan cùng tệp.
    # ch10: `if useTLS {` xuất hiện hai lần trong comm_impl.go; ghim theo chú thích ngay sau.
    (10, "make sure it actually matches the TLS cert"): [("fabric", "gossip/comm/comm_impl.go", "make sure it actually matches the TLS cert", -1)],
    (11, "but current config ConsensusType.State is not in maintenance mode"): [("fabric", "orderer/common/msgprocessor/maintenancefilter.go", "but current config ConsensusType.State is not in maintenance mode", -2)],
    # ch12: hàm Submit có bản WithContext giống hệt; mẫu auction-dutch chép lại đoạn của auction-simple.
    (12, "func (contract *Contract) Submit(transactionName"): [("gw", "pkg/client/contract.go", "func (contract *Contract) Submit(transactionName", 0)],
    (12, "calculatedBidJSONHash := hash.Sum(nil)"): [("samples", "auction-simple/chaincode-go/smart-contract/auction.go", "calculatedBidJSONHash := hash.Sum(nil)", -2)],
    (9, "func constructDataKey(ns string, key string, blocknum"): [("fabric", "core/ledger/kvledger/history/kv_encoding.go", "func constructDataKey(ns string, key string, blocknum", 0)],
}
da_dung = set()


def manual(ch, block):
    text = "\n".join(block)
    for (c, mark), srcs in TAY.items():
        if c != ch or mark not in text:
            continue
        da_dung.add((c, mark))
        res = []
        for repo, f, m, d in srcs:
            for n, line in enumerate(open(f"{REPOS[repo][0] if repo in REPOS else KHAC[repo]}/{f}", encoding="utf8"), 1):
                if m in line:
                    res.append((repo, f, n + d))
                    break
            else:
                print(f"không tìm được dấu hiệu: ch{ch} {f} {m}", file=sys.stderr)
        return res
    return None


begin = re.compile(r"\\begin\{minted\}(?:\[[^\]]*\])?\{(\w+)\}")
tag = re.compile(r"^\\nguonma(?:tiep)?\{[^}]*\}\{[^}]*\}\{\d+\}\n", re.M)
total = found = 0
missing = []
for ch in range(1, 13):
    path = f"chapters/ch{ch}/main.tex"
    text = tag.sub("", open(path, encoding="utf8").read())
    lines = text.split("\n")
    out, i = [], 0
    while i < len(lines):
        m = begin.search(lines[i])
        out.append(lines[i])
        if not m or m.group(1) not in LANG_REPOS:
            i += 1
            continue
        j = i + 1
        while "\\end{minted}" not in lines[j]:
            out.append(lines[j])
            j += 1
        out.append(lines[j])
        total += 1
        tay = manual(ch, lines[i + 1:j])
        if tay:
            found += 1
            for thu_tu, (repo, f, start) in enumerate(tay):
                lenh = "nguonmatiep" if thu_tu else "nguonma"
                out.append(f"\\{lenh}{{{repo}}}{{{f}}}{{{start}}}")
                if CHECK:
                    print(f"ch{ch}:{i + 1:5d} {repo:4} {f}:{start}  (ánh xạ tay)")
            i = j + 1
            continue
        loc, sig = locate(lines[i + 1:j], m.group(1))
        if loc:
            found += 1
            repo, f, start, score, n = loc
            out.append(f"\\nguonma{{{repo}}}{{{f}}}{{{start}}}")
            if CHECK:
                print(f"ch{ch}:{i + 1:5d} {repo:4} {f}:{start}  ({score}/{n} dòng khớp)")
        else:
            missing.append((ch, i + 1, m.group(1), sig[0] if sig else "(khối quá ngắn)"))
        i = j + 1
    if not CHECK:
        open(path, "w", encoding="utf8").write("\n".join(out))
# Giả mã: \nguonalg{kho}{tệp}{dấu hiệu}{dòng}. Tìm lại dòng đầu tiên chứa dấu hiệu và cập nhật số dòng.
ROOTS = {k: v[0] for k, v in REPOS.items()}
ROOTS.update(KHAC)
for k in TAY:
    if k not in da_dung:
        print(f"ánh xạ tay không dùng tới: {k}", file=sys.stderr)
alg = re.compile(r"\\(nguonalg|nguondn)\{(\w+)\}\{([^}]*)\}\{([^}]*)\}\{(\d+)\}")
nalg = 0
for ch in range(1, 13):
    path = f"chapters/ch{ch}/main.tex"
    text = open(path, encoding="utf8").read()

    def fix(m):
        global nalg
        cmd, repo, f, mark, old = m.groups()
        key = mark.replace("\\_", "_")
        for n, line in enumerate(open(f"{ROOTS[repo]}/{f}", encoding="utf8"), 1):
            if key in line:
                nalg += 1
                if str(n) != old:
                    print(f"ch{ch}: {f} {mark}: dòng {old} -> {n}", file=sys.stderr)
                return "\\" + cmd + "{" + repo + "}{" + f + "}{" + mark + "}{" + str(n) + "}"
        print(f"không tìm được dấu hiệu: ch{ch} {f} {mark}", file=sys.stderr)
        return m.group(0)

    new = alg.sub(fix, text)
    if new != text and not CHECK:
        open(path, "w", encoding="utf8").write(new)
print(f"{nalg} giả mã có dòng nguồn", file=sys.stderr)
print(f"{found}/{total} khối có nguồn", file=sys.stderr)
for ch, n, lang, first in missing:
    print(f"không tìm được: ch{ch}:{n} ({lang}) {first[:70]}", file=sys.stderr)
