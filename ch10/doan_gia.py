#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Dò giá trị bí mật từ băm trên khối.

Dữ liệu riêng tư của Fabric không nằm trên khối, nhưng băm của khóa và băm của
giá trị thì có (xem chương 9 và chương 10). Băm dùng SHA-256 không có muối
(salt), không gắn tên kênh hay tập dữ liệu (core/ledger/util/util.go:88,
rwset_proto_util.go:355). Vì vậy, nếu giá trị nằm trong một miền nhỏ dễ liệt kê,
mọi thành viên kênh (và nút sắp thứ tự) đọc được băm đều dò ra giá trị thật.

Các giá trị băm dưới đây được đối chiếu với chính hàm của Fabric ở
hash_ch10_test.go (chạy bằng chay.sh)."""

import hashlib
import time


def sha256(b):
    return hashlib.sha256(b).hexdigest()


def value_hash(value):
    """value_hash = SHA-256(value) — đúng như newPvtKVWriteAndHash của Fabric."""
    return sha256(value.encode())


def do_mien(target_hash, lo, hi):
    """Thử mọi số nguyên trong [lo, hi] tìm số có SHA-256 khớp target_hash."""
    for n in range(lo, hi + 1):
        if sha256(str(n).encode()) == target_hash:
            return n
    return None


if __name__ == "__main__":
    print("== Băm của vài giá trị (đối chiếu hash_ch10_test.go) ==")
    for v in ("asset1", "100", "101", ""):
        print(f"  SHA-256({v!r}) = {value_hash(v)}")
    assert value_hash("asset1").startswith("8e3dd2ea")
    assert value_hash("100").startswith("ad573668")
    assert value_hash("") .startswith("e3b0c442")  # lệnh xóa dùng băm của rỗng

    print("== Tấn công: dò giá bí mật từ value_hash trên khối ==")
    # Người bán ghi giá 100 vào một tập dữ liệu riêng tư; trên khối chỉ có value_hash.
    gia_that = "100"
    h = value_hash(gia_that)
    print(f"  value_hash trên khối = {h}")
    t0 = time.time()
    doan = do_mien(h, 1, 10**6)          # miền giá: số nguyên 1..1_000_000
    dt = time.time() - t0
    print(f"  dò trong miền [1, 10^6]: tìm ra giá = {doan}  ({dt:.2f} s)")
    assert doan == int(gia_that)

    print("== Phòng thủ: thêm muối (salt) như asset-transfer-secured-agreement ==")
    # Ứng dụng nối một salt bí mật (vd. trade_id) vào giá trước khi ghi.
    salt = "trade-9c1f2a"               # chỉ bên mua và bên bán biết
    h_salt = sha256((salt + gia_that).encode())
    print(f"  value_hash có muối = {h_salt}")
    t0 = time.time()
    doan2 = do_mien(h_salt, 1, 10**6)    # kẻ tấn công không biết salt
    dt = time.time() - t0
    print(f"  dò cùng miền [1, 10^6]: {'tìm ra ' + str(doan2) if doan2 else 'thất bại'} (quét hết 10^6 giá trị trong {dt:.2f} s)")
    assert doan2 is None

    print("== Rò rỉ sự tồn tại qua key_hash ==")
    # key_hash = SHA-256(key) cũng nằm trên khối; mã khóa đoán được thì lộ sự tồn tại.
    print(f"  key_hash('asset1') = {sha256(b'asset1')}")
    print("OK")
