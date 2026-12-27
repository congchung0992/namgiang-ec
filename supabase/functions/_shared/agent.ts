// Tra bằng phiên gọi. Dùng service_role ở đây sẽ làm mất auth.uid().
// Gọi thẳng bằng fetch: thêm supabase-js ở đây sẽ đổi bản thư viện của hàm dùng chung (tro-ly từng không khởi động được).
// method "GET" chỉ dùng cho tro-ly: cổng nối chỉ được đọc, gọi POST bị chot_ket_noi trả 403.
export async function chanAgent(req: Request, method: "GET" | "POST" = "POST"): Promise<boolean> {
  const token = (req.headers.get("authorization") || "").replace(/^Bearer\s+/i, "").trim();
  if (!token) return false; // Hàm đích vẫn kiểm đăng nhập hoặc khoá lịch.
  try {
    const r = await fetch(Deno.env.get("SUPABASE_URL")! + "/rest/v1/rpc/la_agent", {
      method,
      headers: { apikey: Deno.env.get("SUPABASE_ANON_KEY")!, Authorization: "Bearer " + token, "Content-Type": "application/json" },
      body: method === "POST" ? "{}" : undefined,
    });
    const d = await r.json();
    // Máy chủ chưa chạy migration thì chưa có tài khoản agent nào: chỉ riêng lỗi "chưa có hàm" được qua.
    if (!r.ok) return !["PGRST202", "42883"].includes(d?.code);
    return d !== false;
  } catch {
    return true;
  }
}
