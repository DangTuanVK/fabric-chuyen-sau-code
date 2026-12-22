// Chương 2: các thực nghiệm trên MSP và BCCSP của Fabric v3.1.5.
// Tệp này được ghép vào gói msp bằng `go test -overlay` (xem chay.sh); CA, chứng thư và CRL
// được sinh ngay trong kiểm thử nên kết quả không phụ thuộc mạng thử.
package msp

import (
	"crypto"
	"crypto/ecdsa"
	"crypto/ed25519"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/sha256"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/asn1"
	"encoding/hex"
	"encoding/pem"
	"fmt"
	"math/big"
	"sort"
	"strings"
	"testing"
	"time"

	"github.com/hyperledger/fabric-lib-go/bccsp"
	"github.com/hyperledger/fabric-lib-go/bccsp/sw"
	"github.com/hyperledger/fabric-lib-go/bccsp/utils"
	m "github.com/hyperledger/fabric-protos-go-apiv2/msp"
	"google.golang.org/protobuf/proto"
)

const c2MSPID = "Org1MSP"

type c2CA struct {
	cert *x509.Certificate
	key  *ecdsa.PrivateKey
	pem  []byte
}

var c2Serial = int64(100)

func c2PEM(der []byte) []byte {
	return pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: der})
}

func c2NewCA(t *testing.T, cn string, cha *c2CA) *c2CA {
	key, _ := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	c2Serial++
	now := time.Now()
	tpl := &x509.Certificate{
		SerialNumber: big.NewInt(c2Serial), Subject: pkix.Name{CommonName: cn, Organization: []string{"org1"}},
		NotBefore: now.Add(-365 * 24 * time.Hour), NotAfter: now.Add(3650 * 24 * time.Hour),
		IsCA: true, BasicConstraintsValid: true,
		KeyUsage:     x509.KeyUsageCertSign | x509.KeyUsageCRLSign | x509.KeyUsageDigitalSignature,
		SubjectKeyId: []byte(cn),
	}
	signer, signKey := tpl, key
	if cha != nil {
		signer, signKey = cha.cert, cha.key
	}
	der, err := x509.CreateCertificate(rand.Reader, tpl, signer, &key.PublicKey, signKey)
	if err != nil {
		t.Fatal(err)
	}
	cert, _ := x509.ParseCertificate(der)
	return &c2CA{cert: cert, key: key, pem: c2PEM(der)}
}

type c2Leaf struct {
	pem    []byte
	cert   *x509.Certificate
	ecKey  *ecdsa.PrivateKey
	edKey  ed25519.PrivateKey
	serial *big.Int
}

type c2Opt struct {
	ous       []string
	ed        bool
	notBefore time.Time
	notAfter  time.Time
	sCao      bool // ép chữ ký của CA trên chứng thư về dạng S cao
}

func c2NewLeaf(t *testing.T, ca *c2CA, cn string, o c2Opt) *c2Leaf {
	c2Serial++
	now := time.Now()
	if o.notBefore.IsZero() {
		o.notBefore = now.Add(-time.Hour)
	}
	if o.notAfter.IsZero() {
		o.notAfter = now.Add(24 * time.Hour)
	}
	tpl := &x509.Certificate{
		SerialNumber: big.NewInt(c2Serial),
		Subject:      pkix.Name{CommonName: cn, OrganizationalUnit: o.ous},
		NotBefore:    o.notBefore, NotAfter: o.notAfter,
		KeyUsage: x509.KeyUsageDigitalSignature,
	}
	l := &c2Leaf{serial: tpl.SerialNumber}
	var pub crypto.PublicKey
	if o.ed {
		p, k, _ := ed25519.GenerateKey(rand.Reader)
		l.edKey, pub = k, p
	} else {
		k, _ := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
		l.ecKey, pub = k, &k.PublicKey
	}
	der, err := x509.CreateCertificate(rand.Reader, tpl, ca.cert, pub, ca.key)
	if err != nil {
		t.Fatal(err)
	}
	if o.sCao {
		der = c2EpSCao(t, der)
	}
	l.cert, err = x509.ParseCertificate(der)
	if err != nil {
		t.Fatal(err)
	}
	l.pem = c2PEM(der)
	return l
}

type c2CertASN1 struct {
	TBS asn1.RawValue
	Alg asn1.RawValue
	Sig asn1.BitString
}

// c2ChuKyCA trả về (r, s) của chữ ký CA trên một chứng thư dạng DER.
func c2ChuKyCA(t *testing.T, der []byte) (c2CertASN1, *big.Int, *big.Int) {
	var c c2CertASN1
	if _, err := asn1.Unmarshal(der, &c); err != nil {
		t.Fatal(err)
	}
	r, s, err := utils.UnmarshalECDSASignature(c.Sig.RightAlign())
	if err != nil {
		t.Fatal(err)
	}
	return c, r, s
}

func c2EpSCao(t *testing.T, der []byte) []byte {
	c, r, s := c2ChuKyCA(t, der)
	N := elliptic.P256().Params().N
	half := new(big.Int).Rsh(N, 1)
	if s.Cmp(half) <= 0 {
		s = new(big.Int).Sub(N, s)
	}
	sig, _ := utils.MarshalECDSASignature(r, s)
	c.Sig = asn1.BitString{Bytes: sig, BitLength: len(sig) * 8}
	out, err := asn1.Marshal(c)
	if err != nil {
		t.Fatal(err)
	}
	return out
}

func c2CSP(t *testing.T) bccsp.BCCSP {
	csp, err := sw.NewDefaultSecurityLevelWithKeystore(sw.NewDummyKeyStore())
	if err != nil {
		t.Fatal(err)
	}
	return csp
}

type c2Conf struct {
	roots, inters, admins, crls [][]byte
	nodeOUs                     bool
	ver                         MSPVersion
}

func c2NewMSP(t *testing.T, c c2Conf) (MSP, error) {
	conf := &m.FabricMSPConfig{Name: c2MSPID, RootCerts: c.roots, IntermediateCerts: c.inters, Admins: c.admins, RevocationList: c.crls}
	if c.nodeOUs {
		ou := func(s string) *m.FabricOUIdentifier { return &m.FabricOUIdentifier{OrganizationalUnitIdentifier: s} }
		conf.FabricNodeOus = &m.FabricNodeOUs{Enable: true, ClientOuIdentifier: ou("client"),
			PeerOuIdentifier: ou("peer"), AdminOuIdentifier: ou("admin"), OrdererOuIdentifier: ou("orderer")}
	}
	b, _ := proto.Marshal(conf)
	inst, err := newBccspMsp(c.ver, c2CSP(t))
	if err != nil {
		t.Fatal(err)
	}
	return inst, inst.Setup(&m.MSPConfig{Type: int32(FABRIC), Config: b})
}

func c2ID(t *testing.T, inst MSP, l *c2Leaf) Identity {
	sid, _ := proto.Marshal(&m.SerializedIdentity{Mspid: c2MSPID, IdBytes: l.pem})
	id, err := inst.DeserializeIdentity(sid)
	if err != nil {
		t.Fatalf("DeserializeIdentity: %v", err)
	}
	return id
}

func c2Role(role m.MSPRole_MSPRoleType) *m.MSPPrincipal {
	b, _ := proto.Marshal(&m.MSPRole{MspIdentifier: c2MSPID, Role: role})
	return &m.MSPPrincipal{PrincipalClassification: m.MSPPrincipal_ROLE, Principal: b}
}

func c2Loi(err error) string {
	if err == nil {
		return "hợp lệ"
	}
	s := err.Error()
	if i := strings.Index(s, " [["); i >= 0 {
		s = s[:i]
	}
	if i := strings.Index(s, ": current time"); i >= 0 {
		s = s[:i]
	}
	return "lỗi: " + s
}

// ---------------------------------------------------------------------------------------------

// Tỉ lệ S cao và độ dài chữ ký DER: ecdsa.Sign của Go so với BCCSP của Fabric.
func TestSachCh02LowS(t *testing.T) {
	const lan = 2000
	csp := c2CSP(t)
	digest := sha256.Sum256([]byte("thong diep"))
	N := elliptic.P256().Params().N
	half := new(big.Int).Rsh(N, 1)

	dem := func(ten string, ky func() []byte) {
		cao := 0
		dai := map[int]int{}
		for i := 0; i < lan; i++ {
			sig := ky()
			_, s, err := utils.UnmarshalECDSASignature(sig)
			if err != nil {
				t.Fatal(err)
			}
			if s.Cmp(half) > 0 {
				cao++
			}
			dai[len(sig)]++
		}
		var ks []int
		for k := range dai {
			ks = append(ks, k)
		}
		sort.Ints(ks)
		var ps []string
		for _, k := range ks {
			ps = append(ps, fmt.Sprintf("%d byte: %d", k, dai[k]))
		}
		t.Logf("KETQUA %-22s %d chữ ký, S cao: %d (%.1f%%); độ dài DER: %s", ten, lan, cao, 100*float64(cao)/lan, strings.Join(ps, ", "))
	}

	goKey, _ := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	dem("ecdsa.Sign của Go:", func() []byte {
		r, s, _ := ecdsa.Sign(rand.Reader, goKey, digest[:])
		sig, _ := utils.MarshalECDSASignature(r, s)
		return sig
	})
	k, err := csp.KeyGen(&bccsp.ECDSAP256KeyGenOpts{Temporary: true})
	if err != nil {
		t.Fatal(err)
	}
	dem("BCCSP sw của Fabric:", func() []byte {
		sig, err := csp.Sign(k, digest[:], nil)
		if err != nil {
			t.Fatal(err)
		}
		return sig
	})

	// Cùng một chữ ký hợp lệ ở hai dạng (r, s) và (r, n-s).
	sig, _ := csp.Sign(k, digest[:], nil)
	pub, _ := k.PublicKey()
	ok, err := csp.Verify(pub, sig, digest[:], nil)
	t.Logf("KETQUA Verify dạng low-S: hợp lệ=%v, lỗi=%v", ok, err)
	r, s, _ := utils.UnmarshalECDSASignature(sig)
	sigCao, _ := utils.MarshalECDSASignature(r, new(big.Int).Sub(N, s))
	ok, err = csp.Verify(pub, sigCao, digest[:], nil)
	loi := fmt.Sprint(err)
	if i := strings.Index(loi, "half the order"); i > 0 {
		loi = loi[:i+len("half the order")]
	}
	t.Logf("KETQUA Verify dạng S cao (r, n-s): hợp lệ=%v, lỗi=%s", ok, loi)
	if ok || err == nil {
		t.Errorf("BCCSP phải từ chối S cao")
	}
}

// Chứng thư có chữ ký CA dạng S cao được MSP đổi về low-S khi giải tuần tự.
func TestSachCh02Sanitize(t *testing.T) {
	ca := c2NewCA(t, "ca.org1", nil)
	leaf := c2NewLeaf(t, ca, "peer0", c2Opt{ous: []string{"peer"}, sCao: true})
	inst, err := c2NewMSP(t, c2Conf{roots: [][]byte{ca.pem}, nodeOUs: true, ver: MSPv3_0})
	if err != nil {
		t.Fatal(err)
	}
	half := new(big.Int).Rsh(elliptic.P256().Params().N, 1)
	_, _, s0 := c2ChuKyCA(t, leaf.cert.Raw)
	t.Logf("KETQUA chứng thư đầu vào: %d byte DER, chữ ký CA có S cao=%v", len(leaf.cert.Raw), s0.Cmp(half) > 0)
	t.Logf("KETQUA IsWellFormed(đầu vào): %v", inst.IsWellFormed(&m.SerializedIdentity{Mspid: c2MSPID, IdBytes: leaf.pem}))

	id := c2ID(t, inst, leaf)
	ser, _ := id.Serialize()
	sid := &m.SerializedIdentity{}
	proto.Unmarshal(ser, sid)
	blk, _ := pem.Decode(sid.IdBytes)
	_, _, s1 := c2ChuKyCA(t, blk.Bytes)
	t.Logf("KETQUA chứng thư sau Serialize(): %d byte DER, chữ ký CA có S cao=%v, trùng byte với đầu vào=%v",
		len(blk.Bytes), s1.Cmp(half) > 0, string(blk.Bytes) == string(leaf.cert.Raw))
	h0, h1 := sha256.Sum256(leaf.cert.Raw), sha256.Sum256(blk.Bytes)
	idHex := id.GetIdentifier().Id
	t.Logf("KETQUA Id của định danh = SHA-256(chứng thư đã đổi về low-S): %v; = SHA-256(chứng thư đầu vào): %v",
		idHex == hex.EncodeToString(h1[:]), idHex == hex.EncodeToString(h0[:]))
	t.Logf("KETQUA Validate: %s", c2Loi(id.Validate()))
	if s1.Cmp(half) > 0 || idHex != hex.EncodeToString(h1[:]) {
		t.Errorf("mong đợi chứng thư được đổi về low-S và Id tính trên bản đã đổi")
	}
}

// MSP không kiểm hạn chứng thư trong Validate.
func TestSachCh02Han(t *testing.T) {
	ca := c2NewCA(t, "ca.org1", nil)
	inst, err := c2NewMSP(t, c2Conf{roots: [][]byte{ca.pem}, nodeOUs: true, ver: MSPv3_0})
	if err != nil {
		t.Fatal(err)
	}
	now := time.Now()
	cases := []struct {
		ten    string
		nb, na time.Duration
	}{
		{"đang có hiệu lực", -time.Hour, 24 * time.Hour},
		{"đã hết hạn 30 ngày", -60 * 24 * time.Hour, -30 * 24 * time.Hour},
		{"chưa tới ngày hiệu lực", 24 * time.Hour, 48 * time.Hour},
		{"cấp trước khi CA có hiệu lực", -400 * 24 * time.Hour, 24 * time.Hour},
	}
	pool := x509.NewCertPool()
	pool.AddCert(ca.cert)
	for _, c := range cases {
		leaf := c2NewLeaf(t, ca, "user", c2Opt{ous: []string{"client"}, notBefore: now.Add(c.nb), notAfter: now.Add(c.na)})
		_, stdErr := leaf.cert.Verify(x509.VerifyOptions{Roots: pool, KeyUsages: []x509.ExtKeyUsage{x509.ExtKeyUsageAny}})
		stdRes := "hợp lệ"
		if stdErr != nil {
			stdRes = "lỗi"
		}
		sid, _ := proto.Marshal(&m.SerializedIdentity{Mspid: c2MSPID, IdBytes: leaf.pem})
		id, err := inst.DeserializeIdentity(sid)
		if err == nil {
			err = id.Validate()
		}
		t.Logf("KETQUA chứng thư %-30s x509.Verify với giờ hiện tại: %-7s | MSP: %s", c.ten+":", stdRes, c2Loi(err))
	}
}

// Bảng vai trò: định danh mang OU nào thì thỏa principal nào.
func TestSachCh02VaiTro(t *testing.T) {
	ca := c2NewCA(t, "ca.org1", nil)
	roles := []m.MSPRole_MSPRoleType{m.MSPRole_MEMBER, m.MSPRole_ADMIN, m.MSPRole_CLIENT, m.MSPRole_PEER, m.MSPRole_ORDERER}
	hang := func(inst MSP, ten string, l *c2Leaf) {
		id := c2ID(t, inst, l)
		v := "có"
		if id.Validate() != nil {
			v = "không"
		}
		var cot []string
		for _, r := range roles {
			if id.SatisfiesPrincipal(c2Role(r)) == nil {
				cot = append(cot, fmt.Sprintf("%s=có", r))
			} else {
				cot = append(cot, fmt.Sprintf("%s=không", r))
			}
		}
		t.Logf("KETQUA   %-22s Validate=%-5s %s", ten, v, strings.Join(cot, " "))
	}
	leaves := []struct {
		ten string
		ous []string
	}{
		{"OU=client", []string{"client"}}, {"OU=peer", []string{"peer"}}, {"OU=admin", []string{"admin"}},
		{"OU=orderer", []string{"orderer"}}, {"không có OU", nil}, {"OU=client và OU=peer", []string{"client", "peer"}},
		{"OU=ketoan", []string{"ketoan"}},
	}

	inst, err := c2NewMSP(t, c2Conf{roots: [][]byte{ca.pem}, nodeOUs: true, ver: MSPv3_0})
	if err != nil {
		t.Fatal(err)
	}
	t.Logf("KETQUA NodeOUs bật, admincerts rỗng:")
	for _, l := range leaves {
		hang(inst, l.ten, c2NewLeaf(t, ca, "x", c2Opt{ous: l.ous}))
	}

	adm := c2NewLeaf(t, ca, "Admin", c2Opt{ous: []string{"client"}})
	inst, err = c2NewMSP(t, c2Conf{roots: [][]byte{ca.pem}, admins: [][]byte{adm.pem}, nodeOUs: true, ver: MSPv3_0})
	if err != nil {
		t.Fatal(err)
	}
	t.Logf("KETQUA NodeOUs bật, admincerts chứa một chứng thư OU=client:")
	hang(inst, "chứng thư trong admincerts", adm)

	inst, err = c2NewMSP(t, c2Conf{roots: [][]byte{ca.pem}, admins: [][]byte{adm.pem}, nodeOUs: false, ver: MSPv3_0})
	if err != nil {
		t.Fatal(err)
	}
	t.Logf("KETQUA NodeOUs tắt, admincerts chứa một chứng thư:")
	hang(inst, "chứng thư trong admincerts", adm)
	hang(inst, "OU=peer", c2NewLeaf(t, ca, "x", c2Opt{ous: []string{"peer"}}))
	hang(inst, "không có OU", c2NewLeaf(t, ca, "x", c2Opt{}))

	_, err = c2NewMSP(t, c2Conf{roots: [][]byte{ca.pem}, nodeOUs: false, ver: MSPv3_0})
	t.Logf("KETQUA NodeOUs tắt, admincerts rỗng: Setup %s", c2Loi(err))
}

// Quy tắc: CA ký trực tiếp một định danh phải là lá của cây chứng thực.
func TestSachCh02ChaLaLa(t *testing.T) {
	root := c2NewCA(t, "rCA", nil)
	inter := c2NewCA(t, "iCA", root)
	a := c2NewLeaf(t, inter, "A", c2Opt{ous: []string{"client"}})
	b := c2NewLeaf(t, root, "B", c2Opt{ous: []string{"client"}})

	inst, err := c2NewMSP(t, c2Conf{roots: [][]byte{root.pem}, inters: [][]byte{inter.pem}, nodeOUs: true, ver: MSPv3_0})
	if err != nil {
		t.Fatal(err)
	}
	t.Logf("KETQUA MSP có rCA và iCA: A (do iCA ký): %s", c2Loi(c2ID(t, inst, a).Validate()))
	sidB, _ := proto.Marshal(&m.SerializedIdentity{Mspid: c2MSPID, IdBytes: b.pem})
	idB, err := inst.DeserializeIdentity(sidB)
	if err == nil {
		err = idB.Validate()
	}
	t.Logf("KETQUA MSP có rCA và iCA: B (do rCA ký trực tiếp): %s", c2Loi(err))
	if err == nil {
		t.Errorf("mong đợi B bị từ chối")
	}

	inst, err = c2NewMSP(t, c2Conf{roots: [][]byte{root.pem}, nodeOUs: true, ver: MSPv3_0})
	if err != nil {
		t.Fatal(err)
	}
	t.Logf("KETQUA MSP chỉ có rCA: B (do rCA ký trực tiếp): %s", c2Loi(c2ID(t, inst, b).Validate()))
}

// Thu hồi bằng CRL.
func TestSachCh02ThuHoi(t *testing.T) {
	ca := c2NewCA(t, "ca.org1", nil)
	x := c2NewLeaf(t, ca, "X", c2Opt{ous: []string{"client"}})
	y := c2NewLeaf(t, ca, "Y", c2Opt{ous: []string{"client"}})
	now := time.Now()
	crlDER, err := x509.CreateRevocationList(rand.Reader, &x509.RevocationList{
		Number: big.NewInt(1), ThisUpdate: now.Add(-time.Minute), NextUpdate: now.Add(time.Hour),
		// thời điểm thu hồi đặt ở tương lai: MSP không dùng trường này
		RevokedCertificateEntries: []x509.RevocationListEntry{{SerialNumber: x.serial, RevocationTime: now.Add(30 * 24 * time.Hour)}},
	}, ca.cert, ca.key)
	if err != nil {
		t.Fatal(err)
	}
	crl := pem.EncodeToMemory(&pem.Block{Type: "X509 CRL", Bytes: crlDER})

	truoc, _ := c2NewMSP(t, c2Conf{roots: [][]byte{ca.pem}, nodeOUs: true, ver: MSPv3_0})
	sau, err := c2NewMSP(t, c2Conf{roots: [][]byte{ca.pem}, crls: [][]byte{crl}, nodeOUs: true, ver: MSPv3_0})
	if err != nil {
		t.Fatal(err)
	}
	t.Logf("KETQUA cấu hình chưa có CRL: X %s; Y %s", c2Loi(c2ID(t, truoc, x).Validate()), c2Loi(c2ID(t, truoc, y).Validate()))
	errX := c2ID(t, sau, x).Validate()
	t.Logf("KETQUA cấu hình có CRL ghi số sê-ri của X (thời điểm thu hồi ghi trong CRL: 30 ngày sau): X %s; Y %s", c2Loi(errX), c2Loi(c2ID(t, sau, y).Validate()))
	if errX == nil {
		t.Errorf("mong đợi X bị từ chối")
	}
}

// Ed25519 theo phiên bản MSP; kích thước chữ ký; thời gian kiểm chữ ký.
func TestSachCh02Ed25519(t *testing.T) {
	ca := c2NewCA(t, "ca.org1", nil)
	ec := c2NewLeaf(t, ca, "ec", c2Opt{ous: []string{"client"}})
	ed := c2NewLeaf(t, ca, "ed", c2Opt{ous: []string{"client"}, ed: true})
	msg := []byte("de nghi giao dich")

	for _, v := range []struct {
		ten string
		ver MSPVersion
	}{{"MSPv1_4_3 (kênh V2_0)", MSPv1_4_3}, {"MSPv3_0 (kênh V3_0)", MSPv3_0}} {
		inst, err := c2NewMSP(t, c2Conf{roots: [][]byte{ca.pem}, nodeOUs: true, ver: v.ver})
		if err != nil {
			t.Fatal(err)
		}
		t.Logf("KETQUA %-22s định danh ECDSA P-256: %s; định danh Ed25519: %s", v.ten+":", c2Loi(c2ID(t, inst, ec).Validate()), c2Loi(c2ID(t, inst, ed).Validate()))
	}

	inst, _ := c2NewMSP(t, c2Conf{roots: [][]byte{ca.pem}, nodeOUs: true, ver: MSPv3_0})
	idEC, idED := c2ID(t, inst, ec), c2ID(t, inst, ed)

	// ECDSA: ký lên SHA-256 của thông điệp, đổi về low-S, mã hóa DER.
	digest := sha256.Sum256(msg)
	r, s, _ := ecdsa.Sign(rand.Reader, ec.ecKey, digest[:])
	s, _ = utils.ToLowS(&ec.ecKey.PublicKey, s)
	sigEC, _ := utils.MarshalECDSASignature(r, s)
	// Ed25519: ký thẳng lên thông điệp.
	sigED := ed25519.Sign(ed.edKey, msg)
	t.Logf("KETQUA ECDSA: chữ ký %d byte (DER), Verify: %s", len(sigEC), c2Loi(idEC.Verify(msg, sigEC)))
	t.Logf("KETQUA Ed25519: chữ ký %d byte, Verify: %s", len(sigED), c2Loi(idED.Verify(msg, sigED)))
	sigSai := ed25519.Sign(ed.edKey, digest[:])
	t.Logf("KETQUA Ed25519 ký lên SHA-256(thông điệp) thay cho thông điệp, Verify: %s", c2Loi(idED.Verify(msg, sigSai)))

	const lan = 3000
	do := func(id Identity, sig []byte) float64 {
		t0 := time.Now()
		for i := 0; i < lan; i++ {
			if err := id.Verify(msg, sig); err != nil {
				t.Fatal(err)
			}
		}
		return float64(time.Since(t0).Microseconds()) / lan
	}
	do(idEC, sigEC)
	do(idED, sigED)
	t.Logf("KETQUA thời gian Verify trung bình trên %d lần: ECDSA P-256 %.1f µs, Ed25519 %.1f µs", lan, do(idEC, sigEC), do(idED, sigED))

	// Thời gian giải tuần tự (có kiểm chuỗi để sanitize) và Validate lần đầu.
	const n2 = 300
	sid, _ := proto.Marshal(&m.SerializedIdentity{Mspid: c2MSPID, IdBytes: ec.pem})
	t0 := time.Now()
	ids := make([]Identity, n2)
	for i := range ids {
		ids[i], _ = inst.DeserializeIdentity(sid)
	}
	tDes := float64(time.Since(t0).Microseconds()) / n2
	t0 = time.Now()
	for _, id := range ids {
		id.Validate()
	}
	tVal := float64(time.Since(t0).Microseconds()) / n2
	t0 = time.Now()
	for _, id := range ids {
		id.Validate()
	}
	tVal2 := float64(time.Since(t0).Nanoseconds()) / n2
	t.Logf("KETQUA trung bình trên %d lần, không qua lớp đệm: DeserializeIdentity %.0f µs, Validate lần đầu %.0f µs, Validate lần hai %.0f ns", n2, tDes, tVal, tVal2)
}
