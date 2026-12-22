/*
Thực nghiệm chương 8: chạy bộ kiểm tra MVCC tầng hai của Fabric trên đúng khối
bốn giao dịch ở Mục 5.12 và ba biến thể, in mã kết quả từng giao dịch.

Tệp này được ghép vào gói core/ledger/kvledger/txmgmt/validation bằng
`go test -overlay` (xem chay.sh), nên dùng được các kiểu chưa xuất khẩu
(validator, block, transaction) và các trợ giúp của bộ kiểm thử gốc
(testEnvs, testHashFunc, getTestPubSimulationRWSet). Không sửa code-fabric/.
*/

package validation

import (
	"crypto/sha256"
	"fmt"
	"testing"

	"github.com/hyperledger/fabric-protos-go-apiv2/ledger/rwset/kvrwset"
	"github.com/hyperledger/fabric-protos-go-apiv2/peer"
	"github.com/hyperledger/fabric/core/ledger/internal/version"
	"github.com/hyperledger/fabric/core/ledger/kvledger/txmgmt/privacyenabledstate"
	"github.com/hyperledger/fabric/core/ledger/kvledger/txmgmt/rwsetutil"
	"github.com/stretchr/testify/require"
)

// bam cố định cho các tóm tắt truy vấn khoảng, giống hàm của bộ kiểm thử gốc.
var bamCh08 = func(data []byte) ([]byte, error) {
	h := sha256.New()
	h.Write(data)
	return h.Sum(nil), nil
}

// chayKhoi mô phỏng một khối ở số blkNum gồm các tập đọc-ghi đã cho, chạy bộ
// kiểm tra MVCC tuần tự, và trả về mã kết quả từng giao dịch theo thứ tự.
func chayKhoi(t *testing.T, val *validator, blkNum uint64, rwsets []*rwsetutil.TxRwSet) []peer.TxValidationCode {
	var trans []*transaction
	for i, rw := range rwsets {
		trans = append(trans, &transaction{
			id:             fmt.Sprintf("T%d", i),
			indexInBlock:   i,
			validationCode: peer.TxValidationCode_VALID,
			rwset:          rw,
		})
	}
	blk := &block{num: blkNum, txs: trans}
	_, _, err := val.validateAndPrepareBatch(blk, true)
	require.NoError(t, err)
	codes := make([]peer.TxValidationCode, len(blk.txs))
	for i, tx := range blk.txs {
		codes[i] = tx.validationCode
	}
	return codes
}

func inKetQua(t *testing.T, tieu string, nhan []string, codes []peer.TxValidationCode) {
	for i, c := range codes {
		t.Logf("KETQUA %s %s -> %d %s", tieu, nhan[i], int32(c), peer.TxValidationCode_name[int32(c)])
	}
}

// Trạng thái trước khối 7: cc:acct = 100 ở phiên bản (5,2); cc:log1 chưa tồn tại.
func dbTruocKhoi7(t *testing.T) *validator {
	env := testEnvs[levelDBtestEnvName]
	env.Init(t)
	t.Cleanup(env.Cleanup)
	db := env.GetDBHandle("TestCh08")
	batch := privacyenabledstate.NewUpdateBatch()
	batch.PubUpdates.Put("cc", "acct", []byte("100"), version.NewHeight(5, 2))
	require.NoError(t, db.ApplyPrivacyAwareUpdates(batch, version.NewHeight(5, 2)))
	return &validator{db: db, hashFunc: bamCh08}
}

// doc tạo một giao dịch đọc khóa ở phiên bản ver rồi ghi giá trị val vào khóa wkey.
// ver == nil nghĩa là đọc khóa chưa tồn tại; wkey == "" nghĩa là không ghi.
func txDocGhi(t *testing.T, rkey string, ver *version.Height, wkey, val string) *rwsetutil.TxRwSet {
	b := rwsetutil.NewRWSetBuilder()
	if rkey != "" {
		b.AddToReadSet("cc", rkey, ver)
	}
	if wkey != "" {
		b.AddToWriteSet("cc", wkey, []byte(val))
	}
	return getTestPubSimulationRWSet(t, b)[0]
}

// TestSachKhoiBonGiaoDich: khối 7 gồm T0..T3 đụng cùng khóa acct (Mục 5.12).
func TestSachKhoiBonGiaoDich(t *testing.T) {
	val := dbTruocKhoi7(t)
	v52 := version.NewHeight(5, 2)
	rwsets := []*rwsetutil.TxRwSet{
		txDocGhi(t, "acct", v52, "acct", "90"), // T0: đọc (5,2), ghi 90
		txDocGhi(t, "acct", v52, "acct", "80"), // T1: đọc (5,2), ghi 80
		txDocGhi(t, "", nil, "acct", "50"),     // T2: không đọc, ghi 50
		txDocGhi(t, "acct", v52, "log1", "x"),  // T3: đọc (5,2), ghi log1
	}
	codes := chayKhoi(t, val, 7, rwsets)
	inKetQua(t, "KHOI7", []string{"T0", "T1", "T2", "T3"}, codes)
	require.Equal(t, peer.TxValidationCode_VALID, codes[0])
	require.Equal(t, peer.TxValidationCode_MVCC_READ_CONFLICT, codes[1])
	require.Equal(t, peer.TxValidationCode_VALID, codes[2])
	require.Equal(t, peer.TxValidationCode_MVCC_READ_CONFLICT, codes[3])
}

// TestSachDocLechPhienBan: khối 8 có T4 đọc acct ở phiên bản cũ (5,2) trong khi
// trạng thái đã cam kết là (7,2) sau khối 7 (biến thể 2 của Mục 5.12).
func TestSachDocLechPhienBan(t *testing.T) {
	env := testEnvs[levelDBtestEnvName]
	env.Init(t)
	t.Cleanup(env.Cleanup)
	db := env.GetDBHandle("TestCh08b")
	batch := privacyenabledstate.NewUpdateBatch()
	batch.PubUpdates.Put("cc", "acct", []byte("50"), version.NewHeight(7, 2)) // sau khối 7
	require.NoError(t, db.ApplyPrivacyAwareUpdates(batch, version.NewHeight(7, 2)))
	val := &validator{db: db, hashFunc: bamCh08}

	rwsets := []*rwsetutil.TxRwSet{txDocGhi(t, "acct", version.NewHeight(5, 2), "acct", "40")}
	codes := chayKhoi(t, val, 8, rwsets)
	inKetQua(t, "KHOI8", []string{"T4"}, codes)
	require.Equal(t, peer.TxValidationCode_MVCC_READ_CONFLICT, codes[0])
}

// TestSachBanGhiMa: thay T3 bằng một giao dịch chạy truy vấn khoảng [acct, acd)
// thấy acct ở (5,2); sau khi T0, T2 đổi acct sang (7,2) trong cùng khối, giao
// dịch truy vấn khoảng nhận PHANTOM_READ_CONFLICT (biến thể 3 của Mục 5.12).
func TestSachBanGhiMa(t *testing.T) {
	val := dbTruocKhoi7(t)
	v52 := version.NewHeight(5, 2)

	t0 := txDocGhi(t, "acct", v52, "acct", "90") // T0: ghi acct = 90 -> (7,0)
	t2 := txDocGhi(t, "", nil, "acct", "50")     // T2: ghi acct = 50 -> (7,2)

	// T3': truy vấn khoảng [acct, acd), thấy acct ở (5,2), không đọc trực tiếp khóa nào.
	b := rwsetutil.NewRWSetBuilder()
	rqi := &kvrwset.RangeQueryInfo{StartKey: "acct", EndKey: "acd", ItrExhausted: true}
	rwsetutil.SetRawReads(rqi, []*kvrwset.KVRead{rwsetutil.NewKVRead("acct", v52)})
	b.AddToRangeQuerySet("cc", rqi)
	t3 := getTestPubSimulationRWSet(t, b)[0]

	codes := chayKhoi(t, val, 7, []*rwsetutil.TxRwSet{t0, t2, t3})
	inKetQua(t, "PHANTOM", []string{"T0", "T2", "T3'"}, codes)
	require.Equal(t, peer.TxValidationCode_VALID, codes[0])
	require.Equal(t, peer.TxValidationCode_VALID, codes[1])
	require.Equal(t, peer.TxValidationCode_PHANTOM_READ_CONFLICT, codes[2])
}
