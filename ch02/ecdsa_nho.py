#!/usr/bin/env python3
"""Chương 2: ECDSA trên đường cong nhỏ y^2 = x^3 + 2x + 2 (mod 17), G = (5, 1), bậc n = 19.
In mọi bước tính của ví dụ thu nhỏ trong sách, dạng low-S và mã hóa DER của chữ ký.
Chạy: python3 ecdsa_nho.py > ket-qua/ecdsa-nho.txt"""
p, a, b = 17, 2, 2
G, n = (5, 1), 19


def inv(x, m):
    return pow(x, -1, m) if hasattr(int, "bit_count") else pow(x, m - 2, m)


def cong(P, Q):
    if P is None:
        return Q
    if Q is None:
        return P
    (x1, y1), (x2, y2) = P, Q
    if x1 == x2 and (y1 + y2) % p == 0:
        return None
    lam = (3 * x1 * x1 + a) * inv(2 * y1, p) if P == Q else (y2 - y1) * inv((x2 - x1) % p, p)
    lam %= p
    x3 = (lam * lam - x1 - x2) % p
    return (x3, (lam * (x1 - x3) - y1) % p)


def nhan(k, P):
    R = None
    for _ in range(k):
        R = cong(R, P)
    return R


def der_int(v):
    body = v.to_bytes((v.bit_length() + 8) // 8, "big")  # thêm byte 00 khi bit cao bằng 1
    return bytes([0x02, len(body)]) + body


def der(r, s):
    body = der_int(r) + der_int(s)
    return (bytes([0x30, len(body)]) + body).hex(" ")


print("Các bội của G:", ", ".join(f"{k}G={nhan(k, G)}" for k in range(1, n)))
assert nhan(n, G) is None
d, e, k = 7, 6, 10
Q = nhan(d, G)
R = nhan(k, G)
r = R[0] % n
s = inv(k, n) * (e + r * d) % n
print(f"d = {d}, Q = dG = {Q}")
print(f"e = {e}, k = {k}, R = kG = {R}, r = {r}")
print(f"k^-1 mod n = {inv(k, n)}, s = {s}")
half = n >> 1
print(f"n = {n}, nửa bậc = {half}, s {'cao' if s > half else 'thấp'}")
for ten, ss in (("chữ ký gốc", s), ("dạng low-S", n - s if s > half else s)):
    w = inv(ss, n)
    u1, u2 = e * w % n, r * w % n
    X = cong(nhan(u1, G), nhan(u2, Q))
    print(f"{ten}: (r, s) = ({r}, {ss}); w = {w}, u1 = {u1}, u2 = {u2}, u1G + u2Q = {X}, hợp lệ = {X[0] % n == r}; DER = {der(r, ss)}")
print("DER của (200, 5):", der(200, 5))
N = 0xFFFFFFFF00000000FFFFFFFFFFFFFFFFBCE6FAADA7179E84F3B9CAC2FC632551
print(f"P-256: n       = {N:064X}")
print(f"P-256: nửa bậc = {N >> 1:064X}")
