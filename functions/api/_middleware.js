// Chạy trước mọi /api/*: token của cổng nối trợ lý (Supabase OAuth, có claim client_id) chỉ được đọc qua cổng nối,
// không được dùng để lấy tệp Drive, tải lên hay đổi khoá. Phiên đăng nhập web không có claim này nên đi qua như cũ.
function laKetNoi(request) {
  const t = (request.headers.get("authorization") || "").replace(/^Bearer\s+/i, "").split(".")[1];
  if (!t) return false;
  try { return "client_id" in JSON.parse(atob(t.replace(/-/g, "+").replace(/_/g, "/"))); } catch { return false; }
}

export function onRequest({ request, next }) {
  if (laKetNoi(request)) return new Response(JSON.stringify({ error: "ket_noi_chi_doc" }), { status: 403, headers: { "content-type": "application/json; charset=utf-8" } });
  return next();
}
