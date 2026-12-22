// sachhan: công cụ thực nghiệm của chương 11. Tạo một phong bì đã ký và lưu ra tệp, để gửi lại tới
// dịch vụ Broadcast của nút sắp thứ tự sau khi chứng thư của người ký đã hết hạn. Công cụ của chương 6
// ký ngay lúc gửi nên không dùng được: MSP phía client từ chối nạp một chứng thư ký đã hết hạn.
// Danh tính người gửi (chỉ cần cho lệnh tao): biến môi trường SACH_MSPDIR và SACH_MSPID.
//
//	sachhan tao -kenh K -o tệp
//	sachhan gui -ord địa_chỉ -ca tệp -i tệp
package main

import (
	"context"
	"crypto/x509"
	"flag"
	"fmt"
	"os"
	"time"

	"github.com/hyperledger/fabric-lib-go/bccsp/factory"
	cb "github.com/hyperledger/fabric-protos-go-apiv2/common"
	ab "github.com/hyperledger/fabric-protos-go-apiv2/orderer"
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

func main() {
	if len(os.Args) < 2 {
		fmt.Fprintln(os.Stderr, "dùng: sachhan tao|gui ...")
		os.Exit(2)
	}
	fs := flag.NewFlagSet(os.Args[1], flag.ExitOnError)
	kenh := fs.String("kenh", "", "tên kênh")
	tep := fs.String("o", "", "tệp ghi phong bì")
	vao := fs.String("i", "", "tệp phong bì đã ký")
	ord := fs.String("ord", "", "địa chỉ nút sắp thứ tự")
	ca := fs.String("ca", "", "chứng thư TLS gốc")
	chet(fs.Parse(os.Args[2:]), "đọc tham số")
	switch os.Args[1] {
	case "tao":
		conf, err := msp.GetLocalMspConfigWithType(os.Getenv("SACH_MSPDIR"), factory.GetDefaultOpts(), os.Getenv("SACH_MSPID"), "bccsp")
		chet(err, "đọc thư mục MSP")
		chet(mspmgmt.GetLocalMSP(factory.GetDefault()).Setup(conf), "nạp MSP")
		ky, err := mspmgmt.GetLocalMSP(factory.GetDefault()).GetDefaultSigningIdentity()
		chet(err, "lấy danh tính ký")
		env, err := protoutil.CreateSignedEnvelope(cb.HeaderType_MESSAGE, *kenh, ky, &cb.ConfigValue{Value: []byte("ch11")}, 0, 0)
		chet(err, "tạo phong bì")
		chet(os.WriteFile(*tep, protoutil.MarshalOrPanic(env), 0o644), "ghi phong bì")
		fmt.Printf("đã ký và lưu phong bì (%d byte)\n", len(env.Payload)+len(env.Signature))
	case "gui":
		b, err := os.ReadFile(*vao)
		chet(err, "đọc phong bì")
		env := &cb.Envelope{}
		chet(proto.Unmarshal(b, env), "giải mã phong bì")
		pem, err := os.ReadFile(*ca)
		chet(err, "đọc chứng thư TLS gốc")
		pool := x509.NewCertPool()
		pool.AppendCertsFromPEM(pem)
		conn, err := grpc.NewClient(*ord, grpc.WithTransportCredentials(credentials.NewClientTLSFromCert(pool, "")))
		chet(err, "kết nối")
		defer conn.Close()
		ctx, huy := context.WithTimeout(context.Background(), 30*time.Second)
		defer huy()
		luong, err := ab.NewAtomicBroadcastClient(conn).Broadcast(ctx)
		chet(err, "mở luồng Broadcast")
		chet(luong.Send(env), "gửi")
		r, err := luong.Recv()
		if err != nil {
			st, _ := status.FromError(err)
			fmt.Printf("Broadcast: lỗi gRPC %s: %s\n", st.Code(), st.Message())
			return
		}
		fmt.Printf("Broadcast: %s %s\n", r.Status, r.Info)
	}
}
