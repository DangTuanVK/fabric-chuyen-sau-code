// Kiểm chứng (ch03): đánh giá chính sách chữ ký là tham lam, không quay lui. Cổng OR duyệt
// hết các nhánh và mỗi nhánh thỏa đều chiếm một chữ ký, nên kết quả phụ thuộc thứ tự nhánh
// trong biểu thức (không phụ thuộc thứ tự chữ ký trong ví dụ này).
// Tệp này được ghép vào gói common/cauthdsl của Fabric v3.1.5 bằng `go test -overlay`.
package cauthdsl

import (
	"testing"

	"github.com/hyperledger/fabric/common/policydsl"
)

func TestSachThuTuNhanh(t *testing.T) {
	// principal 0 = "A", principal 1 = "B"; mockIdentity thỏa principal khi trùng byte.
	ids := [][]byte{[]byte("A"), []byte("B")}
	a, b := []byte("A"), []byte("B")

	// P1 = AND( OR(A, B), A )     P2 = AND( A, OR(A, B) )
	p1 := policydsl.Envelope(policydsl.And(policydsl.Or(policydsl.SignedBy(0), policydsl.SignedBy(1)), policydsl.SignedBy(0)), ids)
	p2 := policydsl.Envelope(policydsl.And(policydsl.SignedBy(0), policydsl.Or(policydsl.SignedBy(0), policydsl.SignedBy(1))), ids)

	cases := []struct {
		ten     string
		pol     int
		chuKy   [][]byte
		mongDoi bool
	}{
		{"P1 = AND(OR(A,B),A), chữ ký [a,b]", 1, [][]byte{a, b}, false},
		{"P1 = AND(OR(A,B),A), chữ ký [b,a]", 1, [][]byte{b, a}, false},
		{"P2 = AND(A,OR(A,B)), chữ ký [a,b]", 2, [][]byte{a, b}, true},
		{"P2 = AND(A,OR(A,B)), chữ ký [b,a]", 2, [][]byte{b, a}, true},
	}
	for _, c := range cases {
		env := p1
		if c.pol == 2 {
			env = p2
		}
		spe, err := compile(env.Rule, env.Identities)
		if err != nil {
			t.Fatal(err)
		}
		got := spe(toIdentities(c.chuKy, &mockDeserializer{}))
		t.Logf("KETQUA %-40s -> thoa=%v", c.ten, got)
		if got != c.mongDoi {
			t.Errorf("%s: mong đợi %v, nhận %v", c.ten, c.mongDoi, got)
		}
	}
}
