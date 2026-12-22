/*
Thực nghiệm chương 10: khối hết hạn của dữ liệu riêng tư theo block_to_live,
tính bằng chính hàm ComputeExpiringBlock của Fabric.
Ghép vào gói core/ledger/pvtdatapolicy bằng `go test -overlay`; không sửa code-fabric/.
*/

package pvtdatapolicy

import (
	"math"
	"testing"
)

func TestSachHetHan(t *testing.T) {
	for _, c := range []struct{ blk, btl uint64 }{{100, 3}, {102, 3}, {100, 10}, {100, 1000000}} {
		t.Logf("KETQUA ghi o khoi %d, BTL %d -> het han o khoi %d", c.blk, c.btl, ComputeExpiringBlock("c1", c.blk, c.btl))
	}
	// BTL = 0 trong cấu hình được GetBTL đổi thành defaultBTL: không bao giờ hết hạn.
	e := ComputeExpiringBlock("c1", 100, defaultBTL)
	t.Logf("KETQUA BTL 0 (defaultBTL = MaxUint64) -> het han o khoi %d (MaxUint64: %v)", e, e == math.MaxUint64)
	if ComputeExpiringBlock("c1", 100, 3) != 104 || e != math.MaxUint64 {
		t.Fatal("khác ví dụ tính tay")
	}
}
