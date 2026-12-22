// sachud: ứng dụng mẫu của chương 12. Gọi thẳng năm RPC của dịch vụ Gateway trên peer, theo đúng các bước
// mà thư viện fabric-gateway thực hiện (đề nghị -> Endorse -> ký phong bì -> Submit -> CommitStatus), để
// thấy ba chữ ký và ba lời gọi của một giao dịch. Thư viện fabric-gateway không biên dịch được ngoại tuyến
// trên máy của sách; công cụ này chỉ dùng các gói có trong vendor/ của Fabric.
// Danh tính: SACH_MSPDIR, SACH_MSPID. Tham số chung: -peer địa_chỉ -ca tệp -kenh K -cc N
//
//	sachud gui      [-orgs A,B] hàm đối_số...      gửi một giao dịch, in thời gian ba RPC và mã kiểm tra
//	sachud hoi      hàm đối_số...                  Evaluate
//	sachud dongthoi -n N hàm đối_số...             N giao dịch cùng lúc; "%d" trong đối số được thay bằng số thứ tự
//	sachud sukien   -tu khối -giay S               đọc sự kiện chaincode từ một khối, trong S giây
package main

import (
	"context"
	"crypto/x509"
	"flag"
	"fmt"
	"os"
	"sort"
	"strings"
	"sync"
	"time"

	"github.com/hyperledger/fabric-lib-go/bccsp/factory"
	cb "github.com/hyperledger/fabric-protos-go-apiv2/common"
	gp "github.com/hyperledger/fabric-protos-go-apiv2/gateway"
	ab "github.com/hyperledger/fabric-protos-go-apiv2/orderer"
	pb "github.com/hyperledger/fabric-protos-go-apiv2/peer"
	"github.com/hyperledger/fabric/msp"
	mspmgmt "github.com/hyperledger/fabric/msp/mgmt"
	"github.com/hyperledger/fabric/protoutil"
	"google.golang.org/grpc"
	"google.golang.org/grpc/credentials"
	"google.golang.org/grpc/status"
)

var (
	fs    = flag.NewFlagSet("sachud", flag.ExitOnError)
	peer  = fs.String("peer", "", "địa chỉ peer có Gateway")
	ca    = fs.String("ca", "", "chứng thư TLS gốc của peer")
	kenh  = fs.String("kenh", "", "tên kênh")
	ccTen = fs.String("cc", "", "tên chaincode")
	orgs  = fs.String("orgs", "", "các tổ chức chứng thực, ngăn bằng dấu phẩy")
	n     = fs.Int("n", 4, "số giao dịch gửi cùng lúc")
	tu    = fs.Uint64("tu", 0, "khối bắt đầu đọc sự kiện")
	giay  = fs.Int("giay", 3, "số giây đọc sự kiện")
)

func chet(err error, viec string) {
	if err != nil {
		fmt.Fprintf(os.Stderr, "lỗi khi %s: %v\n", viec, err)
		os.Exit(1)
	}
}

func loi(err error) string {
	st, _ := status.FromError(err)
	s := fmt.Sprintf("%s: %s", st.Code(), st.Message())
	for _, d := range st.Details() {
		if e, ok := d.(*gp.ErrorDetail); ok {
			s += fmt.Sprintf(" [%s %s: %s]", e.MspId, e.Address, e.Message)
		}
	}
	return s
}

type ketQua struct {
	txid, traVe, ma string
	khoi           uint64
	tEnd, tSub, tSt time.Duration
	err            string
}

// gui thực hiện đủ các bước của Contract.Submit trong thư viện: ba chữ ký, ba RPC.
func gui(ctx context.Context, gw gp.GatewayClient, ky msp.SigningIdentity, creator []byte, args []string) (k ketQua) {
	var in [][]byte
	for _, a := range args {
		in = append(in, []byte(a))
	}
	cis := &pb.ChaincodeInvocationSpec{ChaincodeSpec: &pb.ChaincodeSpec{
		Type: pb.ChaincodeSpec_GOLANG, ChaincodeId: &pb.ChaincodeID{Name: *ccTen}, Input: &pb.ChaincodeInput{Args: in}}}
	prop, txid, err := protoutil.CreateChaincodeProposal(cb.HeaderType_ENDORSER_TRANSACTION, *kenh, cis, creator)
	chet(err, "tạo đề nghị")
	k.txid = txid
	sp, err := protoutil.GetSignedProposal(prop, ky) // chữ ký 1: trên đề nghị
	chet(err, "ký đề nghị")
	var ds []string
	if *orgs != "" {
		ds = strings.Split(*orgs, ",")
	}
	t := time.Now()
	r, err := gw.Endorse(ctx, &gp.EndorseRequest{TransactionId: txid, ChannelId: *kenh, ProposedTransaction: sp, EndorsingOrganizations: ds})
	k.tEnd = time.Since(t)
	if err != nil {
		k.err = "Endorse " + loi(err)
		return
	}
	env := r.PreparedTransaction
	if pl, e := protoutil.UnmarshalPayload(env.Payload); e == nil { // kết quả chaincode nằm trong phong bì
		if tx, e := protoutil.UnmarshalTransaction(pl.Data); e == nil && len(tx.Actions) > 0 {
			if _, ra, e := protoutil.GetPayloads(tx.Actions[0]); e == nil && ra.Response != nil {
				k.traVe = string(ra.Response.Payload)
			}
		}
	}
	env.Signature, err = ky.Sign(env.Payload) // chữ ký 2: trên phong bì giao dịch
	chet(err, "ký giao dịch")
	req := protoutil.MarshalOrPanic(&gp.CommitStatusRequest{TransactionId: txid, ChannelId: *kenh, Identity: creator})
	sig, err := ky.Sign(req) // chữ ký 3: trên yêu cầu trạng thái, dựng trước khi gửi
	chet(err, "ký yêu cầu trạng thái")
	t = time.Now()
	_, err = gw.Submit(ctx, &gp.SubmitRequest{TransactionId: txid, ChannelId: *kenh, PreparedTransaction: env})
	k.tSub = time.Since(t)
	if err != nil {
		k.err = "Submit " + loi(err)
		return
	}
	t = time.Now()
	cs, err := gw.CommitStatus(ctx, &gp.SignedCommitStatusRequest{Request: req, Signature: sig})
	k.tSt = time.Since(t)
	if err != nil {
		k.err = "CommitStatus " + loi(err)
		return
	}
	k.khoi, k.ma = cs.BlockNumber, cs.Result.String()
	return
}

func main() {
	if len(os.Args) < 2 {
		fmt.Fprintln(os.Stderr, "dùng: sachud gui|hoi|dongthoi|sukien ...")
		os.Exit(2)
	}
	chet(fs.Parse(os.Args[2:]), "đọc tham số")
	conf, err := msp.GetLocalMspConfigWithType(os.Getenv("SACH_MSPDIR"), factory.GetDefaultOpts(), os.Getenv("SACH_MSPID"), "bccsp")
	chet(err, "đọc thư mục MSP")
	chet(mspmgmt.GetLocalMSP(factory.GetDefault()).Setup(conf), "nạp MSP")
	ky, err := mspmgmt.GetLocalMSP(factory.GetDefault()).GetDefaultSigningIdentity()
	chet(err, "lấy danh tính ký")
	creator, err := ky.Serialize()
	chet(err, "tuần tự hóa danh tính")
	pem, err := os.ReadFile(*ca)
	chet(err, "đọc chứng thư TLS gốc")
	pool := x509.NewCertPool()
	pool.AppendCertsFromPEM(pem)
	conn, err := grpc.NewClient(*peer, grpc.WithTransportCredentials(credentials.NewClientTLSFromCert(pool, "")))
	chet(err, "kết nối")
	defer conn.Close()
	gw := gp.NewGatewayClient(conn)
	ctx, huy := context.WithTimeout(context.Background(), 60*time.Second)
	defer huy()
	ms := func(d time.Duration) int64 { return d.Milliseconds() }

	switch os.Args[1] {
	case "gui":
		k := gui(ctx, gw, ky, creator, fs.Args())
		fmt.Printf("  txid %s...  Endorse %d ms", k.txid[:8], ms(k.tEnd))
		if k.err != "" {
			fmt.Printf("\n  LỖI %s\n", k.err)
			return
		}
		fmt.Printf(", Submit %d ms, CommitStatus %d ms\n  trả về %q; khối %d, mã kiểm tra %s\n", ms(k.tSub), ms(k.tSt), k.traVe, k.khoi, k.ma)
	case "hoi":
		var in [][]byte
		for _, a := range fs.Args() {
			in = append(in, []byte(a))
		}
		cis := &pb.ChaincodeInvocationSpec{ChaincodeSpec: &pb.ChaincodeSpec{
			Type: pb.ChaincodeSpec_GOLANG, ChaincodeId: &pb.ChaincodeID{Name: *ccTen}, Input: &pb.ChaincodeInput{Args: in}}}
		prop, txid, err := protoutil.CreateChaincodeProposal(cb.HeaderType_ENDORSER_TRANSACTION, *kenh, cis, creator)
		chet(err, "tạo đề nghị")
		sp, err := protoutil.GetSignedProposal(prop, ky)
		chet(err, "ký đề nghị")
		t := time.Now()
		r, err := gw.Evaluate(ctx, &gp.EvaluateRequest{TransactionId: txid, ChannelId: *kenh, ProposedTransaction: sp})
		if err != nil {
			fmt.Printf("  Evaluate %d ms: LỖI %s\n", ms(time.Since(t)), loi(err))
			return
		}
		fmt.Printf("  Evaluate %d ms: %s\n", ms(time.Since(t)), r.Result.GetPayload())
	case "dongthoi":
		kq := make([]ketQua, *n)
		var wg sync.WaitGroup
		for i := 0; i < *n; i++ {
			wg.Add(1)
			go func(i int) {
				defer wg.Done()
				args := append([]string{}, fs.Args()...)
				for j := range args {
					args[j] = strings.ReplaceAll(args[j], "%d", fmt.Sprint(i))
				}
				kq[i] = gui(ctx, gw, ky, creator, args)
			}(i)
		}
		wg.Wait()
		dem := map[string]int{}
		khoi := map[uint64]int{}
		for _, k := range kq {
			if k.err != "" {
				dem["LỖI "+k.err]++
				continue
			}
			dem[k.ma]++
			khoi[k.khoi]++
		}
		var ten []string
		for k := range dem {
			ten = append(ten, k)
		}
		sort.Strings(ten)
		for _, k := range ten {
			fmt.Printf("  %d giao dịch: %s\n", dem[k], k)
		}
		var ks []uint64
		for k := range khoi {
			ks = append(ks, k)
		}
		sort.Slice(ks, func(a, b int) bool { return ks[a] < ks[b] })
		for _, k := range ks {
			fmt.Printf("  khối %d chứa %d giao dịch của lượt này\n", k, khoi[k])
		}
	case "sukien":
		req := protoutil.MarshalOrPanic(&gp.ChaincodeEventsRequest{ChannelId: *kenh, ChaincodeId: *ccTen, Identity: creator,
			StartPosition: &ab.SeekPosition{Type: &ab.SeekPosition_Specified{Specified: &ab.SeekSpecified{Number: *tu}}}})
		sig, err := ky.Sign(req)
		chet(err, "ký yêu cầu sự kiện")
		c2, huy2 := context.WithTimeout(context.Background(), time.Duration(*giay)*time.Second)
		defer huy2()
		st, err := gw.ChaincodeEvents(c2, &gp.SignedChaincodeEventsRequest{Request: req, Signature: sig})
		chet(err, "mở luồng sự kiện")
		tong := 0
		for {
			r, err := st.Recv()
			if err != nil {
				break
			}
			for _, e := range r.Events {
				tong++
				fmt.Printf("  khối %d  tx %s...  %s  %q\n", r.BlockNumber, e.TxId[:8], e.EventName, e.Payload)
			}
		}
		fmt.Printf("  tổng %d sự kiện\n", tong)
	}
}
