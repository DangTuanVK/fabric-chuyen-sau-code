#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Tự tính băm khối và các khóa lưu trữ của sổ cái Fabric, theo đúng thuật toán
đọc từ mã (protoutil/blockutils.go, common/ledger/util/util.go, stateleveldb,
history/kv_encoding.go). Kết quả được đối chiếu với mã Fabric thật ở
ledger_ch09_test.go (chạy bằng chay.sh)."""

import hashlib


def der_len(n):
    """Mã hóa độ dài DER (dạng ngắn cho n < 128, dạng dài cho n >= 128)."""
    if n < 0x80:
        return bytes([n])
    b = []
    while n:
        b.insert(0, n & 0xFF)
        n >>= 8
    return bytes([0x80 | len(b)]) + bytes(b)


def der_int(n):
    """DER INTEGER: tối thiểu, thêm byte 0x00 nếu bit cao của byte đầu là 1."""
    if n == 0:
        body = b"\x00"
    else:
        body = []
        while n:
            body.insert(0, n & 0xFF)
            n >>= 8
        if body[0] & 0x80:
            body.insert(0, 0x00)
        body = bytes(body)
    return b"\x02" + der_len(len(body)) + body


def der_octet(b):
    return b"\x04" + der_len(len(b)) + b


def der_seq(*parts):
    body = b"".join(parts)
    return b"\x30" + der_len(len(body)) + body


def data_hash(txs):
    """Băm dữ liệu khối = SHA-256 của các phong bì nối liền, không phân cách."""
    return hashlib.sha256(b"".join(txs)).digest()


def header_bytes(number, prev_hash, data_hash_):
    """BlockHeaderBytes = DER(SEQUENCE{INTEGER Number, OCTET prev, OCTET data})."""
    return der_seq(der_int(number), der_octet(prev_hash), der_octet(data_hash_))


def header_hash(number, prev_hash, data_hash_):
    return hashlib.sha256(header_bytes(number, prev_hash, data_hash_)).digest()


def opv(n):
    """EncodeOrderPreservingVarUint64: 1 byte số byte có nghĩa + big-endian đã bỏ 0 đầu."""
    if n == 0:
        return bytes([0])
    b = []
    while n:
        b.insert(0, n & 0xFF)
        n >>= 8
    return bytes([len(b)]) + bytes(b)


def state_leveldb_key(ns, key):
    """encodeDataKey: 'd' + ns + 0x00 + key (chưa kể tiền tố <kênh> 0x00 của leveldbhelper)."""
    return b"d" + ns.encode() + b"\x00" + key.encode()


def history_key(ns, key, blocknum, trannum):
    """constructDataKey: ns 0x00 opv(len(key)) key 0x00 opv(blocknum) opv(trannum)."""
    return (ns.encode() + b"\x00" + opv(len(key)) + key.encode()
            + b"\x00" + opv(blocknum) + opv(trannum))


def hx(b):
    return b.hex()


if __name__ == "__main__":
    print("== Băm khối (ví dụ đồ chơi: hai khối) ==")
    # Khối 0: Data = ["tx0", "tx1"], PreviousHash rỗng.
    dh0 = data_hash([b"tx0", b"tx1"])
    h0 = header_hash(0, b"", dh0)
    print(f"  DataHash_0 = {hx(dh0)}")
    print(f"  header_0 (DER) = {hx(header_bytes(0, b'', dh0))}")
    print(f"  H_0 = {hx(h0)}")
    # Khối 1: Data = ["tx2"], PreviousHash = H_0.
    dh1 = data_hash([b"tx2"])
    h1 = header_hash(1, h0, dh1)
    print(f"  DataHash_1 = {hx(dh1)}")
    print(f"  H_1 = {hx(h1)}")
    assert hx(h0) == "804bd5765db912f2946534b3ebc84d3e010e518696bdc30211e04e82fa30c402"
    assert hx(h1) == "70cc54dd031b00b4c876ba449f0a0b8078f3854dc57de331a61806ad70a9bdd1"

    print("== Băm dữ liệu: nối không phân cách ==")
    # ["ab","c"] và ["a","bc"] cho cùng băm vì nối không có dấu phân cách.
    print(f"  DataHash([ab, c])  = {hx(data_hash([b'ab', b'c']))}")
    print(f"  DataHash([a, bc])  = {hx(data_hash([b'a', b'bc']))}")
    assert data_hash([b"ab", b"c"]) == data_hash([b"a", b"bc"])

    print("== Mã hóa số giữ thứ tự opv(n) ==")
    for n in (0, 1, 255, 256, 70000):
        print(f"  opv({n}) = {hx(opv(n))}")
    assert opv(256) == bytes([2, 1, 0]) and opv(70000) == bytes([3, 0x01, 0x11, 0x70])

    print("== Khóa trạng thái LevelDB (basic/asset1) ==")
    print(f"  {hx(state_leveldb_key('basic', 'asset1'))}")

    print("== Khóa lịch sử (basic/asset1, khối 7, giao dịch 2) ==")
    print(f"  {hx(history_key('basic', 'asset1', 7, 2))}")
    print("OK")
