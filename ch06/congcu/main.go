// sachord: công cụ thực nghiệm của chương 6. Gửi phong bì thẳng tới dịch vụ Broadcast của một nút sắp
// thứ tự và đọc khối qua dịch vụ Deliver, không cần peer hay chaincode: nút sắp thứ tự không đọc nội
// dung giao dịch. Biên dịch trong module fabric bằng -overlay (xem chay.sh).
// Danh tính người gửi: biến môi trường SACH_MSPDIR (thư mục MSP) và SACH_MSPID.
//
//	sachord gui  -ord địa_chỉ -ca tệp -kenh K [-n 1] [-kt 100] [-nghi 0ms] [-nhan x]
//	sachord khoi -ord địa_chỉ -ca tệp -kenh K [-tu 0] [-den -1] [-coi 0s] [-noluc] [-kieu day|gon]
package main

import (
	"context"
	"crypto/sha256"
	"crypto/x509"
	"encoding/pem"
	"flag"
	"fmt"
	"math"
	"os"
	"strings"
	"time"

	"github.com/hyperledger/fabric-lib-go/bccsp/factory"
	cb "github.com/hyperledger/fabric-protos-go-apiv2/common"
	mspp "github.com/hyperledger/fabric-protos-go-apiv2/msp"
	ab "github.com/hyperledger/fabric-protos-go-apiv2/orderer"
	"github.com/hyperledger/fabric-protos-go-apiv2/orderer/etcdraft"
	"github.com/hyperledger/fabric/msp"
	mspmgmt "github.com/hyperledger/fabric/msp/mgmt"
	"github.com/hyperledger/fabric/protoutil"
	"google.golang.org/grpc"
	"google.golang.org/grpc/credentials"
	"google.golang.org/grpc/status"
	"google.golang.org/protobuf/proto"
)

func chet(err error, viec string) {
	if err != nil {
		fmt.Fprintf(os.Stderr, "lỗi khi %s: %v\n", viec, err)
		os.Exit(1)
	}
}

func nguoiKy() msp.SigningIdentity {
	conf, err := msp.GetLocalMspConfigWithType(os.Getenv("SACH_MSPDIR"), factory.GetDefaultOpts(), os.Getenv("SACH_MSPID"), "bccsp")
	chet(err, "đọc thư mục MSP")
	chet(mspmgmt.GetLocalMSP(factory.GetDefault()).Setup(conf), "nạp MSP")
	id, err := mspmgmt.GetLocalMSP(factory.GetDefault()).GetDefaultSigningIdentity()
	chet(err, "lấy danh tính ký")
	return id
}

func ketNoi(diaChi, ca string) *grpc.ClientConn {
	b, err := os.ReadFile(ca)
	chet(err, "đọc chứng thư TLS gốc")
	pool := x509.NewCertPool()
	pool.AppendCertsFromPEM(b)
	conn, err := grpc.NewClient(diaChi, grpc.WithTransportCredentials(credentials.NewClientTLSFromCert(pool, "")),
		grpc.WithDefaultCallOptions(grpc.MaxCallRecvMsgSize(100<<20), grpc.MaxCallSendMsgSize(100<<20)))
	chet(err, "kết nối")
	return conn
}

// moc trả mốc thời gian chung của một thực nghiệm: biến SACH_T0 (mili giây Unix) nếu có, nếu không là lúc gọi.
func moc() time.Time {
	var ms int64
	if _, err := fmt.Sscan(os.Getenv("SACH_T0"), &ms); err == nil && ms > 0 {
		return time.UnixMilli(ms)
	}
	return time.Now()
}

func loiGRPC(err error) string {
	st, _ := status.FromError(err)
	return fmt.Sprintf("lỗi gRPC %s: %s", st.Code(), st.Message())
}

// lenhGui gửi n phong bì loại MESSAGE, mỗi phong bì có phần dữ liệu dài kt byte, trên một luồng Broadcast.
func lenhGui(a []string) {
	fs := flag.NewFlagSet("gui", flag.ExitOnError)
	ord := fs.String("ord", "", "địa chỉ nút sắp thứ tự")
	ca := fs.String("ca", "", "chứng thư TLS gốc")
	kenh := fs.String("kenh", "", "tên kênh")
	n := fs.Int("n", 1, "số phong bì")
	kt := fs.Int("kt", 100, "số byte dữ liệu của mỗi phong bì")
	nghi := fs.Duration("nghi", 0, "nghỉ giữa hai phong bì")
	nhan := fs.String("nhan", "m", "nhãn ghi ở đầu dữ liệu")
	chet(fs.Parse(a), "đọc tham số")
	ky := nguoiKy()
	conn := ketNoi(*ord, *ca)
	defer conn.Close()
	ctx, huy := context.WithTimeout(context.Background(), 120*time.Second)
	defer huy()
	luong, err := ab.NewAtomicBroadcastClient(conn).Broadcast(ctx)
	if err != nil {
		fmt.Printf("  không mở được luồng Broadcast: %s\n", loiGRPC(err))
		return
	}
	dem := map[string]int{}
	var thuTu []string
	m0 := moc()
	batDau := time.Since(m0).Milliseconds()
	t0 := time.Now()
	kichThuoc := 0
	for i := 0; i < *n; i++ {
		dl := make([]byte, *kt)
		copy(dl, fmt.Sprintf("%s-%04d ", *nhan, i))
		env, err := protoutil.CreateSignedEnvelope(cb.HeaderType_MESSAGE, *kenh, ky, &cb.ConfigValue{Value: dl}, 0, 0)
		chet(err, "tạo phong bì")
		kichThuoc = len(env.Payload) + len(env.Signature)
		kq := ""
		if err := luong.Send(env); err != nil {
			kq = "gửi lỗi: " + loiGRPC(err)
		} else if r, err := luong.Recv(); err != nil {
			kq = "nhận lỗi: " + loiGRPC(err)
		} else {
			kq = r.Status.String()
			if r.Info != "" {
				kq += " (" + r.Info + ")"
			}
		}
		if dem[kq] == 0 {
			thuTu = append(thuTu, kq)
		}
		dem[kq]++
		if !strings.HasPrefix(kq, "SUCCESS") { // nút đóng luồng sau một trạng thái khác SUCCESS
			break
		}
		if *nghi > 0 {
			time.Sleep(*nghi)
		}
	}
	if os.Getenv("SACH_T0") != "" {
		fmt.Printf("  +%5d ms  gửi %d phong bì nhãn %s tới %s, mỗi phong bì %d byte, xong lúc +%d ms\n", batDau, *n, *nhan, *ord, kichThuoc, time.Since(m0).Milliseconds())
	} else {
		fmt.Printf("  gửi tới %s: mỗi phong bì %d byte (Payload + Signature), %d ms\n", *ord, kichThuoc, time.Since(t0).Milliseconds())
	}
	for _, k := range thuTu {
		fmt.Printf("    %d lần: %s\n", dem[k], k)
	}
}

func cn(dinhDanh []byte) string { // "MSP ID/CN" của một SerializedIdentity
	sid := &mspp.SerializedIdentity{}
	if proto.Unmarshal(dinhDanh, sid) != nil {
		return "?"
	}
	blk, _ := pem.Decode(sid.IdBytes)
	if blk == nil {
		return sid.Mspid
	}
	c, err := x509.ParseCertificate(blk.Bytes)
	if err != nil {
		return sid.Mspid
	}
	return sid.Mspid + "/" + c.Subject.CommonName
}

func inKhoi(b *cb.Block, kieu string, t0 time.Time) {
	kt := 0
	var nhan []string
	for _, d := range b.Data.Data {
		kt += len(d)
		env := &cb.Envelope{}
		pl := &cb.Payload{}
		v := &cb.ConfigValue{}
		if proto.Unmarshal(d, env) == nil && proto.Unmarshal(env.Payload, pl) == nil && proto.Unmarshal(pl.Data, v) == nil {
			if s := strings.SplitN(string(v.Value), " ", 2)[0]; len(s) > 0 && len(s) < 20 && strings.Contains(s, "-") {
				nhan = append(nhan, s)
			}
		}
	}
	loai := ""
	if protoutil.IsConfigBlock(b) {
		loai = " (cấu hình)"
	}
	hash := protoutil.BlockHeaderHash(b.Header)
	if kieu == "gon" {
		dau := ""
		if len(nhan) > 0 {
			dau = fmt.Sprintf(", từ %s tới %s", nhan[0], nhan[len(nhan)-1])
		}
		fmt.Printf("  +%5d ms  khối %d%s: %d giao dịch, %d byte%s\n", time.Since(t0).Milliseconds(), b.Header.Number, loai, len(b.Data.Data), kt, dau)
		return
	}
	fmt.Printf("  khối %d%s: %d giao dịch, %d byte dữ liệu\n", b.Header.Number, loai, len(b.Data.Data), kt)
	fmt.Printf("    mã băm đầu khối %x..., mã băm khối trước %x..., mã băm dữ liệu %x...\n", hash[:6], b.Header.PreviousHash[:min(6, len(b.Header.PreviousHash))], b.Header.DataHash[:6])
	md := &cb.Metadata{}
	if proto.Unmarshal(b.Metadata.Metadata[cb.BlockMetadataIndex_SIGNATURES], md) != nil {
		return
	}
	for _, s := range md.Signatures {
		sh := &cb.SignatureHeader{}
		if proto.Unmarshal(s.SignatureHeader, sh) == nil {
			h := sha256.Sum256(s.Signature)
			fmt.Printf("    chữ ký của %s, %d byte, SHA-256 của chữ ký %x...\n", cn(sh.Creator), len(s.Signature), h[:4])
		}
	}
	obm := &cb.OrdererBlockMetadata{}
	if proto.Unmarshal(md.Value, obm) != nil {
		return
	}
	cm := &cb.Metadata{}
	bm := &etcdraft.BlockMetadata{}
	if proto.Unmarshal(obm.ConsenterMetadata, cm) == nil && proto.Unmarshal(cm.Value, bm) == nil {
		fmt.Printf("    last_config %d; Raft: raft_index %d, consenter_ids %v, next_consenter_id %d\n", obm.LastConfig.GetIndex(), bm.RaftIndex, bm.ConsenterIds, bm.NextConsenterId)
	}
}

// lenhKhoi đọc các khối từ tu tới den qua Deliver. den = -1 là khối mới nhất lúc gọi; coi > 0 thì chờ khối
// mới trong khoảng thời gian đó (BLOCK_UNTIL_READY) và in thời điểm nhận từng khối.
func lenhKhoi(a []string) {
	fs := flag.NewFlagSet("khoi", flag.ExitOnError)
	ord := fs.String("ord", "", "địa chỉ nút sắp thứ tự")
	ca := fs.String("ca", "", "chứng thư TLS gốc")
	kenh := fs.String("kenh", "", "tên kênh")
	tu := fs.Int64("tu", 0, "khối đầu; -1 là khối mới nhất, -2 là khối kế tiếp sẽ được ghi")
	den := fs.Int64("den", -1, "khối cuối; -1 là khối mới nhất")
	coi := fs.Duration("coi", 0, "chờ khối mới trong khoảng thời gian này")
	noLuc := fs.Bool("noluc", false, "đặt error_response = BEST_EFFORT")
	kieu := fs.String("kieu", "day", "day hoặc gon")
	chet(fs.Parse(a), "đọc tham số")
	ky := nguoiKy()
	conn := ketNoi(*ord, *ca)
	defer conn.Close()
	han := 30 * time.Second
	if *coi > 0 {
		han = *coi
	}
	ctx, huy := context.WithTimeout(context.Background(), han)
	defer huy()
	vt := func(n int64) *ab.SeekPosition {
		switch {
		case n == -1:
			return &ab.SeekPosition{Type: &ab.SeekPosition_Newest{Newest: &ab.SeekNewest{}}}
		case n == -2:
			return &ab.SeekPosition{Type: &ab.SeekPosition_NextCommit{NextCommit: &ab.SeekNextCommit{}}}
		}
		return &ab.SeekPosition{Type: &ab.SeekPosition_Specified{Specified: &ab.SeekSpecified{Number: uint64(n)}}}
	}
	si := &ab.SeekInfo{Start: vt(*tu), Stop: vt(*den), Behavior: ab.SeekInfo_FAIL_IF_NOT_READY}
	if *coi > 0 {
		si.Stop = &ab.SeekPosition{Type: &ab.SeekPosition_Specified{Specified: &ab.SeekSpecified{Number: math.MaxUint64}}}
		si.Behavior = ab.SeekInfo_BLOCK_UNTIL_READY
	}
	if *noLuc {
		si.ErrorResponse = ab.SeekInfo_BEST_EFFORT
	}
	env, err := protoutil.CreateSignedEnvelope(cb.HeaderType_DELIVER_SEEK_INFO, *kenh, ky, si, 0, 0)
	chet(err, "tạo yêu cầu Deliver")
	luong, err := ab.NewAtomicBroadcastClient(conn).Deliver(ctx)
	if err != nil {
		fmt.Printf("  không mở được luồng Deliver: %s\n", loiGRPC(err))
		return
	}
	chet(luong.Send(env), "gửi yêu cầu Deliver")
	t0 := moc()
	for {
		r, err := luong.Recv()
		if err != nil {
			if *coi == 0 {
				fmt.Printf("  Deliver: %s\n", loiGRPC(err))
			}
			return
		}
		switch x := r.Type.(type) {
		case *ab.DeliverResponse_Status:
			fmt.Printf("  Deliver kết thúc với trạng thái %s\n", x.Status)
			return
		case *ab.DeliverResponse_Block:
			inKhoi(x.Block, *kieu, t0)
		}
	}
}

func main() {
	if len(os.Args) < 2 {
		fmt.Fprintln(os.Stderr, "dùng: sachord gui|khoi ...")
		os.Exit(2)
	}
	switch os.Args[1] {
	case "gui":
		lenhGui(os.Args[2:])
	case "khoi":
		lenhKhoi(os.Args[2:])
	default:
		fmt.Fprintln(os.Stderr, "lệnh không có:", os.Args[1])
		os.Exit(2)
	}
}
