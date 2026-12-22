// Kiểm chứng (ch10): tập dữ liệu có blockToLive <= btlPullMargin (10) bị bộ kéo coi là
// "đã hoặc sắp bị xóa" ở mọi peer có chiều cao gần khối đang cam kết, nên không được kéo.
// Ghép vào gói gossip/privdata bằng `go test -overlay`; puller thử dùng btlPullMargin = 10.
package privdata

import (
	"bytes"
	"testing"

	proto "github.com/hyperledger/fabric-protos-go-apiv2/gossip"
	"github.com/hyperledger/fabric-protos-go-apiv2/peer"
	privdatacommon "github.com/hyperledger/fabric/gossip/privdata/common"
	"github.com/hyperledger/fabric/gossip/privdata/mocks"
	"github.com/hyperledger/fabric/gossip/util"
	"github.com/hyperledger/fabric/protoutil"
	"github.com/stretchr/testify/mock"
)

func sachKeo(t *testing.T, btl, khoi, chieuCaoP2 uint64) (daKeo, purged int) {
	gn := &gossipNetwork{}
	factoryMock := &mocks.CollectionAccessFactory{}
	accessPolicyMock := &mocks.CollectionAccessPolicy{}
	Setup(accessPolicyMock, 1, 2, func(data protoutil.SignedData) bool {
		return bytes.Equal(data.Identity, []byte("p1"))
	}, map[string]struct{}{"org1": {}, "org2": {}}, false)
	factoryMock.On("AccessPolicy", mock.Anything, mock.Anything).Return(accessPolicyMock, nil)

	policyStore := newCollectionStore().withPolicy("col1", btl).thatMapsTo("p1", "p2")
	p1 := gn.newPuller("p1", policyStore, factoryMock, membership(peerData{"p2", chieuCaoP2})...)
	p2 := gn.newPuller("p2", policyStore, factoryMock)

	dig := &proto.PvtDataDigest{TxId: "tx1", Collection: "col1", Namespace: "ns1", BlockSeq: khoi}
	store := Dig2PvtRWSetWithConfig{
		privdatacommon.DigKey{TxId: "tx1", Collection: "col1", Namespace: "ns1", BlockSeq: khoi}: &util.PrivateRWSetWithConfig{
			RWSet: newPRWSet(),
			CollectionConfig: &peer.CollectionConfig{Payload: &peer.CollectionConfig_StaticCollectionConfig{
				StaticCollectionConfig: &peer.StaticCollectionConfig{Name: "col1"},
			}},
		},
	}
	p2.PrivateDataRetriever.(*dataRetrieverMock).On("CollectionRWSet", mock.Anything, mock.Anything).Return(store, true, nil)

	d2s := (&digestsAndSourceFactory{}).mapDigest(toDigKey(dig)).toSources("p2").create()
	res, err := p1.fetch(d2s)
	if err != nil {
		t.Logf("fetch lỗi: %v", err)
		return 0, 0
	}
	return len(res.AvailableElements), len(res.PurgedElements)
}

func TestSachBTLNhoHonMargin(t *testing.T) {
	// Khối đang cam kết: 100. Peer nguồn p2 đã cam kết khối 100 nên chiều cao 101.
	cases := []struct {
		btl             uint64
		keo, coiLaDaXoa int
	}{
		{3, 0, 1},  // 101 + 10 >= 100 + 3
		{10, 0, 1}, // 111 >= 110
		{11, 0, 1}, // 111 >= 111
		{12, 1, 0}, // 111 <  112
		{100, 1, 0},
	}
	for _, c := range cases {
		keo, purged := sachKeo(t, c.btl, 100, 101)
		t.Logf("KETQUA BTL=%-3d khối=100 chiều cao nguồn=101 margin=10 -> kéo được=%d, bị coi là đã xóa=%d", c.btl, keo, purged)
		if keo != c.keo || purged != c.coiLaDaXoa {
			t.Errorf("BTL=%d: mong đợi kéo=%d, đã xóa=%d", c.btl, c.keo, c.coiLaDaXoa)
		}
	}
}
