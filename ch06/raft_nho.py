"""Chương 6: mô phỏng Raft tối thiểu cho ví dụ ba nút của sách (bầu cử, sao chép nhật ký, quy tắc cam kết).
Chỉ gồm các quy tắc ở Hình 2 của bài báo Raft; thông điệp được giao theo kịch bản cố định, không có đồng hồ.
Dùng: python3 raft_nho.py"""


class Nut:
    def __init__(self, ten, ds):
        self.ten, self.ds = ten, ds
        self.term, self.voted, self.log, self.commit, self.vai = 0, None, [], 0, "follower"

    # --- bầu cử ---
    def ung_cu(self):
        self.term += 1; self.voted = self.ten; self.vai = "candidate"; self.phieu = {self.ten}
        return dict(loai="RequestVote", term=self.term, tu=self.ten, last_index=len(self.log),
                    last_term=self.log[-1][0] if self.log else 0)

    def nhan_request_vote(self, m):
        if m["term"] > self.term:
            self.term, self.voted, self.vai = m["term"], None, "follower"
        my_last_term = self.log[-1][0] if self.log else 0
        moi_hon = (m["last_term"], m["last_index"]) >= (my_last_term, len(self.log))   # hạn chế bầu cử, mục 5.4.1
        cho = m["term"] == self.term and self.voted in (None, m["tu"]) and moi_hon
        if cho:
            self.voted = m["tu"]
        return dict(loai="Vote", term=self.term, tu=self.ten, cho=cho)

    def nhan_vote(self, m):
        if m["term"] > self.term:
            self.term, self.voted, self.vai = m["term"], None, "follower"; return
        if self.vai == "candidate" and m["cho"]:
            self.phieu.add(m["tu"])
            if len(self.phieu) > len(self.ds) // 2:
                self.vai = "leader"
                self.next = {n: len(self.log) + 1 for n in self.ds}
                self.match = {n: 0 for n in self.ds}; self.match[self.ten] = len(self.log)

    # --- sao chép nhật ký ---
    def de_xuat(self, lenh):
        self.log.append((self.term, lenh)); self.match[self.ten] = len(self.log)

    def append_cho(self, n):
        prev = self.next[n] - 1
        return dict(loai="AppendEntries", term=self.term, tu=self.ten, prev_index=prev,
                    prev_term=self.log[prev - 1][0] if prev > 0 else 0, entries=self.log[prev:], commit=self.commit)

    def nhan_append(self, m):
        if m["term"] < self.term:
            return dict(loai="AppendReply", term=self.term, tu=self.ten, ok=False, match=0)
        if m["term"] > self.term:
            self.term, self.voted = m["term"], None
        self.vai = "follower"
        p = m["prev_index"]
        if p > len(self.log) or (p > 0 and self.log[p - 1][0] != m["prev_term"]):          # phép kiểm nhất quán
            return dict(loai="AppendReply", term=self.term, tu=self.ten, ok=False, match=0)
        for i, e in enumerate(m["entries"]):
            idx = p + i + 1
            if idx <= len(self.log) and self.log[idx - 1][0] != e[0]:
                del self.log[idx - 1:]                                                       # xóa phần xung đột
            if idx > len(self.log):
                self.log.append(e)
        self.commit = max(self.commit, min(m["commit"], p + len(m["entries"])))
        return dict(loai="AppendReply", term=self.term, tu=self.ten, ok=True, match=p + len(m["entries"]))

    def nhan_append_reply(self, m):
        if m["term"] > self.term:
            self.term, self.voted, self.vai = m["term"], None, "follower"; return
        if self.vai != "leader":
            return
        if m["ok"]:
            self.match[m["tu"]] = m["match"]; self.next[m["tu"]] = m["match"] + 1
            for n in range(len(self.log), self.commit, -1):                                  # quy tắc cam kết, mục 5.4.2
                if self.log[n - 1][0] == self.term and sum(1 for v in self.match.values() if v >= n) > len(self.ds) // 2:
                    self.commit = n; break
        else:
            self.next[m["tu"]] = max(1, self.next[m["tu"]] - 1)

    def __str__(self):
        log = " ".join(f"{t}:{c}" for t, c in self.log) or "(rỗng)"
        return f"  {self.ten}: nhiệm kỳ {self.term}, {self.vai:9s} nhật ký [{log}], cam kết tới {self.commit}"


DS = ["S1", "S2", "S3"]
N = {t: Nut(t, DS) for t in DS}


def trang_thai(tieu_de):
    print(tieu_de)
    for t in DS:
        print(N[t])


def bau(ung_vien, cu_tri):
    m = N[ung_vien].ung_cu()
    for c in cu_tri:
        r = N[c].nhan_request_vote(m)
        print(f"    {c} {'bỏ phiếu cho' if r['cho'] else 'từ chối'} {ung_vien} (nhiệm kỳ {m['term']}, nhật ký ứng viên: chỉ số {m['last_index']}, nhiệm kỳ {m['last_term']})")
        N[ung_vien].nhan_vote(r)


def sao_chep(ld, dich, lap=1):
    for _ in range(lap):
        for d in dich:
            r = N[d].nhan_append(N[ld].append_cho(d))
            N[ld].nhan_append_reply(r)


print("Bước 1: S1 hết thời hạn bầu cử trước, ứng cử ở nhiệm kỳ 1")
bau("S1", ["S2", "S3"])
print("Bước 2: S1 nhận hai lệnh x, y; sao chép x tới cả hai, y mới tới S2")
N["S1"].de_xuat("x"); sao_chep("S1", ["S2", "S3"])
N["S1"].de_xuat("y"); sao_chep("S1", ["S2"])
trang_thai("Trạng thái sau bước 2:")
print("Bước 3: S1 nhận lệnh z, chưa kịp gửi thì bị cô lập; S3 ứng cử ở nhiệm kỳ 2")
N["S1"].de_xuat("z")
bau("S3", ["S2"])
print("Bước 4: S2 ứng cử ở nhiệm kỳ 3")
bau("S2", ["S3"])
trang_thai("Trạng thái sau bước 4:")
print("Bước 5: S2 nhận lệnh w, sao chép tới S3 (ba vòng: lùi một bước, gửi y và w, báo chỉ số cam kết)")
N["S2"].de_xuat("w"); sao_chep("S2", ["S3"], lap=3)
trang_thai("Trạng thái sau bước 5:")
print("Bước 6: S1 nối lại, nhận AppendEntries của S2 (lặp tới khi khớp)")
sao_chep("S2", ["S1"], lap=3)
trang_thai("Trạng thái sau bước 6:")
