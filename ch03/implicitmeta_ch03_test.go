// Chương 3: ngưỡng của chính sách gộp ANY, ALL, MAJORITY theo số nhóm con, trên mã của Fabric.
// Ghép vào gói common/policies bằng `go test -overlay`.
package policies

import (
	"errors"
	"fmt"
	"strings"
	"testing"

	cb "github.com/hyperledger/fabric-protos-go-apiv2/common"
	"github.com/hyperledger/fabric/msp"
	"github.com/hyperledger/fabric/protoutil"
	"google.golang.org/protobuf/proto"
)

type c3Policy struct{ thoa bool }

func (p c3Policy) EvaluateSignedData([]*protoutil.SignedData) error {
	if p.thoa {
		return nil
	}
	return errors.New("không thỏa")
}
func (p c3Policy) EvaluateIdentities([]msp.Identity) error { return p.EvaluateSignedData(nil) }

// c3Gop dựng chính sách gộp trên n nhóm con; k nhóm đầu thỏa chính sách con "Admins",
// thieu nhóm cuối không khai chính sách con đó.
func c3Gop(t *testing.T, rule cb.ImplicitMetaPolicy_Rule, n, k, thieu int) *ImplicitMetaPolicy {
	ms := map[string]*ManagerImpl{}
	for i := 0; i < n; i++ {
		m := &ManagerImpl{Policies: map[string]Policy{}}
		if i < n-thieu {
			m.Policies["Admins"] = c3Policy{thoa: i < k}
		}
		ms[fmt.Sprintf("Org%d", i+1)] = m
	}
	data, _ := proto.Marshal(&cb.ImplicitMetaPolicy{Rule: rule, SubPolicy: "Admins"})
	p, err := NewImplicitMetaPolicy(data, ms)
	if err != nil {
		t.Fatal(err)
	}
	return p
}

func TestSachCh03ChinhSachGop(t *testing.T) {
	for _, r := range []cb.ImplicitMetaPolicy_Rule{cb.ImplicitMetaPolicy_ANY, cb.ImplicitMetaPolicy_ALL, cb.ImplicitMetaPolicy_MAJORITY} {
		var s []string
		for n := 0; n <= 8; n++ {
			s = append(s, fmt.Sprintf("n=%d:%d", n, c3Gop(t, r, n, 0, 0).Threshold))
		}
		t.Logf("KETQUA ngưỡng %-9s %s", r.String()+":", strings.Join(s, "  "))
	}
	kq := func(p *ImplicitMetaPolicy) string {
		if p.EvaluateSignedData(nil) == nil {
			return "thỏa"
		}
		return "không thỏa"
	}
	t.Logf("KETQUA MAJORITY, 3 nhóm con, 1 nhóm thỏa: %s", kq(c3Gop(t, cb.ImplicitMetaPolicy_MAJORITY, 3, 1, 0)))
	t.Logf("KETQUA MAJORITY, 3 nhóm con, 2 nhóm thỏa: %s", kq(c3Gop(t, cb.ImplicitMetaPolicy_MAJORITY, 3, 2, 0)))
	p := c3Gop(t, cb.ImplicitMetaPolicy_MAJORITY, 3, 1, 1)
	t.Logf("KETQUA MAJORITY, 3 nhóm con trong đó 1 nhóm không khai chính sách con: ngưỡng %d trên %d; 1 nhóm thỏa: %s", p.Threshold, len(p.SubPolicies), kq(p))
	p = c3Gop(t, cb.ImplicitMetaPolicy_MAJORITY, 3, 2, 1)
	t.Logf("KETQUA MAJORITY, 3 nhóm con trong đó 1 nhóm không khai chính sách con; 2 nhóm thỏa: %s", kq(p))
	t.Logf("KETQUA MAJORITY, 4 nhóm con, 2 nhóm thỏa: %s", kq(c3Gop(t, cb.ImplicitMetaPolicy_MAJORITY, 4, 2, 0)))
	t.Logf("KETQUA ALL, 0 nhóm con: %s;  MAJORITY, 0 nhóm con: %s", kq(c3Gop(t, cb.ImplicitMetaPolicy_ALL, 0, 0, 0)), kq(c3Gop(t, cb.ImplicitMetaPolicy_MAJORITY, 0, 0, 0)))
}
