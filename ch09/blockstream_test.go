/*
Thực nghiệm chương 9: phát hiện khối ghi dở. Ghi hai khối vào một tệp theo đúng
định dạng của kho khối (tiền tố độ dài varint + byte khối), nhưng cắt khối thứ
hai ở giữa, rồi đọc lại bằng blockfileStream của Fabric: khối đầu đọc được,
khối ghi dở trả về ErrUnexpectedEndOfBlockfile.
Ghép vào gói blkstorage bằng `go test -overlay`; không sửa code-fabric/.
*/

package blkstorage

import (
	"encoding/hex"
	"os"
	"path/filepath"
	"testing"

	"github.com/hyperledger/fabric-protos-go-apiv2/common"
	"google.golang.org/protobuf/encoding/protowire"
)

func khoiThu(num uint64, prev []byte, txs ...string) *common.Block {
	var data [][]byte
	for _, s := range txs {
		data = append(data, []byte(s))
	}
	return &common.Block{
		Header:   &common.BlockHeader{Number: num, PreviousHash: prev, DataHash: []byte{}},
		Data:     &common.BlockData{Data: data},
		Metadata: &common.BlockMetadata{Metadata: [][]byte{{}, {}, {}, {}, {}}},
	}
}

func TestSachKhoiGhiDo(t *testing.T) {
	dir := t.TempDir()
	s0, _ := serializeBlock(khoiThu(0, nil, "tx0", "tx1"))
	s1, _ := serializeBlock(khoiThu(1, nil, "tx2"))

	var buf []byte
	buf = append(buf, protowire.AppendVarint(nil, uint64(len(s0)))...)
	buf = append(buf, s0...)
	cat := len(s0) + len(protowire.AppendVarint(nil, uint64(len(s0))))
	// Khối 1: ghi đủ tiền tố độ dài nhưng chỉ ghi nửa số byte khối (ghi dở).
	buf = append(buf, protowire.AppendVarint(nil, uint64(len(s1)))...)
	buf = append(buf, s1[:len(s1)/2]...)
	t.Logf("KETQUA tep %d byte (khoi0 tron tai offset 0, khoi1 cat con nua)", len(buf))

	if err := os.WriteFile(filepath.Join(dir, "blockfile_000000"), buf, 0o644); err != nil {
		t.Fatal(err)
	}

	stream, err := newBlockfileStream(dir, 0, 0)
	if err != nil {
		t.Fatal(err)
	}
	defer stream.close()

	// Khối 0: đọc được trọn vẹn.
	b0, _, err := stream.nextBlockBytesAndPlacementInfo()
	if err != nil || len(b0) != len(s0) {
		t.Fatalf("doc khoi 0 that bai: err=%v len=%d", err, len(b0))
	}
	t.Logf("KETQUA khoi0 doc duoc %d byte, dau = %s", len(b0), hex.EncodeToString(b0[:4]))

	// Khối 1: ghi dở -> ErrUnexpectedEndOfBlockfile.
	_, _, err = stream.nextBlockBytesAndPlacementInfo()
	t.Logf("KETQUA khoi1 err = %v", err)
	if err != ErrUnexpectedEndOfBlockfile {
		t.Fatalf("mong ErrUnexpectedEndOfBlockfile, nhan %v", err)
	}
	_ = cat
}
