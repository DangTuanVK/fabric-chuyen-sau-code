#!/usr/bin/env python3
"""Chương 3: đọc và sửa cấu hình kênh ở dạng JSON do configtxlator sinh ra.

  cauhinh.py cay <config.json>              in cây cấu hình rút gọn (tên, version, mod_policy)
  cauhinh.py dem <config.json>              đếm số phần tử theo loại
  cauhinh.py chinhsach <config.json>        liệt kê mọi chính sách theo đường dẫn
  cauhinh.py batch <config.json> <n> <ra>   đặt BatchSize.max_message_count = n
  cauhinh.py themorg <config.json> <org.json> <tên> <ra>   thêm một tổ chức vào nhóm Application
  cauhinh.py delta <config_update.json>     liệt kê version trong tập đọc và tập ghi
"""
import json, sys


def duyet(g, path, ra):
    """Trải cây thành danh sách (loại, đường dẫn, phần tử)."""
    ra.append(("Group", path, g))
    for k in sorted(g.get("values", {})):
        ra.append(("Value", path + "/" + k, g["values"][k]))
    for k in sorted(g.get("policies", {})):
        ra.append(("Policy", path + "/" + k, g["policies"][k]))
    for k in sorted(g.get("groups", {})):
        duyet(g["groups"][k], path + "/" + k, ra)
    return ra


def ver(x):
    return int(x.get("version", 0))


def quytac(p):
    pol = p["policy"]
    if pol["type"] == 3:
        return "ImplicitMeta: %s %s" % (pol["value"].get("rule", "ANY"), pol["value"]["sub_policy"])
    v = pol["value"]
    ids = []
    for i in v["identities"]:
        ids.append("%s.%s" % (i["principal"]["msp_identifier"], i["principal"].get("role", "MEMBER").lower()))

    def r(n):
        if "signed_by" in n:
            return "'" + ids[n["signed_by"]] + "'"
        if "n_out_of" not in n:
            return "'" + ids[0] + "'"
        return "OutOf(%d, %s)" % (n["n_out_of"].get("n", 0), ", ".join(r(c) for c in n["n_out_of"]["rules"]))
    return "Signature: " + r(v["rule"])


lenh = sys.argv[1]
d = json.load(open(sys.argv[2]))
if lenh == "cay":
    def cay(g, ten, thut):
        print("%s%s/  (version %d, mod_policy %s)" % (thut, ten, ver(g), g.get("mod_policy", "")))
        t = thut + "    "
        if g.get("values"):
            print("%svalues:   %s" % (t, ", ".join("%s (v%d)" % (k, ver(v)) for k, v in sorted(g["values"].items()))))
        if g.get("policies"):
            print("%spolicies: %s" % (t, ", ".join(sorted(g["policies"]))))
        for k in sorted(g.get("groups", {})):
            cay(g["groups"][k], k, t)
    print("sequence: %s" % d.get("sequence", 0))
    cay(d["channel_group"], "Channel", "")
elif lenh == "dem":
    c = {}
    for loai, _, _ in duyet(d["channel_group"], "/Channel", []):
        c[loai] = c.get(loai, 0) + 1
    print("Group: %d, Value: %d, Policy: %d, tổng: %d" % (c["Group"], c["Value"], c["Policy"], sum(c.values())))
elif lenh == "chinhsach":
    for loai, path, x in duyet(d["channel_group"], "/Channel", []):
        if loai == "Policy":
            print("%-42s %s" % (path, quytac(x)))
elif lenh == "batch":
    d["channel_group"]["groups"]["Orderer"]["values"]["BatchSize"]["value"]["max_message_count"] = int(sys.argv[3])
    json.dump(d, open(sys.argv[4], "w"))
elif lenh == "themorg":
    d["channel_group"]["groups"]["Application"]["groups"][sys.argv[4]] = json.load(open(sys.argv[3]))
    json.dump(d, open(sys.argv[5], "w"))
elif lenh == "delta":
    R = {(l, p): ver(x) for l, p, x in duyet(d.get("read_set", {}), "/Channel", [])}
    W = {(l, p): ver(x) for l, p, x in duyet(d.get("write_set", {}), "/Channel", [])}
    print("%-8s %-46s %-8s %-8s %s" % ("Loại", "Phần tử", "Tập đọc", "Tập ghi", "Trong tập thay đổi"))
    for k in sorted(W, key=lambda k: (k[1].count("/"), k[1], k[0])):
        r = R.get(k)
        print("%-8s %-46s %-8s %-8d %s" % (k[0], k[1], "-" if r is None else r, W[k], "có" if r is None or r != W[k] else "không"))
