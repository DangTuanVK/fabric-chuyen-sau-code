"""Chương 7: mô phỏng tối thiểu hai pha prepare và commit của một giao thức kiểu PBFT với bốn nút,
trong đó lãnh đạo (nút 1) gian dối: gửi đề xuất A cho một số nút và đề xuất B cho các nút còn lại,
và ủng hộ cả hai phía. Chương trình đếm phiếu theo ngưỡng Q và in quyết định của từng nút trung thực.
Dùng: python3 bft_nho.py"""


def chay(n, Q, de_xuat):
    """de_xuat: nút trung thực -> đề xuất nhận từ lãnh đạo. Lãnh đạo gian dối gửi prepare và commit
    cho đúng đề xuất mà từng nút đã nhận. Trả về quyết định của từng nút trung thực."""
    trung_thuc = sorted(de_xuat)
    # pha prepare: mỗi nút trung thực phát prepare cho đề xuất đã nhận; đếm phiếu trùng đề xuất của mình
    prepared = {}
    for i in trung_thuc:
        phieu = 1                                                    # phiếu của chính nút
        phieu += sum(1 for j in trung_thuc if j != i and de_xuat[j] == de_xuat[i])
        phieu += 1                                                   # lãnh đạo gian dối ủng hộ mọi phía
        prepared[i] = phieu >= Q
    # pha commit: chỉ nút đã prepared mới ký và phát commit
    quyet_dinh = {}
    for i in trung_thuc:
        if not prepared[i]:
            quyet_dinh[i] = None
            continue
        phieu = 1 + sum(1 for j in trung_thuc if j != i and prepared[j] and de_xuat[j] == de_xuat[i]) + 1
        quyet_dinh[i] = de_xuat[i] if phieu >= Q else None
    return prepared, quyet_dinh


def in_kq(ten, n, Q, de_xuat):
    prepared, qd = chay(n, Q, de_xuat)
    print(ten)
    print(f"  n = {n}, Q = {Q}; lãnh đạo gửi: " + ", ".join(f"nút {i} nhận {v}" for i, v in sorted(de_xuat.items())))
    for i in sorted(de_xuat):
        print(f"  nút {i}: {'đủ' if prepared[i] else 'không đủ'} phiếu prepare, quyết định: {qd[i] or 'không'}")
    gt = {v for v in qd.values() if v}
    print("  kết luận: " + ("hai nút trung thực quyết định khác nhau, mất an toàn" if len(gt) > 1
                            else "không nút nào quyết định, cần đổi view" if not gt
                            else f"các nút đã quyết định đều chọn {gt.pop()}"))


in_kq("Kịch bản 1: Q = 3, lãnh đạo chia 2 và 1", 4, 3, {2: "A", 3: "A", 4: "B"})
in_kq("Kịch bản 2: Q = 3, lãnh đạo gửi ba đề xuất khác nhau", 4, 3, {2: "A", 3: "B", 4: "C"})
in_kq("Kịch bản 3: ngưỡng quá bán như Raft (Q = 2 với phiếu của mình và của lãnh đạo), lãnh đạo chia 2 và 1", 4, 2, {2: "A", 3: "A", 4: "B"})
print("Giao tối thiểu của hai tập Q nút trong n nút là 2Q - n:")
for n, Q in ((4, 3), (4, 2), (7, 5), (6, 4)):
    f = (n - 1) // 3
    print(f"  n = {n}, f = {f}, Q = {Q}: 2Q - n = {2 * Q - n}; " + ("lớn hơn f, luôn có một nút trung thực chung" if 2 * Q - n > f else "không lớn hơn f, phần giao có thể toàn nút gian dối"))
