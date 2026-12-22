// Kiểm chứng (ch11): Registrar.UpdateChannel trả lỗi sớm mà không mở khóa r.lock,
// nên lời gọi kế tiếp cần khóa (ChannelList) bị treo.
// Ghép vào gói orderer/common/multichannel bằng `go test -overlay`.
package multichannel

import (
	"testing"
	"time"

	"github.com/hyperledger/fabric-lib-go/bccsp/sw"
	"github.com/hyperledger/fabric-lib-go/common/metrics/disabled"
	cb "github.com/hyperledger/fabric-protos-go-apiv2/common"
	"github.com/hyperledger/fabric/orderer/common/localconfig"
	"github.com/hyperledger/fabric/orderer/common/types"
	"github.com/hyperledger/fabric/orderer/consensus"
)

func TestSachUpdateChannelKhongMoKhoa(t *testing.T) {
	csp, err := sw.NewDefaultSecurityLevelWithKeystore(sw.NewDummyKeyStore())
	if err != nil {
		t.Fatal(err)
	}
	lf := newFactory(t.TempDir())
	defer lf.Close()
	r := NewRegistrar(localconfig.TopLevel{}, lf, mockCrypto(), &disabled.Provider{}, csp, nil)
	r.Initialize(map[string]consensus.Consenter{})

	goiChannelList := func() bool {
		xong := make(chan struct{})
		go func() { r.ChannelList(); close(xong) }()
		select {
		case <-xong:
			return true
		case <-time.After(3 * time.Second):
			return false
		}
	}

	truoc := goiChannelList()
	t.Logf("KETQUA ChannelList trước UpdateChannel: trả về=%v", truoc)
	if !truoc {
		t.Fatal("ChannelList phải trả về khi chưa có gì giữ khóa")
	}

	_, err = r.UpdateChannel("kenh-khong-ton-tai", &cb.Envelope{})
	t.Logf("KETQUA UpdateChannel(kênh không tồn tại) lỗi: %v", err)
	if err != types.ErrChannelNotExist {
		t.Fatalf("mong đợi ErrChannelNotExist, nhận %v", err)
	}

	sau := goiChannelList()
	t.Logf("KETQUA ChannelList sau UpdateChannel lỗi: trả về trong 3 giây=%v", sau)
	if sau {
		t.Errorf("giả thuyết sai: ChannelList vẫn trả về, tức khóa đã được mở")
	}
}
