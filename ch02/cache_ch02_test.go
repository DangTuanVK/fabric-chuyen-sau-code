// Chương 2: (1) bộ đệm second-chance của MSP trên ví dụ ba ô; (2) lần theo ngăn xếp lời gọi
// khi kiểm một định danh qua lớp đệm. Ghép vào gói msp/cache bằng `go test -overlay`.
package cache

import (
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/pem"
	"fmt"
	"math/big"
	"strings"
	"testing"
	"time"

	"github.com/hyperledger/fabric-lib-go/bccsp/sw"
	m "github.com/hyperledger/fabric-protos-go-apiv2/msp"
	"github.com/hyperledger/fabric/msp"
	"google.golang.org/protobuf/proto"
)

func c2TrangThai(c *secondChanceCache) string {
	var o []string
	for i, it := range c.items {
		s := "-"
		if it != nil {
			s = fmt.Sprintf("%s/%d", it.key, it.referenced)
		}
		if i == c.position {
			s = ">" + s
		}
		o = append(o, s)
	}
	return "[" + strings.Join(o, "  ") + "]"
}

func TestSachCh02SecondChance(t *testing.T) {
	c := newSecondChanceCache(3)
	buoc := func(ten string, f func()) {
		f()
		t.Logf("KETQUA %-8s %s", ten, c2TrangThai(c))
	}
	buoc("add A", func() { c.add("A", 1) })
	buoc("add B", func() { c.add("B", 1) })
	buoc("add C", func() { c.add("C", 1) })
	buoc("get A", func() { c.get("A") })
	buoc("add D", func() { c.add("D", 1) })
	buoc("get C", func() { c.get("C") })
	buoc("add E", func() { c.add("E", 1) })
	_, coB := c.get("B")
	_, coA := c.get("A")
	t.Logf("KETQUA còn B: %v, còn A: %v", coB, coA)
}

func TestSachCh02LanTheo(t *testing.T) {
	now := time.Now()
	caKey, _ := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	caTpl := &x509.Certificate{SerialNumber: big.NewInt(1), Subject: pkix.Name{CommonName: "ca.org1"},
		NotBefore: now.Add(-time.Hour), NotAfter: now.Add(24 * time.Hour), IsCA: true, BasicConstraintsValid: true,
		KeyUsage: x509.KeyUsageCertSign | x509.KeyUsageCRLSign, SubjectKeyId: []byte{1, 2, 3, 4}}
	caDER, _ := x509.CreateCertificate(rand.Reader, caTpl, caTpl, &caKey.PublicKey, caKey)
	caCert, _ := x509.ParseCertificate(caDER)
	key, _ := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	tpl := &x509.Certificate{SerialNumber: big.NewInt(2), Subject: pkix.Name{CommonName: "user", OrganizationalUnit: []string{"client"}},
		NotBefore: now.Add(-time.Hour), NotAfter: now.Add(24 * time.Hour), KeyUsage: x509.KeyUsageDigitalSignature}
	der, _ := x509.CreateCertificate(rand.Reader, tpl, caCert, &key.PublicKey, caKey)
	p := func(b []byte) []byte { return pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: b}) }
	ou := func(s string) *m.FabricOUIdentifier { return &m.FabricOUIdentifier{OrganizationalUnitIdentifier: s} }
	conf, _ := proto.Marshal(&m.FabricMSPConfig{Name: "Org1MSP", RootCerts: [][]byte{p(caDER)},
		FabricNodeOus: &m.FabricNodeOUs{Enable: true, ClientOuIdentifier: ou("client"), PeerOuIdentifier: ou("peer"),
			AdminOuIdentifier: ou("admin"), OrdererOuIdentifier: ou("orderer")}})

	csp, _ := sw.NewDefaultSecurityLevelWithKeystore(sw.NewDummyKeyStore())
	inner, err := msp.New(&msp.BCCSPNewOpts{NewBaseOpts: msp.NewBaseOpts{Version: msp.MSPv3_0}}, csp)
	if err != nil {
		t.Fatal(err)
	}
	cached, _ := New(inner)
	if err := cached.Setup(&m.MSPConfig{Type: int32(msp.FABRIC), Config: conf}); err != nil {
		t.Fatal(err)
	}
	sid, _ := proto.Marshal(&m.SerializedIdentity{Mspid: "Org1MSP", IdBytes: p(der)})
	id, err := cached.DeserializeIdentity(sid)
	if err != nil {
		t.Fatal(err)
	}
	t.Setenv("SACH_VET", "1")
	if err := id.Validate(); err != nil {
		t.Fatal(err)
	}
}
