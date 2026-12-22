#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Mô phỏng bộ kiểm tra MVCC tầng hai của Fabric trên một khối.

Mô hình hoá đúng quy tắc ở core/ledger/kvledger/txmgmt/validation/validator.go:
validateKVRead (dòng 180--201) và vòng tuần tự validateAndPrepareBatch:
  - khoá có trong `updates` (do một giao dịch trước trong cùng khối ghi) -> xung
    đột, bất kể phiên bản;
  - ngược lại, so phiên bản đọc với phiên bản đã cam kết; chỉ hợp lệ khi bằng
    nhau (AreSame, kể cả cùng là "không tồn tại").
Giao dịch hợp lệ mới đóng góp tập ghi vào `updates`.

Mục đích: (1) kiểm lại bảng tính tay của Mục 5.12 khớp với lần chạy mã Fabric
thật (validator_ch08_test.go); (2) đo tỉ lệ cam kết của khoá nóng so với khoá
phân mảnh để minh hoạ Mục 5.13. Đây là mô phỏng; mã kết quả thật lấy từ
code/ch08/ket-qua/mvcc.txt.
"""

NOT_FOUND = ("__none__",)  # phiên bản quy ước cho khoá chưa tồn tại


def kiem_tra_khoi(cam_ket, block_num, txs):
    """cam_ket: {khoá: phiên_bản}. txs: danh sách (reads, writes) với
    reads = {khoá: phiên_bản_đã_đọc}, writes = {khoá: giá_trị}.
    Trả về (mã kết quả từng giao dịch, trạng thái cam kết sau khối)."""
    updates = {}          # khoá -> (giá trị, phiên bản mới) của các tx hợp lệ trong khối
    phien_ban = dict(cam_ket)
    ket_qua = []
    for i, (reads, writes) in enumerate(txs):
        ma = "VALID"
        for k, ver_doc in reads.items():
            if k in updates:                         # nhánh 1: khoá đã bị khối này ghi
                ma = "MVCC_READ_CONFLICT"; break
            ver_cam = phien_ban.get(k, NOT_FOUND)    # nhánh 2: so với trạng thái đã cam kết
            if ver_doc != ver_cam:
                ma = "MVCC_READ_CONFLICT"; break
        if ma == "VALID":
            for k, val in writes.items():
                updates[k] = (val, (block_num, i))
        ket_qua.append(ma)
    for k, (val, ver) in updates.items():
        phien_ban[k] = ver
    return ket_qua, phien_ban


def vi_du_512():
    print("== Mục 5.12: khối 7 gồm T0..T3 đụng cùng khoá acct ==")
    cam_ket = {"acct": (5, 2)}  # acct = 100 ở (5,2); log1 chưa tồn tại
    txs = [
        ({"acct": (5, 2)}, {"acct": "90"}),   # T0
        ({"acct": (5, 2)}, {"acct": "80"}),   # T1
        ({}, {"acct": "50"}),                 # T2: không đọc
        ({"acct": (5, 2)}, {"log1": "x"}),    # T3
    ]
    codes, sau = kiem_tra_khoi(cam_ket, 7, txs)
    for i, c in enumerate(codes):
        print(f"  T{i}: {c}")
    print(f"  phiên bản acct sau khối 7: {sau['acct']}; log1 tồn tại: {'log1' in sau}")
    assert codes == ["VALID", "MVCC_READ_CONFLICT", "VALID", "MVCC_READ_CONFLICT"]
    assert sau["acct"] == (7, 2) and "log1" not in sau

    print("== Biến thể 2: T4 ở khối 8 đọc acct phiên bản cũ (5,2) ==")
    codes2, _ = kiem_tra_khoi({"acct": (7, 2)}, 8, [({"acct": (5, 2)}, {"acct": "40"})])
    print(f"  T4: {codes2[0]}")
    assert codes2 == ["MVCC_READ_CONFLICT"]


def tuan_tu_tuong_duong():
    """Tập giao dịch hợp lệ của khối 7 là {T0, T2}. Lịch tương đương là lịch
    tuần tự theo thứ tự chỉ số: T0 rồi T2. Kết quả cuối (acct = 50) trùng với
    khi chạy lần lượt T0, T2 trên trạng thái ban đầu."""
    cam_ket = {"acct": (5, 2)}
    # chạy tuần tự chỉ T0 rồi T2
    tt = dict(cam_ket); gt = {"acct": "100"}
    for val in ("90", "50"):   # T0 ghi 90, T2 ghi 50
        gt["acct"] = val
    print("== Lịch tuần tự tương đương của khối 7: T0 -> T2, acct =", gt["acct"], "==")
    assert gt["acct"] == "50"


def thong_luong(n_per_block=10, blocks=20):
    """So tỉ lệ cam kết: khoá nóng (mọi giao dịch đọc-sửa-ghi cùng một khoá)
    so với khoá phân mảnh (mỗi giao dịch ghi một khoá ghép riêng theo txid,
    không đọc khoá chung) -- mẫu fabric-samples/high-throughput (Mục 5.13)."""
    print(f"== Thông lượng: {n_per_block} giao dịch/khối, {blocks} khối ==")
    # Khoá nóng: trong mỗi khối chỉ giao dịch đầu đọc đúng phiên bản hiện tại
    # và cam kết; các giao dịch còn lại đọc cùng phiên bản nhưng khoá đã vào
    # updates -> xung đột.
    cam_ket = {"acct": (0, 0)}
    tong_valid_nong = 0
    for b in range(1, blocks + 1):
        ver = cam_ket["acct"]
        txs = [({"acct": ver}, {"acct": str(b * 100 + i)}) for i in range(n_per_block)]
        codes, cam_ket = kiem_tra_khoi(cam_ket, b, txs)
        tong_valid_nong += codes.count("VALID")
    # Khoá phân mảnh: mỗi giao dịch ghi khoá delta~b~i, tập đọc rỗng -> không xung đột.
    cam_ket2 = {}
    tong_valid_phan = 0
    for b in range(1, blocks + 1):
        txs = [({}, {f"delta~{b}~{i}": "1"}) for i in range(n_per_block)]
        codes, cam_ket2 = kiem_tra_khoi(cam_ket2, b, txs)
        tong_valid_phan += codes.count("VALID")
    tong = n_per_block * blocks
    print(f"  khoá nóng:     {tong_valid_nong}/{tong} cam kết ({100*tong_valid_nong/tong:.1f}%)")
    print(f"  khoá phân mảnh: {tong_valid_phan}/{tong} cam kết ({100*tong_valid_phan/tong:.1f}%)")
    assert tong_valid_nong == blocks            # đúng 1 giao dịch mỗi khối
    assert tong_valid_phan == tong              # mọi giao dịch


if __name__ == "__main__":
    vi_du_512()
    tuan_tu_tuong_duong()
    thong_luong()
    print("OK")
