# Phiên bản mã nguồn dùng cho sách

Ghi ngày 13/12/2026. Mọi trích dẫn mã và số dòng trong sách lấy theo các commit dưới đây.

| Repo | Nhánh hoặc bản phát hành | Commit | Ngày commit |
|---|---|---|---|
| [fabric](https://github.com/hyperledger/fabric) | `v3.1.5` | `86c1172bec37e6590c6b1ae6f847833df48d65fc` | 18/06/2026 |
| [fabric-protos](https://github.com/hyperledger/fabric-protos) | `v0.3.7` | `baeb2970deaae117a1cb9cbdca21c60b359bfa68` | 19/02/2025 |
| [fabric-chaincode-go](https://github.com/hyperledger/fabric-chaincode-go) | `v2.3.0` | `fc2b4bb62e38eb681c621c9a46aa0fbd335732ff` | 11/02/2025 |
| [fabric-contract-api-go](https://github.com/hyperledger/fabric-contract-api-go) | `v2.2.4` | `9cb45d86f3a481ad5b601a2d4ca766a5a3a639ee` | 12/10/2026 |
| [fabric-gateway](https://github.com/hyperledger/fabric-gateway) | `v1.13.0` | `b0dc860335c26c1df0614c4fd328fab6ada62d7c` | 12/10/2026 |
| [fabric-ca](https://github.com/hyperledger/fabric-ca) | `v1.5.24` | `35ba964d76986f65f7d3c33433d198d60d69edff` | 10/12/2026 |
| [fabric-samples](https://github.com/hyperledger/fabric-samples) | `main` | `5789681b4f4d24e58fa40f19a69f5496892374b6` | 18/09/2026 |
| [fabric-rfcs](https://github.com/hyperledger/fabric-rfcs) | `main` | `5b17797655f29c9adb3c46e657aeef437be6cfc1` | 03/03/2026 |
| [fabric-x](https://github.com/hyperledger/fabric-x) | `v1.0.5` | `75ba86c52f0679a74c918dd3bc61c0a9985085be` | 10/12/2026 |

- `fabric` có hai dòng đang được bảo trì: v3.1.x (dùng ở đây) và v2.5.x, bản hỗ trợ dài hạn, mới nhất là v2.5.16.
- `fabric-protos` và `fabric-chaincode-go` đặt đúng phiên bản ghi trong `fabric/go.mod`.
- Các thư viện Raft, SmartBFT và mật mã (`fabric-lib-go`) nằm sẵn trong `fabric/vendor/`.
- `fabric-x` đã đổi tên dự án thành Chaguar. Repo này chứa tài liệu, công cụ và kiểm thử tích hợp; bộ sắp thứ tự và bộ cam kết ở các repo khác, chưa tải.

## Lấy lại đúng các phiên bản này

Chạy trong thư mục chứa file này:

```bash
[ -d fabric ] || git clone https://github.com/hyperledger/fabric.git
git -C fabric checkout v3.1.5
[ -d fabric-protos ] || git clone https://github.com/hyperledger/fabric-protos.git
git -C fabric-protos checkout v0.3.7
[ -d fabric-chaincode-go ] || git clone https://github.com/hyperledger/fabric-chaincode-go.git
git -C fabric-chaincode-go checkout v2.3.0
[ -d fabric-contract-api-go ] || git clone https://github.com/hyperledger/fabric-contract-api-go.git
git -C fabric-contract-api-go checkout v2.2.4
[ -d fabric-gateway ] || git clone https://github.com/hyperledger/fabric-gateway.git
git -C fabric-gateway checkout v1.13.0
[ -d fabric-ca ] || git clone https://github.com/hyperledger/fabric-ca.git
git -C fabric-ca checkout v1.5.24
[ -d fabric-samples ] || git clone https://github.com/hyperledger/fabric-samples.git
git -C fabric-samples checkout 5789681b4f4d24e58fa40f19a69f5496892374b6
[ -d fabric-rfcs ] || git clone https://github.com/hyperledger/fabric-rfcs.git
git -C fabric-rfcs checkout 5b17797655f29c9adb3c46e657aeef437be6cfc1
[ -d fabric-x ] || git clone https://github.com/hyperledger/fabric-x.git
git -C fabric-x checkout v1.0.5
```

## Khi cập nhật

Nếu đổi phiên bản repo nào thì sửa bảng trên, `chapters/appendix/main.tex`, `references.bib`, rồi kiểm tra lại các trích dẫn lấy từ repo đó.
