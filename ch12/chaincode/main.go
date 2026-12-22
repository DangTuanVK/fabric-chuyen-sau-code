// Chaincode "nguongoc" của chương 12: truy xuất nguồn gốc lô hàng. Viết trên shim và chạy dạng dịch vụ như
// chaincode của chương 4, 5. Phần đầu là một bộ định tuyến nhỏ theo đúng ba quy tắc của Contract API
// (tách "Hợp đồng:Hàm" tại dấu ':' cuối, viết hoa chữ đầu tên hàm, tra phương thức bằng phản chiếu),
// vì thư viện fabric-contract-api-go không biên dịch được ngoại tuyến trên máy của sách.
package main

import (
	"encoding/json"
	"fmt"
	"os"
	"reflect"
	"strings"
	"unicode"

	"github.com/hyperledger/fabric-chaincode-go/v2/shim"
	pb "github.com/hyperledger/fabric-protos-go-apiv2/peer"
)

// LoHang là "hợp đồng": mỗi phương thức công khai nhận (stub, các đối số chuỗi) và trả (chuỗi, lỗi).
type LoHang struct{}

type banGhi struct {
	Ma      string `json:"ma"`
	SanPham string `json:"sanPham"`
	Chu     string `json:"chu"`
}

const chiMuc = "chu~ma" // khóa ghép (chủ, mã lô) để liệt kê lô theo chủ

func doc(stub shim.ChaincodeStubInterface, ma string) (*banGhi, error) {
	b, err := stub.GetState(ma)
	if err != nil {
		return nil, err
	}
	if b == nil {
		return nil, nil
	}
	r := &banGhi{}
	return r, json.Unmarshal(b, r)
}

func ghi(stub shim.ChaincodeStubInterface, r *banGhi) error {
	b, _ := json.Marshal(r)
	if err := stub.PutState(r.Ma, b); err != nil {
		return err
	}
	k, err := stub.CreateCompositeKey(chiMuc, []string{r.Chu, r.Ma})
	if err != nil {
		return err
	}
	return stub.PutState(k, []byte{0}) // giá trị của mục chỉ mục phải khác rỗng
}

// TaoLo tạo một lô mới; đọc trước khi ghi để hai lệnh tạo trùng mã không cùng hợp lệ.
func (LoHang) TaoLo(stub shim.ChaincodeStubInterface, ma, sanPham, chu string) (string, error) {
	cu, err := doc(stub, ma)
	if err != nil {
		return "", err
	}
	if cu != nil {
		return "", fmt.Errorf("lô %s đã tồn tại", ma)
	}
	if err := ghi(stub, &banGhi{ma, sanPham, chu}); err != nil {
		return "", err
	}
	return "đã tạo " + ma, stub.SetEvent("TaoLo", []byte(ma+" thuộc "+chu))
}

// ChuyenLo đổi chủ của một lô: đọc, sửa, ghi trên cùng một khóa.
func (LoHang) ChuyenLo(stub shim.ChaincodeStubInterface, ma, chuMoi string) (string, error) {
	r, err := doc(stub, ma)
	if err != nil {
		return "", err
	}
	if r == nil {
		return "", fmt.Errorf("không có lô %s", ma)
	}
	k, _ := stub.CreateCompositeKey(chiMuc, []string{r.Chu, r.Ma})
	if err := stub.DelState(k); err != nil {
		return "", err
	}
	chuCu := r.Chu
	r.Chu = chuMoi
	if err := ghi(stub, r); err != nil {
		return "", err
	}
	return chuCu + " -> " + chuMoi, stub.SetEvent("ChuyenLo", []byte(ma+": "+chuCu+" -> "+chuMoi))
}

func (LoHang) XemLo(stub shim.ChaincodeStubInterface, ma string) (string, error) {
	b, err := stub.GetState(ma)
	if err != nil || b == nil {
		return "", fmt.Errorf("không có lô %s", ma)
	}
	return string(b), nil
}

// LichSu trả các chủ của lô theo chỉ mục lịch sử, mới nhất trước.
func (LoHang) LichSu(stub shim.ChaincodeStubInterface, ma string) (string, error) {
	it, err := stub.GetHistoryForKey(ma)
	if err != nil {
		return "", err
	}
	defer it.Close()
	var ra []string
	for it.HasNext() {
		m, err := it.Next()
		if err != nil {
			return "", err
		}
		r := &banGhi{}
		_ = json.Unmarshal(m.Value, r)
		ra = append(ra, fmt.Sprintf("%s(tx %s)", r.Chu, m.TxId[:8]))
	}
	return strings.Join(ra, " <- "), nil
}

func (LoHang) LoCuaChu(stub shim.ChaincodeStubInterface, chu string) (string, error) {
	it, err := stub.GetStateByPartialCompositeKey(chiMuc, []string{chu})
	if err != nil {
		return "", err
	}
	defer it.Close()
	var ra []string
	for it.HasNext() {
		kv, _ := it.Next()
		_, p, _ := stub.SplitCompositeKey(kv.Key)
		ra = append(ra, p[1])
	}
	return strings.Join(ra, ","), nil
}

// --- bộ định tuyến ---

type cc struct{ hopDong map[string]reflect.Value }

func (cc) Init(shim.ChaincodeStubInterface) *pb.Response { return shim.Success(nil) }

func (c cc) Invoke(stub shim.ChaincodeStubInterface) *pb.Response {
	ten, args := stub.GetFunctionAndParameters()
	hd, fn := "LoHang", ten // hợp đồng mặc định
	if i := strings.LastIndex(ten, ":"); i >= 0 {
		hd, fn = ten[:i], ten[i+1:]
	}
	v, ok := c.hopDong[hd]
	if !ok {
		return shim.Error("không có hợp đồng " + hd)
	}
	if fn == "" {
		return shim.Error("tên hàm rỗng")
	}
	r := []rune(fn)
	r[0] = unicode.ToUpper(r[0])
	m := v.MethodByName(string(r))
	if !m.IsValid() {
		return shim.Error(fmt.Sprintf("hợp đồng %s không có hàm %s", hd, fn))
	}
	if len(args) < m.Type().NumIn()-1 {
		return shim.Error(fmt.Sprintf("thiếu đối số: cần %d, nhận %d", m.Type().NumIn()-1, len(args)))
	}
	in := []reflect.Value{reflect.ValueOf(stub)}
	for _, a := range args[:m.Type().NumIn()-1] { // đối số thừa bị bỏ qua, như Contract API
		in = append(in, reflect.ValueOf(a))
	}
	out := m.Call(in)
	if e := out[1].Interface(); e != nil {
		return shim.Error(e.(error).Error())
	}
	return shim.Success([]byte(out[0].String()))
}

func main() {
	srv := &shim.ChaincodeServer{
		CCID:     os.Getenv("CHAINCODE_ID"),
		Address:  os.Getenv("CHAINCODE_SERVER_ADDRESS"),
		CC:       cc{map[string]reflect.Value{"LoHang": reflect.ValueOf(LoHang{})}},
		TLSProps: shim.TLSProperties{Disabled: true},
	}
	if err := srv.Start(); err != nil {
		fmt.Fprintf(os.Stderr, "lỗi: %v\n", err)
		os.Exit(1)
	}
}
