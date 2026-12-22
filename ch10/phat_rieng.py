#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Mô phỏng thuật toán chọn peer để phát dữ liệu riêng tư trước khi chứng thực
(gossip/privdata/distributor.go:216-358, hàm disseminationPlanForMsg).

Pha 1: mỗi tổ chức một peer ngẫu nhiên, cho tới khi hết maximum_peer_count.
Pha 2: nếu còn chỗ, chọn thêm trong các peer còn lại.
Mỗi mục được chọn mang MinAck = 1 khi còn thiếu required_peer_count, ngược lại 0.
Đây là mô phỏng; thứ tự duyệt tổ chức trong mã là thứ tự map của Go (không xác
định), ở đây cố định theo tên để kết quả lặp lại được."""
import random


def ke_hoach(eligible_by_org, required, maximum, rng):
    n = sum(len(v) for v in eligible_by_org.values())
    if n < required:
        return f"lỗi: cần phát tới ít nhất {required} peer, chỉ biết {n} peer đủ điều kiện"
    plan, rest = [], []
    max_left, req_left = maximum, required
    for org in sorted(eligible_by_org):          # pha 1
        if max_left == 0:
            rest += eligible_by_org[org]
            continue
        peers = list(eligible_by_org[org])
        chosen = rng.choice(peers)
        peers.remove(chosen)
        rest += peers
        plan.append((chosen, 1 if req_left > 0 else 0))
        req_left = max(req_left - 1, 0)
        max_left -= 1
    while max_left > 0 and rest:                  # pha 2
        chosen = rng.choice(rest)
        rest.remove(chosen)
        plan.append((chosen, 1 if req_left > 0 else 0))
        req_left = max(req_left - 1, 0)
        max_left -= 1
    return plan


if __name__ == "__main__":
    # Kênh có Org1 {p0, p1}, Org2 {p0, p1}, Org3 {p0}; peer chứng thực là p0.Org1,
    # nên tập đủ điều kiện E không gồm p0.Org1.
    E = {"Org1": ["p1.Org1"], "Org2": ["p0.Org2", "p1.Org2"], "Org3": ["p0.Org3"]}
    print("required maximum | số peer được gửi | số mục cần ack | kế hoạch")
    for req, mx in [(0, 0), (0, 1), (1, 3), (2, 4), (3, 5), (5, 5)]:
        kq = ke_hoach(E, req, mx, random.Random(10))
        if isinstance(kq, str):
            print(f"{req:8d} {mx:7d} | {kq}")
        else:
            print(f"{req:8d} {mx:7d} | {len(kq):16d} | {sum(a for _, a in kq):14d} | "
                  + ", ".join(f"{p}(ack={a})" for p, a in kq))
