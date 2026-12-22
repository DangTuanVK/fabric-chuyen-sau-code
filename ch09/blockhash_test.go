/*
Thực nghiệm chương 9: tính băm dữ liệu khối và băm đầu khối bằng chính hàm của
Fabric (protoutil), đối chiếu với ví dụ tính tay ở bam_khoi.py.
Ghép vào gói protoutil bằng `go test -overlay` (xem chay.sh); không sửa code-fabric/.
*/

package protoutil

import (
	"encoding/hex"
	"testing"

	cb "github.com/hyperledger/fabric-protos-go-apiv2/common"
)

func TestSachBamKhoi(t *testing.T) {
	// Khối 0: Data = ["tx0", "tx1"], PreviousHash rỗng.
	dh0 := ComputeBlockDataHash(&cb.BlockData{Data: [][]byte{[]byte("tx0"), []byte("tx1")}})
	hdr0 := &cb.BlockHeader{Number: 0, PreviousHash: nil, DataHash: dh0}
	h0 := BlockHeaderHash(hdr0)
	t.Logf("KETQUA DataHash_0 %s", hex.EncodeToString(dh0))
	t.Logf("KETQUA header_0 %s", hex.EncodeToString(BlockHeaderBytes(hdr0)))
	t.Logf("KETQUA H_0 %s", hex.EncodeToString(h0))

	// Khối 1: Data = ["tx2"], PreviousHash = H_0.
	dh1 := ComputeBlockDataHash(&cb.BlockData{Data: [][]byte{[]byte("tx2")}})
	h1 := BlockHeaderHash(&cb.BlockHeader{Number: 1, PreviousHash: h0, DataHash: dh1})
	t.Logf("KETQUA DataHash_1 %s", hex.EncodeToString(dh1))
	t.Logf("KETQUA H_1 %s", hex.EncodeToString(h1))

	if got := hex.EncodeToString(h0); got != "804bd5765db912f2946534b3ebc84d3e010e518696bdc30211e04e82fa30c402" {
		t.Fatalf("H_0 = %s, khác ví dụ tính tay", got)
	}
	if got := hex.EncodeToString(h1); got != "70cc54dd031b00b4c876ba449f0a0b8078f3854dc57de331a61806ad70a9bdd1" {
		t.Fatalf("H_1 = %s, khác ví dụ tính tay", got)
	}

	// Nối không phân cách: ["ab","c"] và ["a","bc"] cho cùng băm dữ liệu.
	a := ComputeBlockDataHash(&cb.BlockData{Data: [][]byte{[]byte("ab"), []byte("c")}})
	b := ComputeBlockDataHash(&cb.BlockData{Data: [][]byte{[]byte("a"), []byte("bc")}})
	t.Logf("KETQUA noi_abc %s", hex.EncodeToString(a))
	if hex.EncodeToString(a) != hex.EncodeToString(b) {
		t.Fatalf("hai cách chia cho băm khác nhau")
	}
}
