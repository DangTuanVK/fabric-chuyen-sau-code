// Chương 3: biên dịch và đánh giá chính sách chữ ký trên mã của Fabric v3.1.5.
// Ghép vào gói common/cauthdsl bằng `go test -overlay`.
package cauthdsl

import (
	"errors"
	"fmt"
	"strings"
	"testing"
	"time"

	cb "github.com/hyperledger/fabric-protos-go-apiv2/common"
	mb "github.com/hyperledger/fabric-protos-go-apiv2/msp"
	"github.com/hyperledger/fabric/common/policydsl"
	"github.com/hyperledger/fabric/msp"
	"google.golang.org/protobuf/proto"
)

// c3ID là một định danh giả: thuộc tổ chức org với vai trò role (admin, peer, client),
// ten phân biệt hai định danh cùng tổ chức, cùng vai trò.
type c3ID struct{ org, role, ten string }

func (i *c3ID) ExpiresAt() time.Time { return time.Time{} }
func (i *c3ID) GetIdentifier() *msp.IdentityIdentifier {
	return &msp.IdentityIdentifier{Mspid: i.org, Id: i.ten}
}
func (i *c3ID) GetMSPIdentifier() string                    { return i.org }
func (i *c3ID) Validate() error                             { return nil }
func (i *c3ID) GetOrganizationalUnits() []*msp.OUIdentifier { return nil }
func (i *c3ID) Anonymous() bool                             { return false }
func (i *c3ID) Verify(msg []byte, sig []byte) error         { return nil }
func (i *c3ID) Serialize() ([]byte, error)                  { return []byte(i.ten), nil }
func (i *c3ID) SatisfiesPrincipal(p *mb.MSPPrincipal) error {
	r := &mb.MSPRole{}
	if err := proto.Unmarshal(p.Principal, r); err != nil {
		return err
	}
	if r.MspIdentifier != i.org {
		return errors.New("khác tổ chức")
	}
	if r.Role == mb.MSPRole_MEMBER || strings.EqualFold(r.Role.String(), i.role) {
		return nil
	}
	return errors.New("khác vai trò")
}

func c3Ten(p *mb.MSPPrincipal) string {
	r := &mb.MSPRole{}
	proto.Unmarshal(p.Principal, r)
	return r.MspIdentifier + "." + strings.ToLower(r.Role.String())
}

func c3Cay(r *cb.SignaturePolicy) string {
	switch t := r.Type.(type) {
	case *cb.SignaturePolicy_SignedBy:
		return fmt.Sprintf("SignedBy(%d)", t.SignedBy)
	case *cb.SignaturePolicy_NOutOf_:
		var cs []string
		for _, c := range t.NOutOf.Rules {
			cs = append(cs, c3Cay(c))
		}
		return fmt.Sprintf("NOutOf(%d, [%s])", t.NOutOf.N, strings.Join(cs, ", "))
	}
	return "?"
}

func c3DanhGia(t *testing.T, chinhSach string, ids ...*c3ID) bool {
	env, err := policydsl.FromString(chinhSach)
	if err != nil {
		t.Fatal(err)
	}
	f, err := compile(env.Rule, env.Identities)
	if err != nil {
		t.Fatal(err)
	}
	l := make([]msp.Identity, len(ids))
	for i, id := range ids {
		l[i] = id
	}
	return f(l, make([]bool, len(l)))
}

func c3Mo(ids []*c3ID) string {
	var s []string
	for _, i := range ids {
		s = append(s, i.ten)
	}
	return "{" + strings.Join(s, ", ") + "}"
}

func TestSachCh03ChinhSachChuKy(t *testing.T) {
	const P = "OutOf(2, 'Org1.admin', AND('Org2.member','Org3.member'), OR('Org4.member','Org1.member'))"
	env, err := policydsl.FromString(P)
	if err != nil {
		t.Fatal(err)
	}
	var ids []string
	for i, p := range env.Identities {
		ids = append(ids, fmt.Sprintf("%d: %s", i, c3Ten(p)))
	}
	t.Logf("KETQUA P = %s", P)
	t.Logf("KETQUA identities = [%s]", strings.Join(ids, "; "))
	t.Logf("KETQUA rule = %s", c3Cay(env.Rule))
	for _, s := range []string{"AND('A.member','B.member')", "OR('A.member','B.member')", "OutOf(3, 'A.member','B.member')", "OutOf(0, 'A.member','B.member')"} {
		e, err := policydsl.FromString(s)
		if err != nil {
			t.Logf("KETQUA %-34s -> lỗi: %v", s, err)
			continue
		}
		t.Logf("KETQUA %-34s -> %s", s, c3Cay(e.Rule))
	}

	a1 := &c3ID{"Org1", "admin", "Org1 admin"}
	c1 := &c3ID{"Org1", "client", "Org1 client"}
	p2 := &c3ID{"Org2", "peer", "Org2 peer"}
	p3 := &c3ID{"Org3", "peer", "Org3 peer"}
	p4 := &c3ID{"Org4", "peer", "Org4 peer"}
	t.Logf("KETQUA Đánh giá P:")
	for _, tap := range [][]*c3ID{{a1, p4}, {a1}, {p2, p3, c1}, {p2, a1}, {a1, c1}, {c1, a1}} {
		t.Logf("KETQUA   %-36s -> thỏa=%v", c3Mo(tap), c3DanhGia(t, P, tap...))
	}

	a := &c3ID{"A", "client", "a"}
	a2 := &c3ID{"A", "client", "a2"}
	b := &c3ID{"B", "client", "b"}
	t.Logf("KETQUA Thứ tự nhánh:")
	for _, c := range []struct {
		cs  string
		tap []*c3ID
	}{
		{"AND(OR('A.member','B.member'), 'A.member')", []*c3ID{a, b}},
		{"AND('A.member', OR('A.member','B.member'))", []*c3ID{a, b}},
		{"AND(OR('A.member','B.member'), 'A.member')", []*c3ID{a, a2, b}},
		{"OutOf(2, 'A.member', 'A.member', 'A.member')", []*c3ID{a}},
		{"OutOf(2, 'A.member', 'A.member', 'A.member')", []*c3ID{a, a2}},
	} {
		t.Logf("KETQUA   %-44s %-12s -> thỏa=%v", c.cs, c3Mo(c.tap), c3DanhGia(t, c.cs, c.tap...))
	}
}
