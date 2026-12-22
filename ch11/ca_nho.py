#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Hai phép tính tay của chương 11 về Fabric CA, theo quy tắc đọc từ mã fabric-ca
(lib/util.go: getMaxEnrollments; lib/ca.go, lib/serverenroll.go: hạn chứng thư).
Fabric CA không được build trên máy của sách; đây là tính lại theo mã, không phải chạy CA."""
from datetime import datetime, timedelta


def max_enrollments(user, ca):
    """Giá trị maxenrollments ghi cho định danh khi đăng ký; user là giá trị xin, ca là trần của CA."""
    if user < -1:
        return "lỗi: giá trị không hợp lệ"
    if ca == -1:                      # CA không giới hạn
        return -1 if user == 0 else user
    if ca == 0:
        return "lỗi: CA tắt đăng ký"
    if user == -1:
        return "lỗi: xin không giới hạn khi CA có trần"
    if user == 0:
        return ca
    return user if user <= ca else "lỗi: vượt trần của CA"


if __name__ == "__main__":
    print("== maxenrollments: giá trị xin khi đăng ký -> giá trị ghi cho định danh ==")
    for ca in (-1, 0, 3):
        for user in (-1, 0, 2, 5):
            print(f"  CA = {ca:2d}, xin = {user:2d} -> {max_enrollments(user, ca)}")
    print("== Hạn chứng thư ==")
    goc = datetime(2025, 1, 1)
    het_ca = goc + timedelta(hours=131400)
    print(f"  CA gốc tạo {goc:%d/%m/%Y}, hạn 131400 giờ = {131400 // 24} ngày -> hết hạn {het_ca:%d/%m/%Y}")
    cap = datetime(2039, 7, 1)
    het = cap + timedelta(hours=8760)
    print(f"  chứng thư cấp {cap:%d/%m/%Y}, hạn 8760 giờ -> {het:%d/%m/%Y}; cắt về hạn CA: {min(het, het_ca):%d/%m/%Y}")
