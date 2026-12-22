/*
Thực nghiệm chương 9: mã hóa khóa trạng thái trên LevelDB bằng hàm của Fabric.
Ghép vào gói stateleveldb bằng `go test -overlay`; không sửa code-fabric/.
*/

package stateleveldb

import (
	"encoding/hex"
	"testing"
)

func TestSachKhoaTrangThai(t *testing.T) {
	k := encodeDataKey("basic", "asset1")
	t.Logf("KETQUA statekey %s", hex.EncodeToString(k))
	if got := hex.EncodeToString(k); got != "64626173696300617373657431" {
		t.Fatalf("khóa = %s, khác ví dụ", got)
	}
	// Vòng về: giải mã lại ra đúng (ns, key).
	ns, key := decodeDataKey(k)
	t.Logf("KETQUA statekey_decode %s %s", ns, key)
	if ns != "basic" || key != "asset1" {
		t.Fatalf("giải mã sai: %s %s", ns, key)
	}
}
