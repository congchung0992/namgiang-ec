# Trợ lý Nam Giang (bản thử, chỉ đọc)

Dùng được sau khi máy chủ đã bật cổng nối và điền `clientId` vào `.mcp.json`.

1. Mở cửa sổ lệnh tại thư mục này, chạy `claude --agent tro-ly-nam-giang`.
2. Gõ `/mcp`, chọn `tro-ly-nam-giang`, đăng nhập bằng tài khoản web rồi bấm "Cho phép đọc".
3. Hỏi: "hôm nay có gì", "dự án NG-26-01 sao rồi", "gói thầu nào còn thiếu giá".

Tài khoản phải có trong bảng `tro_ly_nguoi_dung` thì mới đọc được.

## Bật trên máy chủ (đúng thứ tự)

1. Chạy migration `20261224_tro_ly_cong_noi_chi_doc.sql`, thử bằng claim giả.
2. Deploy lại 6 Edge Function đã thêm chặn (giữ nguyên `verify_jwt` đang dùng của từng hàm) và để Cloudflare Pages lên bản có `functions/api/_middleware.js`, `oauth/consent.html`.
3. Deploy `tro-ly` với `verify_jwt=false` (hàm tự kiểm token).
4. SAU CÙNG mới bật OAuth server: đường dẫn đồng ý `/oauth/consent`, một client công khai đăng ký sẵn với redirect `http://localhost:8123/callback`, tắt đăng ký động. Điền `clientId` vào `.mcp.json`.
5. Thử bằng token cổng nối: ghi bị 403; `PUT /auth/v1/user` phải bị từ chối.

Thêm bảng mới sau này: chạy lại migration (câu kiểm ở đầu file).
