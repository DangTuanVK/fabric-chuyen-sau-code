// Kiểm chứng (ch02): khi bật NodeOUs, chứng thư nằm trong admincerts đã bị đưa vào CRL
// vẫn thỏa principal ADMIN, dù Validate báo chứng thư đã bị thu hồi.
// Ghép vào gói msp bằng `go test -overlay`. CA, chứng thư và CRL sinh ngay trong kiểm thử.
package msp

import (
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/pem"
	"math/big"
	"testing"
	"time"

	"github.com/hyperledger/fabric-lib-go/bccsp/sw"
	m "github.com/hyperledger/fabric-protos-go-apiv2/msp"
	"google.golang.org/protobuf/proto"
)

func sachTaoMSP(t *testing.T, nodeOUs, coCRL bool) (MSP, []byte, error) {
	now := time.Now()
	caKey, _ := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	caTpl := &x509.Certificate{
		SerialNumber: big.NewInt(1), Subject: pkix.Name{CommonName: "ca.org1", Organization: []string{"org1"}},
		NotBefore: now.Add(-time.Hour), NotAfter: now.Add(24 * time.Hour),
		IsCA: true, BasicConstraintsValid: true,
		KeyUsage:     x509.KeyUsageCertSign | x509.KeyUsageCRLSign | x509.KeyUsageDigitalSignature,
		SubjectKeyId: []byte{1, 2, 3, 4},
	}
	caDER, err := x509.CreateCertificate(rand.Reader, caTpl, caTpl, &caKey.PublicKey, caKey)
	if err != nil {
		t.Fatal(err)
	}
	caCert, _ := x509.ParseCertificate(caDER)

	admKey, _ := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	admTpl := &x509.Certificate{
		SerialNumber: big.NewInt(42),
		Subject:      pkix.Name{CommonName: "Admin@org1", OrganizationalUnit: []string{"client"}},
		NotBefore:    now.Add(-time.Hour), NotAfter: now.Add(24 * time.Hour),
		KeyUsage: x509.KeyUsageDigitalSignature,
	}
	admDER, err := x509.CreateCertificate(rand.Reader, admTpl, caCert, &admKey.PublicKey, caKey)
	if err != nil {
		t.Fatal(err)
	}
	caPEM := pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: caDER})
	admPEM := pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: admDER})

	conf := &m.FabricMSPConfig{Name: "Org1MSP", RootCerts: [][]byte{caPEM}, Admins: [][]byte{admPEM}}
	if coCRL {
		crlDER, err := x509.CreateRevocationList(rand.Reader, &x509.RevocationList{
			Number: big.NewInt(1), ThisUpdate: now.Add(-time.Minute), NextUpdate: now.Add(time.Hour),
			RevokedCertificateEntries: []x509.RevocationListEntry{{SerialNumber: big.NewInt(42), RevocationTime: now.Add(-time.Minute)}},
		}, caCert, caKey)
		if err != nil {
			t.Fatal(err)
		}
		conf.RevocationList = [][]byte{pem.EncodeToMemory(&pem.Block{Type: "X509 CRL", Bytes: crlDER})}
	}
	if nodeOUs {
		ou := func(s string) *m.FabricOUIdentifier { return &m.FabricOUIdentifier{OrganizationalUnitIdentifier: s} }
		conf.FabricNodeOus = &m.FabricNodeOUs{Enable: true, ClientOuIdentifier: ou("client"),
			PeerOuIdentifier: ou("peer"), AdminOuIdentifier: ou("admin"), OrdererOuIdentifier: ou("orderer")}
	}
	confBytes, _ := proto.Marshal(conf)

	csp, err := sw.NewDefaultSecurityLevelWithKeystore(sw.NewDummyKeyStore())
	if err != nil {
		t.Fatal(err)
	}
	inst, err := newBccspMsp(MSPv3_0, csp)
	if err != nil {
		t.Fatal(err)
	}
	sid, _ := proto.Marshal(&m.SerializedIdentity{Mspid: "Org1MSP", IdBytes: admPEM})
	return inst, sid, inst.Setup(&m.MSPConfig{Type: int32(FABRIC), Config: confBytes})
}

func sachVaiTro(role m.MSPRole_MSPRoleType) *m.MSPPrincipal {
	b, _ := proto.Marshal(&m.MSPRole{MspIdentifier: "Org1MSP", Role: role})
	return &m.MSPPrincipal{PrincipalClassification: m.MSPPrincipal_ROLE, Principal: b}
}

func TestSachAdminBiThuHoi(t *testing.T) {
	// Đối chứng 1: NodeOUs bật, không có CRL.
	inst, sid, err := sachTaoMSP(t, true, false)
	if err != nil {
		t.Fatalf("Setup (NodeOUs, không CRL) lỗi: %v", err)
	}
	id, err := inst.DeserializeIdentity(sid)
	if err != nil {
		t.Fatal(err)
	}
	t.Logf("KETQUA NodeOUs bật, không CRL: Validate=%v ADMIN=%v", inst.Validate(id), id.SatisfiesPrincipal(sachVaiTro(m.MSPRole_ADMIN)))

	// Đối chứng 2: NodeOUs tắt, admin nằm trong CRL.
	_, _, err = sachTaoMSP(t, false, true)
	t.Logf("KETQUA NodeOUs tắt, admin trong CRL: Setup lỗi: %v", err)
	if err == nil {
		t.Errorf("NodeOUs tắt: mong đợi Setup từ chối admin đã bị thu hồi")
	}

	// Trường hợp cần kiểm: NodeOUs bật, admin nằm trong CRL.
	inst, sid, err = sachTaoMSP(t, true, true)
	t.Logf("KETQUA NodeOUs bật, admin trong CRL: Setup lỗi: %v", err)
	if err != nil {
		t.Fatalf("giả thuyết sai: Setup đã từ chối")
	}
	id, err = inst.DeserializeIdentity(sid)
	if err != nil {
		t.Fatal(err)
	}
	vErr := inst.Validate(id)
	aErr := id.SatisfiesPrincipal(sachVaiTro(m.MSPRole_ADMIN))
	mErr := id.SatisfiesPrincipal(sachVaiTro(m.MSPRole_MEMBER))
	cErr := id.SatisfiesPrincipal(sachVaiTro(m.MSPRole_CLIENT))
	t.Logf("KETQUA NodeOUs bật, admin trong CRL: Validate lỗi: %v", vErr)
	t.Logf("KETQUA NodeOUs bật, admin trong CRL: principal ADMIN lỗi: %v", aErr)
	t.Logf("KETQUA NodeOUs bật, admin trong CRL: principal MEMBER lỗi: %v", mErr)
	t.Logf("KETQUA NodeOUs bật, admin trong CRL: principal CLIENT lỗi: %v", cErr)
	if vErr == nil || mErr == nil || cErr == nil {
		t.Errorf("mong đợi Validate, MEMBER và CLIENT đều từ chối chứng thư đã thu hồi")
	}
	if aErr != nil {
		t.Errorf("giả thuyết sai: principal ADMIN đã từ chối: %v", aErr)
	}
}
