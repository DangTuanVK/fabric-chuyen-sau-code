// sachgw: công cụ thực nghiệm của chương 5. Tạo một đề nghị giao dịch đã ký, gửi thẳng tới dịch vụ
// chứng thực của một peer hoặc tới dịch vụ Gateway, in từng phần của phản hồi, và ghép giao dịch.
// Biên dịch trong module fabric bằng -overlay (xem chay.sh); chỉ dùng các gói có sẵn của Fabric.
// Danh tính người gửi: biến môi trường SACH_MSPDIR (thư mục MSP) và SACH_MSPID.
//
//	sachgw denghi   -kenh K -cc N -o tệp [-lech 20m] [-saitxid] [-saichuky] hàm đối_số...
//	sachgw chungthuc -peer địa_chỉ -ca tệp -i đề_nghị [-o phản_hồi] [-rwset]
//	sachgw ghep     -i đề_nghị -r phản_hồi_1,phản_hồi_2
//	sachgw gw       -peer địa_chỉ -ca tệp -lenh evaluate|endorse|submit -i đề_nghị [-orgs A,B]
package main

import (
	"context"
	"crypto/sha256"
	"crypto/x509"
	"flag"
	"fmt"
	"os"
	"strings"
	"time"

	"github.com/hyperledger/fabric-lib-go/bccsp/factory"
	cb "github.com/hyperledger/fabric-protos-go-apiv2/common"
	gp "github.com/hyperledger/fabric-protos-go-apiv2/gateway"
	"github.com/hyperledger/fabric-protos-go-apiv2/ledger/rwset"
	"github.com/hyperledger/fabric-protos-go-apiv2/ledger/rwset/kvrwset"
	mspp "github.com/hyperledger/fabric-protos-go-apiv2/msp"
	pb "github.com/hyperledger/fabric-protos-go-apiv2/peer"
	"github.com/hyperledger/fabric/msp"
	mspmgmt "github.com/hyperledger/fabric/msp/mgmt"
	"github.com/hyperledger/fabric/protoutil"
	"google.golang.org/grpc"
	"google.golang.org/grpc/credentials"
	"google.golang.org/grpc/status"
	"google.golang.org/protobuf/encoding/protojson"
	"google.golang.org/protobuf/proto"
	"google.golang.org/protobuf/types/known/timestamppb"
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
	pem, err := os.ReadFile(ca)
	chet(err, "đọc chứng thư TLS gốc")
	pool := x509.NewCertPool()
	pool.AppendCertsFromPEM(pem)
	conn, err := grpc.NewClient(diaChi, grpc.WithTransportCredentials(credentials.NewClientTLSFromCert(pool, "")))
	chet(err, "kết nối")
	return conn
}

func docDeNghi(tep string) *pb.SignedProposal {
	b, err := os.ReadFile(tep)
	chet(err, "đọc đề nghị")
	sp := &pb.SignedProposal{}
	chet(proto.Unmarshal(b, sp), "giải mã đề nghị")
	return sp
}

// tachDeNghi trả về Proposal, Header, ChannelHeader, SignatureHeader của một đề nghị đã ký.
func tachDeNghi(sp *pb.SignedProposal) (*pb.Proposal, *cb.Header, *cb.ChannelHeader, *cb.SignatureHeader) {
	p := &pb.Proposal{}
	chet(proto.Unmarshal(sp.ProposalBytes, p), "giải mã Proposal")
	h := &cb.Header{}
	chet(proto.Unmarshal(p.Header, h), "giải mã Header")
	ch := &cb.ChannelHeader{}
	chet(proto.Unmarshal(h.ChannelHeader, ch), "giải mã ChannelHeader")
	sh := &cb.SignatureHeader{}
	chet(proto.Unmarshal(h.SignatureHeader, sh), "giải mã SignatureHeader")
	return p, h, ch, sh
}

func mspCua(dinhDanh []byte) string {
	sid := &mspp.SerializedIdentity{}
	if proto.Unmarshal(dinhDanh, sid) != nil {
		return "?"
	}
	return sid.Mspid
}

func rut(b []byte) string { // 8 ký tự đầu của SHA-256, để so hai chuỗi byte
	h := sha256.Sum256(b)
	return fmt.Sprintf("%x", h[:4])
}

func lenhDeNghi(a []string) {
	fs := flag.NewFlagSet("denghi", flag.ExitOnError)
	kenh := fs.String("kenh", "", "tên kênh")
	cc := fs.String("cc", "", "tên chaincode")
	ra := fs.String("o", "", "tệp ghi đề nghị đã ký")
	lech := fs.Duration("lech", 0, "lùi dấu thời gian của đề nghị")
	saiTxid := fs.Bool("saitxid", false, "ghi mã giao dịch sai")
	saiChuKy := fs.Bool("saichuky", false, "làm hỏng chữ ký")
	chet(fs.Parse(a), "đọc tham số")
	ky := nguoiKy()
	creator, err := ky.Serialize()
	chet(err, "tuần tự hóa danh tính")
	var args [][]byte
	for _, x := range fs.Args() {
		args = append(args, []byte(x))
	}
	cis := &pb.ChaincodeInvocationSpec{ChaincodeSpec: &pb.ChaincodeSpec{
		Type: pb.ChaincodeSpec_GOLANG, ChaincodeId: &pb.ChaincodeID{Name: *cc}, Input: &pb.ChaincodeInput{Args: args},
	}}
	prop, txid, err := protoutil.CreateChaincodeProposal(cb.HeaderType_ENDORSER_TRANSACTION, *kenh, cis, creator)
	chet(err, "tạo đề nghị")
	if *lech != 0 || *saiTxid {
		h := &cb.Header{}
		chet(proto.Unmarshal(prop.Header, h), "giải mã Header")
		ch := &cb.ChannelHeader{}
		chet(proto.Unmarshal(h.ChannelHeader, ch), "giải mã ChannelHeader")
		if *lech != 0 {
			ch.Timestamp = timestamppb.New(time.Now().Add(-*lech))
		}
		if *saiTxid {
			ch.TxId = strings.Repeat("ab", 32)
		}
		h.ChannelHeader = protoutil.MarshalOrPanic(ch)
		prop.Header = protoutil.MarshalOrPanic(h)
	}
	sp, err := protoutil.GetSignedProposal(prop, ky)
	chet(err, "ký đề nghị")
	if *saiChuKy {
		sp.Signature[len(sp.Signature)-1] ^= 1
	}
	chet(os.WriteFile(*ra, protoutil.MarshalOrPanic(sp), 0o644), "ghi tệp")
	_, h, _, sh := tachDeNghi(sp)
	fmt.Printf("txid            %s\n", txid)
	fmt.Printf("nonce           %x (%d byte)\n", sh.Nonce, len(sh.Nonce))
	fmt.Printf("creator         %d byte, MSP %s\n", len(sh.Creator), mspCua(sh.Creator))
	t := sha256.Sum256(append(append([]byte{}, sh.Nonce...), sh.Creator...))
	fmt.Printf("SHA-256(nonce || creator) = %x\n", t)
	fmt.Printf("kích thước      channel_header %d, signature_header %d, payload %d, proposal_bytes %d, chữ ký %d byte\n",
		len(h.ChannelHeader), len(h.SignatureHeader), len(prop.Payload), len(sp.ProposalBytes), len(sp.Signature))
}

func inRWSet(results []byte) {
	tx := &rwset.TxReadWriteSet{}
	if proto.Unmarshal(results, tx) != nil {
		return
	}
	for _, ns := range tx.NsRwset {
		kv := &kvrwset.KVRWSet{}
		if proto.Unmarshal(ns.Rwset, kv) != nil {
			continue
		}
		fmt.Printf("    không gian tên %q (%d byte)\n", ns.Namespace, len(ns.Rwset))
		for _, r := range kv.Reads {
			if r.Version == nil {
				fmt.Printf("      đọc  %-34q phiên bản: không có\n", r.Key)
			} else {
				fmt.Printf("      đọc  %-34q phiên bản (%d, %d)\n", r.Key, r.Version.BlockNum, r.Version.TxNum)
			}
		}
		for _, q := range kv.RangeQueriesInfo {
			fmt.Printf("      khoảng [%q, %q) duyệt hết=%v: ", q.StartKey, q.EndKey, q.ItrExhausted)
			if m := q.GetReadsMerkleHashes(); m != nil {
				fmt.Printf("tóm tắt Merkle, max_degree=%d, max_level=%d, %d mã băm\n", m.MaxDegree, m.MaxLevel, len(m.MaxLevelHashes))
			} else {
				fmt.Printf("%d bản ghi nguyên dạng\n", len(q.GetRawReads().GetKvReads()))
			}
		}
		for _, w := range kv.Writes {
			if w.IsDelete {
				fmt.Printf("      xóa  %q\n", w.Key)
			} else {
				fmt.Printf("      ghi  %-34q = %q\n", w.Key, w.Value)
			}
		}
		for _, m := range kv.MetadataWrites {
			for _, e := range m.Entries {
				fmt.Printf("      siêu dữ liệu %q: %s (%d byte)\n", m.Key, e.Name, len(e.Value))
			}
		}
	}
}

func inPhanHoi(r *pb.ProposalResponse, err error, chiTiet bool) {
	if err != nil {
		st, _ := status.FromError(err)
		fmt.Printf("  lỗi gRPC        %s: %s\n", st.Code(), st.Message())
	} else {
		fmt.Printf("  lỗi gRPC        không\n")
	}
	if r == nil {
		fmt.Printf("  phản hồi        không có\n")
		return
	}
	fmt.Printf("  Response        status=%d message=%q payload=%q\n", r.Response.GetStatus(), r.Response.GetMessage(), r.Response.GetPayload())
	if len(r.Payload) == 0 {
		fmt.Printf("  Payload         không có\n")
	} else {
		fmt.Printf("  Payload         %d byte, SHA-256 bắt đầu bằng %s\n", len(r.Payload), rut(r.Payload))
	}
	if r.Endorsement == nil {
		fmt.Printf("  Endorsement     không có\n")
	} else {
		fmt.Printf("  Endorsement     người ký thuộc %s (%d byte), chữ ký %d byte\n", mspCua(r.Endorsement.Endorser), len(r.Endorsement.Endorser), len(r.Endorsement.Signature))
	}
	if r.Interest != nil && len(r.Interest.Chaincodes) > 0 {
		fmt.Printf("  Interest        %s\n", protojson.MarshalOptions{}.Format(r.Interest))
	}
	if !chiTiet || len(r.Payload) == 0 {
		return
	}
	prp := &pb.ProposalResponsePayload{}
	if proto.Unmarshal(r.Payload, prp) != nil {
		return
	}
	ca := &pb.ChaincodeAction{}
	if proto.Unmarshal(prp.Extension, ca) != nil {
		return
	}
	fmt.Printf("  ProposalResponsePayload: proposal_hash %x..., ChaincodeAction %d byte\n", prp.ProposalHash[:4], len(prp.Extension))
	fmt.Printf("    results %d byte, events %d byte, response.status %d, chaincode_id %s:%s\n",
		len(ca.Results), len(ca.Events), ca.Response.GetStatus(), ca.ChaincodeId.GetName(), ca.ChaincodeId.GetVersion())
	inRWSet(ca.Results)
}

func lenhChungThuc(a []string) {
	fs := flag.NewFlagSet("chungthuc", flag.ExitOnError)
	peer := fs.String("peer", "", "địa chỉ peer")
	ca := fs.String("ca", "", "chứng thư TLS gốc của peer")
	vao := fs.String("i", "", "tệp đề nghị đã ký")
	ra := fs.String("o", "", "tệp ghi phản hồi")
	chiTiet := fs.Bool("rwset", false, "in tập đọc và tập ghi")
	chet(fs.Parse(a), "đọc tham số")
	conn := ketNoi(*peer, *ca)
	defer conn.Close()
	ctx, huy := context.WithTimeout(context.Background(), 40*time.Second)
	defer huy()
	t0 := time.Now()
	r, err := pb.NewEndorserClient(conn).ProcessProposal(ctx, docDeNghi(*vao))
	fmt.Printf("ProcessProposal tại %s (%d ms)\n", *peer, time.Since(t0).Milliseconds())
	inPhanHoi(r, err, *chiTiet)
	if r != nil && *ra != "" {
		chet(os.WriteFile(*ra, protoutil.MarshalOrPanic(r), 0o644), "ghi phản hồi")
	}
}

func inGiaoDich(env *cb.Envelope) {
	pl := &cb.Payload{}
	chet(proto.Unmarshal(env.Payload, pl), "giải mã Payload")
	tx := &pb.Transaction{}
	chet(proto.Unmarshal(pl.Data, tx), "giải mã Transaction")
	cap, _, err := protoutil.GetPayloads(tx.Actions[0])
	chet(err, "giải mã ChaincodeActionPayload")
	var ai []string
	for _, e := range cap.Action.Endorsements {
		ai = append(ai, mspCua(e.Endorser))
	}
	fmt.Printf("  giao dịch: Envelope.payload %d byte, chữ ký của người gửi %d byte, %d hành động, %d chứng thực: %s\n",
		len(env.Payload), len(env.Signature), len(tx.Actions), len(ai), strings.Join(ai, ", "))
	fmt.Printf("  ProposalResponsePayload trong giao dịch: %d byte, SHA-256 bắt đầu bằng %s\n",
		len(cap.Action.ProposalResponsePayload), rut(cap.Action.ProposalResponsePayload))
}

func lenhGhep(a []string) {
	fs := flag.NewFlagSet("ghep", flag.ExitOnError)
	vao := fs.String("i", "", "tệp đề nghị đã ký")
	rs := fs.String("r", "", "các tệp phản hồi, ngăn bằng dấu phẩy")
	chet(fs.Parse(a), "đọc tham số")
	prop, _, _, _ := tachDeNghi(docDeNghi(*vao))
	var resps []*pb.ProposalResponse
	for _, f := range strings.Split(*rs, ",") {
		b, err := os.ReadFile(f)
		chet(err, "đọc phản hồi")
		r := &pb.ProposalResponse{}
		chet(proto.Unmarshal(b, r), "giải mã phản hồi")
		resps = append(resps, r)
	}
	env, err := protoutil.CreateSignedTx(prop, nguoiKy(), resps...)
	if err != nil {
		fmt.Printf("  CreateSignedTx: lỗi: %v\n", err)
		return
	}
	fmt.Printf("  CreateSignedTx: thành công\n")
	inGiaoDich(env)
}

func inLoiGW(viec string, err error) {
	st, _ := status.FromError(err)
	fmt.Printf("  %s: lỗi gRPC %s: %s\n", viec, st.Code(), st.Message())
	for _, d := range st.Details() {
		if e, ok := d.(*gp.ErrorDetail); ok {
			fmt.Printf("    chi tiết: peer %s (%s): %s\n", e.Address, e.MspId, e.Message)
		}
	}
}

func lenhGW(a []string) {
	fs := flag.NewFlagSet("gw", flag.ExitOnError)
	peer := fs.String("peer", "", "địa chỉ peer có Gateway")
	ca := fs.String("ca", "", "chứng thư TLS gốc của peer")
	lenh := fs.String("lenh", "endorse", "evaluate, endorse hoặc submit")
	vao := fs.String("i", "", "tệp đề nghị đã ký")
	orgs := fs.String("orgs", "", "các tổ chức chứng thực, ngăn bằng dấu phẩy")
	han := fs.Duration("han", 60*time.Second, "thời hạn của lời gọi")
	chet(fs.Parse(a), "đọc tham số")
	sp := docDeNghi(*vao)
	_, _, ch, _ := tachDeNghi(sp)
	conn := ketNoi(*peer, *ca)
	defer conn.Close()
	gw := gp.NewGatewayClient(conn)
	ctx, huy := context.WithTimeout(context.Background(), *han)
	defer huy()
	var ds []string
	if *orgs != "" {
		ds = strings.Split(*orgs, ",")
	}
	t0 := time.Now()
	if *lenh == "evaluate" {
		r, err := gw.Evaluate(ctx, &gp.EvaluateRequest{TransactionId: ch.TxId, ChannelId: ch.ChannelId, ProposedTransaction: sp, TargetOrganizations: ds})
		if err != nil {
			inLoiGW("Evaluate", err)
		} else {
			fmt.Printf("  Evaluate: status=%d payload=%q\n", r.Result.GetStatus(), r.Result.GetPayload())
		}
		fmt.Printf("  thời gian: %d ms\n", time.Since(t0).Milliseconds())
		return
	}
	r, err := gw.Endorse(ctx, &gp.EndorseRequest{TransactionId: ch.TxId, ChannelId: ch.ChannelId, ProposedTransaction: sp, EndorsingOrganizations: ds})
	fmt.Printf("  thời gian Endorse: %d ms\n", time.Since(t0).Milliseconds())
	if err != nil {
		inLoiGW("Endorse", err)
		return
	}
	env := r.PreparedTransaction
	fmt.Printf("  Endorse: thành công\n")
	inGiaoDich(env)
	if *lenh != "submit" {
		return
	}
	ky := nguoiKy()
	env.Signature, err = ky.Sign(env.Payload)
	chet(err, "ký giao dịch")
	if _, err = gw.Submit(ctx, &gp.SubmitRequest{TransactionId: ch.TxId, ChannelId: ch.ChannelId, PreparedTransaction: env}); err != nil {
		inLoiGW("Submit", err)
		return
	}
	creator, _ := ky.Serialize()
	req := protoutil.MarshalOrPanic(&gp.CommitStatusRequest{TransactionId: ch.TxId, ChannelId: ch.ChannelId, Identity: creator})
	sig, err := ky.Sign(req)
	chet(err, "ký yêu cầu trạng thái")
	cs, err := gw.CommitStatus(ctx, &gp.SignedCommitStatusRequest{Request: req, Signature: sig})
	if err != nil {
		inLoiGW("CommitStatus", err)
		return
	}
	fmt.Printf("  Submit và CommitStatus: khối %d, mã kiểm tra %s\n", cs.BlockNumber, cs.Result)
}

func main() {
	if len(os.Args) < 2 {
		fmt.Fprintln(os.Stderr, "dùng: sachgw denghi|chungthuc|ghep|gw ...")
		os.Exit(2)
	}
	switch os.Args[1] {
	case "denghi":
		lenhDeNghi(os.Args[2:])
	case "chungthuc":
		lenhChungThuc(os.Args[2:])
	case "ghep":
		lenhGhep(os.Args[2:])
	case "gw":
		lenhGW(os.Args[2:])
	default:
		fmt.Fprintln(os.Stderr, "lệnh không có:", os.Args[1])
		os.Exit(2)
	}
}
