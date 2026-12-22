/*
Thực nghiệm chương 10: băm khóa và băm giá trị của dữ liệu riêng tư bằng chính
hàm của Fabric (ComputeStringHash, ComputeHash), đối chiếu với doan_gia.py.
Ghép vào gói core/ledger/util bằng `go test -overlay`; không sửa code-fabric/.
*/

package util

import (
	"encoding/hex"
	"testing"
)

func TestSachBamRiengTu(t *testing.T) {
	kh := hex.EncodeToString(ComputeStringHash("asset1"))
	t.Logf("KETQUA key_hash(asset1) %s", kh)
	for _, v := range []string{"100", "101", ""} {
		t.Logf("KETQUA value_hash(%q) %s", v, hex.EncodeToString(ComputeHash([]byte(v))))
	}
	if kh != "8e3dd2ea9ff3da70862a52621f7c1dc81c2b184cb886a324a3f430ec11efd3f2" {
		t.Fatalf("key_hash khác ví dụ: %s", kh)
	}
	if got := hex.EncodeToString(ComputeHash([]byte("100"))); got != "ad57366865126e55649ecb23ae1d48887544976efea46a48eb5d85a6eeb4d306" {
		t.Fatalf("value_hash khác ví dụ: %s", got)
	}
}
