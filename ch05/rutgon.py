"""Rút gọn đầu ra JSON của lệnh `discover endorsers`: bỏ chứng thư, giữ bố cục và các nhóm peer."""
import json, sys

for d in json.load(sys.stdin):
    print("Chaincode:", d["Chaincode"])
    for g, ps in sorted(d["EndorsersByGroups"].items()):
        print(f"  nhóm {g}:", ", ".join(f"{p['MSPID']} {p['Endpoint']} (chiều cao {p['LedgerHeight']})" for p in ps))
    for i, l in enumerate(d["Layouts"], 1):
        print(f"  bố cục {i}:", ", ".join(f"{g}: {n}" for g, n in sorted(l["quantities_by_group"].items())))
