// Chương 6: chạy bộ cắt khối thật của Fabric trên ví dụ tính tay của sách.
// Tham số: MaxMessageCount = 4, PreferredMaxBytes = 1000. Dãy kích thước: 300, 400, 500, 200, 1500, 100, 100, 100, 100.
// Tệp được ghép vào gói orderer/common/blockcutter bằng go test -overlay (xem chay.sh của code/kiemchung).
package blockcutter_test

import (
	"fmt"
	"strings"
	"testing"

	cb "github.com/hyperledger/fabric-protos-go-apiv2/common"
	ab "github.com/hyperledger/fabric-protos-go-apiv2/orderer"
	"github.com/hyperledger/fabric/orderer/common/blockcutter"
	"github.com/hyperledger/fabric/orderer/common/blockcutter/mock"
)

func TestSachCatKhoi(t *testing.T) {
	cfg := &mock.OrdererConfig{}
	cfg.BatchSizeReturns(&ab.BatchSize{MaxMessageCount: 4, PreferredMaxBytes: 1000, AbsoluteMaxBytes: 3000})
	fetcher := &mock.OrdererConfigFetcher{}
	fetcher.OrdererConfigReturns(cfg, true)
	hist := &mock.MetricsHistogram{}
	hist.WithReturns(hist)
	bc := blockcutter.NewReceiverImpl("kenh", fetcher, &blockcutter.Metrics{BlockFillDuration: hist})

	ten := func(lo []*cb.Envelope) string {
		var s []string
		for _, e := range lo {
			s = append(s, fmt.Sprint(len(e.Payload)+len(e.Signature)))
		}
		return "[" + strings.Join(s, ", ") + "]"
	}
	var cho []int
	for i, kt := range []int{300, 400, 500, 200, 1500, 100, 100, 100, 100} {
		los, pending := bc.Ordered(&cb.Envelope{Payload: make([]byte, kt-10), Signature: make([]byte, 10)})
		var cat []string
		n := 0
		for _, lo := range los {
			cat = append(cat, ten(lo))
			n += len(lo)
		}
		cho = append(cho, kt)
		cho = cho[min(n, len(cho)):]
		if !pending {
			cho = nil
		}
		c := "không"
		if len(cat) > 0 {
			c = strings.Join(cat, " và ")
		}
		t.Logf("KETQUA thông điệp %d (%4d byte): cắt %-24s đang chờ %v, pending=%v", i+1, kt, c+";", cho, pending)
	}
	t.Logf("KETQUA Cut() khi hết giờ: %s", ten(bc.Cut()))
}
