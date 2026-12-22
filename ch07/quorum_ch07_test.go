// Chương 7: bảng quorum tính bằng hàm ComputeBFTQuorum của Fabric, là hàm dùng khi sinh chính sách
// BlockValidation cho kênh BFT. Tệp được ghép vào gói common/policies bằng go test -overlay (xem chay.sh).
package policies

import "testing"

func TestSachQuorum(t *testing.T) {
	t.Logf("KETQUA   n   f   Q  n-f  2Q-n  n-Q")
	for n := 4; n <= 10; n++ {
		f := (n - 1) / 3
		q := ComputeBFTQuorum(n, f)
		t.Logf("KETQUA %3d %3d %3d %4d %5d %4d", n, f, q, n-f, 2*q-n, n-q)
	}
}
