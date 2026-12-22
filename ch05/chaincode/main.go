// Chaincode thử nghiệm của chương 5: chaincode sotaisan của chương 4 thêm các hàm chuyen, thutu,
// giomay, khoangghi, datcs, xemcs. Viết trực tiếp trên shim (không dùng Contract API),
// chạy dạng dịch vụ (chaincode as a service): tiến trình này mở cổng gRPC và peer kết nối tới.
// Biến môi trường: CHAINCODE_ID (package ID), CHAINCODE_SERVER_ADDRESS (địa chỉ lắng nghe).
package main

import (
	"fmt"
	"os"
	"runtime/debug"
	"strconv"
	"strings"
	"time"

	"github.com/hyperledger/fabric-chaincode-go/v2/pkg/statebased"
	"github.com/hyperledger/fabric-chaincode-go/v2/shim"
	pb "github.com/hyperledger/fabric-protos-go-apiv2/peer"
)

type SoTaiSan struct{}

func (SoTaiSan) Init(stub shim.ChaincodeStubInterface) *pb.Response { return shim.Success(nil) }

func (SoTaiSan) Invoke(stub shim.ChaincodeStubInterface) *pb.Response {
	fn, a := stub.GetFunctionAndParameters()
	switch fn {
	case "set": // set <khóa> <giá trị>
		if err := stub.PutState(a[0], []byte(a[1])); err != nil {
			return shim.Error(err.Error())
		}
		return shim.Success(nil)
	case "get": // get <khóa>
		v, err := stub.GetState(a[0])
		if err != nil {
			return shim.Error(err.Error())
		}
		return shim.Success(v)
	case "del":
		if err := stub.DelState(a[0]); err != nil {
			return shim.Error(err.Error())
		}
		return shim.Success(nil)
	case "ghidoc": // ghi, sau đó đọc lại cùng khóa trong một giao dịch
		truoc, _ := stub.GetState(a[0])
		if err := stub.PutState(a[0], []byte(a[1])); err != nil {
			return shim.Error(err.Error())
		}
		sau, _ := stub.GetState(a[0])
		return shim.Success([]byte(fmt.Sprintf("trước khi ghi: %q; sau khi ghi %q: %q", truoc, a[1], sau)))
	case "setghep": // setghep <loại> <thuộc tính 1> <thuộc tính 2> <giá trị>
		k, err := stub.CreateCompositeKey(a[0], a[1:3])
		if err != nil {
			return shim.Error(err.Error())
		}
		if err := stub.PutState(k, []byte(a[3])); err != nil {
			return shim.Error(err.Error())
		}
		return shim.Success([]byte(fmt.Sprintf("% x", k)))
	case "tiento": // tiento <loại> <thuộc tính...>: các khóa ghép có tiền tố đã cho
		it, err := stub.GetStateByPartialCompositeKey(a[0], a[1:])
		if err != nil {
			return shim.Error(err.Error())
		}
		defer it.Close()
		var ra []string
		for it.HasNext() {
			kv, err := it.Next()
			if err != nil {
				return shim.Error(err.Error())
			}
			_, attrs, _ := stub.SplitCompositeKey(kv.Key)
			ra = append(ra, strings.Join(attrs, "/")+"="+string(kv.Value))
		}
		return shim.Success([]byte(strings.Join(ra, " ")))
	case "khoang": // khoang <đầu> <cuối>: các khóa đơn trong [đầu, cuối); chỉ trả số khóa nếu nhiều hơn 12
		it, err := stub.GetStateByRange(a[0], a[1])
		if err != nil {
			return shim.Error(err.Error())
		}
		defer it.Close()
		var ks []string
		for it.HasNext() {
			kv, err := it.Next()
			if err != nil {
				return shim.Error(err.Error())
			}
			ks = append(ks, kv.Key)
		}
		if len(ks) > 12 {
			return shim.Success([]byte(fmt.Sprintf("%d khóa, từ %s tới %s", len(ks), ks[0], ks[len(ks)-1])))
		}
		return shim.Success([]byte(fmt.Sprintf("%d khóa: %s", len(ks), strings.Join(ks, " "))))
	case "dien": // dien <n>: ghi n khóa k0000, k0001, ...
		n, _ := strconv.Atoi(a[0])
		for i := 0; i < n; i++ {
			if err := stub.PutState(fmt.Sprintf("k%04d", i), []byte("x")); err != nil {
				return shim.Error(err.Error())
			}
		}
		return shim.Success(nil)
	case "chuyen": // chuyen <từ> <đến> <số>: đọc hai số dư, ghi hai số dư mới
		so, _ := strconv.Atoi(a[2])
		tu, _ := stub.GetState(a[0])
		den, _ := stub.GetState(a[1])
		x, _ := strconv.Atoi(string(tu))
		y, _ := strconv.Atoi(string(den))
		if x < so {
			return &pb.Response{Status: 409, Message: "số dư không đủ"}
		}
		if err := stub.PutState(a[0], []byte(strconv.Itoa(x-so))); err != nil {
			return shim.Error(err.Error())
		}
		if err := stub.PutState(a[1], []byte(strconv.Itoa(y+so))); err != nil {
			return shim.Error(err.Error())
		}
		return shim.Success([]byte(fmt.Sprintf("%s=%d %s=%d", a[0], x-so, a[1], y+so)))
	case "thutu": // ghi z, a, z; đọc m hai lần: để xem thứ tự và số mục trong tập đọc, tập ghi
		stub.PutState("z", []byte("1"))
		stub.GetState("m")
		stub.PutState("a2", []byte("2"))
		stub.GetState("m")
		stub.PutState("z", []byte("3"))
		stub.DelState("y")
		return shim.Success(nil)
	case "giomay": // giomay <khóa>: ghi đồng hồ của máy chạy chaincode; kết quả khác nhau giữa các peer
		v := strconv.FormatInt(time.Now().UnixNano(), 10)
		if err := stub.PutState(a[0], []byte(v)); err != nil {
			return shim.Error(err.Error())
		}
		return shim.Success(nil)
	case "khoangghi": // khoangghi <đầu> <cuối> <khóa>: đếm khóa trong khoảng và ghi kết quả vào <khóa>
		it, err := stub.GetStateByRange(a[0], a[1])
		if err != nil {
			return shim.Error(err.Error())
		}
		n := 0
		for it.HasNext() {
			if _, err := it.Next(); err != nil {
				return shim.Error(err.Error())
			}
			n++
		}
		it.Close()
		if err := stub.PutState(a[2], []byte(strconv.Itoa(n))); err != nil {
			return shim.Error(err.Error())
		}
		return shim.Success([]byte(strconv.Itoa(n)))
	case "datcs": // datcs <khóa> <MSP ID>...: đặt chính sách chứng thực theo khóa, mọi tổ chức nêu tên phải ký
		ep, err := statebased.NewStateEP(nil)
		if err != nil {
			return shim.Error(err.Error())
		}
		if err := ep.AddOrgs(statebased.RoleTypePeer, a[1:]...); err != nil {
			return shim.Error(err.Error())
		}
		cs, err := ep.Policy()
		if err != nil {
			return shim.Error(err.Error())
		}
		if err := stub.SetStateValidationParameter(a[0], cs); err != nil {
			return shim.Error(err.Error())
		}
		return shim.Success([]byte(fmt.Sprintf("chính sách %d byte", len(cs))))
	case "xemcs": // xemcs <khóa>: các tổ chức trong chính sách theo khóa
		cs, err := stub.GetStateValidationParameter(a[0])
		if err != nil {
			return shim.Error(err.Error())
		}
		if len(cs) == 0 {
			return shim.Success([]byte("không có chính sách theo khóa"))
		}
		ep, err := statebased.NewStateEP(cs)
		if err != nil {
			return shim.Error(err.Error())
		}
		return shim.Success([]byte(strings.Join(ep.ListOrgs(), ",")))
	case "trangthai": // trangthai <mã>: trả về phản hồi có mã trạng thái tùy ý
		n, _ := strconv.Atoi(a[0])
		return &pb.Response{Status: int32(n), Message: "mã " + a[0], Payload: []byte("payload " + a[0])}
	case "sukien": // sukien <tên> <mã trạng thái>
		stub.SetEvent(a[0], []byte("nội dung sự kiện"))
		n, _ := strconv.Atoi(a[1])
		return &pb.Response{Status: int32(n), Payload: []byte("ok")}
	case "ngu": // ngu <giây>: ngủ trước khi ghi, để thử thời hạn thực thi
		s, _ := strconv.Atoi(a[0])
		time.Sleep(time.Duration(s) * time.Second)
		err := stub.PutState("sau-khi-ngu", []byte("x"))
		fmt.Fprintf(os.Stderr, "ngu %ds xong, PutState sau khi ngủ: %v\n", s, err)
		return shim.Success(nil)
	case "nganxep": // trả về ngăn xếp lời gọi của chính tiến trình chaincode
		return shim.Success(debug.Stack())
	case "thongtin": // mã giao dịch, kênh, MSP của người gọi lấy từ định danh tuần tự hóa
		c, _ := stub.GetCreator()
		msp := ""
		if len(c) > 2 && int(c[1]) <= len(c)-2 { // SerializedIdentity: trường 1 là MSP ID
			msp = string(c[2 : 2+int(c[1])])
		}
		ts, _ := stub.GetTxTimestamp()
		return shim.Success([]byte(fmt.Sprintf("txid=%s kênh=%s người gọi thuộc %q, giờ giao dịch có=%v", stub.GetTxID(), stub.GetChannelID(), msp, ts != nil)))
	}
	return shim.Error("không có hàm " + fn)
}

func main() {
	srv := &shim.ChaincodeServer{
		CCID:     os.Getenv("CHAINCODE_ID"),
		Address:  os.Getenv("CHAINCODE_SERVER_ADDRESS"),
		CC:       SoTaiSan{},
		TLSProps: shim.TLSProperties{Disabled: true},
	}
	fmt.Fprintf(os.Stderr, "chaincode %s lắng nghe tại %s\n", srv.CCID, srv.Address)
	if err := srv.Start(); err != nil {
		fmt.Fprintf(os.Stderr, "lỗi: %v\n", err)
		os.Exit(1)
	}
}
