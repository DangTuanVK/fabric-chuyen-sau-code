/*
Thực nghiệm chương 9: mã hóa khóa chỉ mục lịch sử bằng hàm của Fabric.
Ghép vào gói history bằng `go test -overlay`; không sửa code-fabric/.
*/

package history

import (
	"encoding/hex"
	"testing"
)

func TestSachKhoaLichSu(t *testing.T) {
	k := constructDataKey("basic", "asset1", 7, 2)
	t.Logf("KETQUA historykey %s", hex.EncodeToString([]byte(k)))
	if got := hex.EncodeToString([]byte(k)); got != "62617369630001066173736574310001070102" {
		t.Fatalf("khóa = %s, khác ví dụ", got)
	}
}
