// Kiểm chứng (ch02): kênh bật khả năng V3_0 không dựng được MSP loại Idemix,
// vì msp.New với IdemixNewOpts không nhận MSPv3_0.
// Ghép vào gói common/channelconfig bằng `go test -overlay`.
package channelconfig

import (
	"fmt"
	"testing"

	"github.com/hyperledger/fabric-lib-go/bccsp/sw"
	cb "github.com/hyperledger/fabric-protos-go-apiv2/common"
	mspprotos "github.com/hyperledger/fabric-protos-go-apiv2/msp"
	"github.com/hyperledger/fabric/common/capabilities"
	"github.com/hyperledger/fabric/msp"
)

func TestSachIdemixTrenKenhV30(t *testing.T) {
	csp, err := sw.NewDefaultSecurityLevelWithKeystore(sw.NewDummyKeyStore())
	if err != nil {
		t.Fatal(err)
	}
	for _, kn := range []string{"V2_0", "V3_0"} {
		ver := capabilities.NewChannelProvider(map[string]*cb.Capability{kn: {}}).MSPVersion()
		loi := sachGoiProposeMSP(NewMSPConfigHandler(ver, csp))
		biTuChoiVersion := contains(loi, "Version not recognized")
		t.Logf("KETQUA khả năng kênh %s -> MSPVersion=%d, bị từ chối vì phiên bản=%v; ProposeMSP(IDEMIX, cấu hình rỗng): %s", kn, ver, biTuChoiVersion, loi)
		if kn == "V3_0" && !biTuChoiVersion {
			t.Errorf("V3_0: mong đợi lỗi 'Version not recognized'")
		}
		if kn == "V2_0" && biTuChoiVersion {
			t.Errorf("V2_0: không mong đợi lỗi phiên bản")
		}
	}
}

// Với cấu hình rỗng, MSP Idemix đã qua được bước kiểm phiên bản sẽ dừng (panic) trong Setup;
// kiểm thử chỉ quan tâm lời gọi dừng ở bước nào.
func sachGoiProposeMSP(h *MSPConfigHandler) (loi string) {
	defer func() {
		if r := recover(); r != nil {
			loi = fmt.Sprintf("qua bước kiểm phiên bản, dừng trong Setup: %v", r)
		}
	}()
	_, err := h.ProposeMSP(&mspprotos.MSPConfig{Type: int32(msp.IDEMIX)})
	if err == nil {
		return "không lỗi"
	}
	return err.Error()
}

func contains(s, sub string) bool {
	for i := 0; i+len(sub) <= len(s); i++ {
		if s[i:i+len(sub)] == sub {
			return true
		}
	}
	return false
}
