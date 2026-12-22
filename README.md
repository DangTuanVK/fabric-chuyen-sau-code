# Mã nguồn của sách "Hyperledger Fabric chuyên sâu"

Mã đi kèm sách **Hyperledger Fabric chuyên sâu -- Từ định danh đến đồng thuận
Byzantine: kiến trúc, mã nguồn và thực nghiệm** (TS. Đặng Minh Tuấn). Các con số,
bảng và kết quả chạy in trong sách do các chương trình trong kho này sinh ra; đầu
ra gốc lưu ở `chNN/ket-qua/`. Trong sách, đường dẫn bắt đầu bằng `code/` tính từ
thư mục gốc của kho này.

Mọi thứ chạy trên Fabric v3.1.5 build từ mã nguồn, không dùng container; phiên bản
và commit của từng kho mã ghi ở `VERSIONS.md`. Các kịch bản cần hai biến môi trường:
`FABRIC_SRC` trỏ tới mã nguồn Fabric đã checkout đúng commit, và `FABRIC_TOOLS` trỏ
tới thư mục chứa các tệp chạy đã build cùng dữ liệu của mạng thử. Phụ lục "Dựng
môi trường và chạy lại thực nghiệm" của sách mô tả bố cục thư mục, cách biên dịch
và tệp `env.sh` đặt hai biến này; trước khi chạy: `source <fabric-tools>/env.sh`.

Các mạng thử chỉ nghe trên 127.0.0.1. Chứng thư và định danh xuất hiện trong
`ket-qua/` là của mạng thử, sinh lại ở mỗi lần chạy; kho không chứa khóa riêng nào.

Giấy phép: MIT (tệp `LICENSE`). Mã Fabric được trích hoặc gọi theo giấy phép
Apache 2.0 của dự án Hyperledger Fabric.

| Thư mục | Nội dung | Lệnh |
|---|---|---|
| `kiemchung/` | Kiểm thử Go xác nhận các nhận định rút từ đọc mã. Mỗi tệp `*_test.go` được ghép vào đúng gói của Fabric bằng `go test -overlay`, không sửa mã Fabric. Kết quả ở `kiemchung/ket-qua/*.txt`. | `./kiemchung/chay.sh` |
| `mangthu/` | Mạng thử nhỏ nhất: một nút sắp thứ tự Raft, một peer, kênh `mangthu` bật `V3_0`, chỉ nghe trên 127.0.0.1 (cổng 17050–17052, 17443, 18443, 18446). Dữ liệu nằm ở `fabric-tools/mangthu`. | `./mangthu/mang.sh tao`, `chay`, `trangthai`, `dung`, `xoa` |
| `ch01/` … `ch03/` | Thực nghiệm của chương 1–3; kết quả ở `ket-qua/` của từng thư mục. | `chNN/chay.sh` |
| `ch04/` | Chương 4: mạng hai tổ chức, chaincode `sotaisan` viết trên shim và chạy dạng dịch vụ (`chaincode/`), builder ngoài (`builder/`), đủ vòng đời kể cả các lệnh bị từ chối. | `ch04/chay.sh` |
| `ch05/` | Chương 5: mạng ba tổ chức, công cụ `sachgw` (`congcu/`) tạo đề nghị và gọi thẳng dịch vụ `Endorser`, `Gateway`; tập đọc ghi, phản hồi lệch, kế hoạch chứng thực, chính sách theo khóa. | `ch05/chay.sh` |
| `ch06/` | Chương 6: cụm bốn nút sắp thứ tự Raft, không có peer; công cụ `sachord` (`congcu/`) gửi phong bì tới `Broadcast` và đọc khối qua `Deliver`; cắt khối, đổi lãnh đạo, mất quá bán, snapshot, thêm bớt nút; `raft_nho.py` mô phỏng Raft ba nút; `blockcutter_ch06_test.go` chạy bộ cắt khối thật. | `ch06/chay.sh` |
| `ch07/` | Chương 7: cụm bốn nút sắp thứ tự BFT (SmartBFT), không có peer; công cụ `sachord7` (`congcu/`) gửi tới mọi nút như Gateway và đọc chữ ký IdentifierHeader; ba pha, quorum, đổi view, loại giao dịch; `bft_nho.py` mô phỏng lãnh đạo gian dối; `quorum_ch07_test.go` tính quorum bằng hàm thật. | `ch07/chay.sh` |
| `ch08/` | Chương 8: kiểm tra giao dịch và MVCC, không dựng mạng. `validator_ch08_test.go` chạy bộ kiểm tra MVCC thật của Fabric (gói `core/ledger/kvledger/txmgmt/validation`, ghép bằng `-overlay`) trên khối bốn giao dịch của Mục 5.12 và ba biến thể; `lan-theo.sh` in ngăn xếp tại `validateKVRead` và bắt dòng log thật; `mvcc_nho.py` mô phỏng quy tắc MVCC và đo thông lượng khóa nóng so với khóa phân mảnh. | `ch08/chay.sh`, `ch08/lan-theo.sh`, `ch08/mvcc_nho.py` |
| `ch09/` | Chương 9: lưu trữ sổ cái, không dựng mạng. Bốn kiểm thử overlay (`chay.sh`): `blockhash_test.go` tính băm đầu khối và băm dữ liệu bằng `protoutil`; `statekey_test.go` và `historykey_test.go` mã hóa khóa trạng thái và lịch sử; `blockstream_test.go` phát hiện khối ghi dở. `bam_khoi.py` tính lại băm khối và các khóa từ đầu (kể cả ASN.1 DER) để đối chiếu. | `ch09/chay.sh`, `ch09/bam_khoi.py` |
| `ch10/` | Chương 10: dữ liệu riêng tư và gossip, không dựng mạng. `chay.sh` chạy hai kiểm thử overlay (`hash_ch10_test.go`: băm khóa và giá trị bằng hàm của Fabric; `btl_ch10_test.go`: khối hết hạn theo `blockToLive`). `doan_gia.py` dò giá trị từ mã băm không muối; `phat_rieng.py` mô phỏng thuật toán chọn peer để phát dữ liệu riêng tư. | `ch10/chay.sh`, `ch10/doan_gia.py`, `ch10/phat_rieng.py` |
| `ch11/` | Chương 11: vận hành và bảo mật trên mạng thử một nút sắp thứ tự, một peer (dữ liệu riêng ở `fabric-tools/ch11`). `chay.sh` gọi dịch vụ vận hành và `osnadmin`, tạo chứng thư client 60 giây bằng `openssl` và gửi lại đề nghị, phong bì đã ký sau khi hết hạn; công cụ `sachhan` (`congcu/`) ký sẵn và lưu phong bì; `ca_nho.py` tính lại quy tắc `maxenrollments` và hạn chứng thư CA theo mã fabric-ca. | `ch11/chay.sh`, `ch11/ca_nho.py` |
| `ch12/` | Chương 12: ứng dụng truy xuất nguồn gốc trên mạng ba tổ chức của chương 5 (dữ liệu riêng ở `fabric-tools/ch12`). Chaincode `nguongoc` (`chaincode/`) viết trên shim với bộ định tuyến theo quy tắc của Contract API; ứng dụng `sachud` (`congcu/`) gọi thẳng các RPC của Gateway: gửi (ba chữ ký, ba lời gọi), truy vấn, gửi đồng thời, đọc sự kiện. | `ch12/chay.sh` |
| `phuluc/` | Công cụ của bản thảo: `nguonma.py` gắn dòng nguồn cho khối mã trích trong các chương, `kiemtrich.py` kiểm khối trích đúng nguyên văn, `kiemalg.py` kiểm dòng nguồn của giả mã. Cần thư mục bản thảo của sách. | chạy từ gốc sách |
