import { chanAgent } from "../_shared/agent.ts";
// Supabase Edge Function: ai-dm
// Xếp công tác BOQ vào đầu mục công việc (anh Chung 07/11/2026): Claude đọc danh sách công tác, đầu mục hiện có, các lần anh đã
// kéo thả (quy tắc) và lời dặn, trả về các công tác nên chuyển đầu mục. Web chỉ gợi ý, anh duyệt mới lưu. Người gọi phải đăng nhập.
// action "ct_merge" (09/11/2026): tìm các công tác cùng loại nhưng khác tên / đơn vị để gộp; web tự tính hệ số và so đơn giá, anh duyệt mới lưu.
// action "pq_set" (12/11/2026): đọc lời dặn và ảnh chụp bảng quyền có ghi chú, trả về các ô quyền cần đổi; web cho anh tick rồi mới lưu.
import { createClient } from "npm:@supabase/supabase-js@2.45.4";
import Anthropic from "npm:@anthropic-ai/sdk@1.5.0";

const CORS = { "access-control-allow-origin": "*", "access-control-allow-headers": "authorization, content-type, apikey, x-client-info", "access-control-allow-methods": "POST, OPTIONS" };
const json = (o: unknown, s = 200) => new Response(JSON.stringify(o), { status: s, headers: { ...CORS, "content-type": "application/json; charset=utf-8" } });
// Token của cổng nối trợ lý (Supabase OAuth) có claim client_id: chỉ được đọc qua cổng nối, không gọi hàm này.
const laKetNoi = (t: string) => {
  try { return "client_id" in JSON.parse(atob(t.split(".")[1].replace(/-/g, "+").replace(/_/g, "/"))); } catch { return false; }
};
const MODELS = ["claude-opus-5-5", "claude-sonnet-5-5", "claude-haiku-5-5"];
const pickModel = (act: string, cms: string, def: string) => { let cm: any = {}; try { cm = JSON.parse(cms || "{}"); } catch { /* bỏ qua */ } return MODELS.includes(cm[act]) ? cm[act] : MODELS.includes(def) ? def : MODELS[0]; };
const SYS = `Bạn là QS của tổng thầu xây dựng Nam Giang. Nhiệm vụ: xếp mỗi công tác BOQ vào đúng ĐẦU MỤC CÔNG VIỆC (nhóm theo loại công việc, để giao thầu và theo dõi), không xếp theo hạng mục / nhà.
Đầu mục thường gặp: Công tác cọc, Công tác cừ, Công tác cọc tre, Công tác đất (đào, đắp, lấp, đầm, san lấp, cát đen, vận chuyển đất), Công tác kết cấu (bê tông, cốt thép, ván khuôn, nilon lót, xoa nền, cắt mạch), Công tác xây trát (xây, trát, láng, sơn, bả, giàn giáo), Công tác trần, sàn (trần, sàn, lát, ốp), Công tác cửa, Phần kết cấu thép và bao che, Đường và cảnh quan; phần cơ điện giữ theo hệ.
QUY TẮC:
- "quy_tac" là các lần người dùng tự chuyển: coi là đúng tuyệt đối và suy rộng cho công tác tương tự.
- "loi_dan" là ý người dùng: phải làm theo.
- Ưu tiên tên đầu mục có sẵn trong "dau_muc"; chỉ đặt tên mới khi thật sự không hợp đầu mục nào (tên ngắn, tiếng Việt có dấu, bắt đầu bằng "Công tác").
- Chỉ trả về công tác CẦN CHUYỂN (đầu mục mới khác đầu mục hiện tại). Công tác đang đúng thì bỏ qua. Không chắc thì bỏ qua.
- "ly_do" tối đa 12 chữ.`;
const SCHEMA = {
  type: "object",
  properties: { moves: { type: "array", items: { type: "object", properties: { k: { type: "string" }, dm: { type: "string" }, ly_do: { type: "string" } }, required: ["k", "dm", "ly_do"], additionalProperties: false } } },
  required: ["moves"],
  additionalProperties: false
};

const SYS_MG = `Nếu có "loi_dan" (lời dặn của anh Chung) thì làm đúng theo lời dặn, lời dặn ưu tiên hơn mọi quy tắc dưới đây. Luôn bỏ các nhóm cùng đơn vị tính mà đơn giá (dg_vt + dg_nc) lệch nhau quá 3%.
Bạn là QS của tổng thầu xây dựng Nam Giang. Nhiệm vụ: tìm các CÔNG TÁC BOQ THỰC CHẤT LÀ CÙNG MỘT LOẠI (cùng vật liệu, cùng quy cách, cùng cách thi công) nhưng ghi tên khác nhau, khác vị trí (khu vực, tầng, nhà) hoặc khác đơn vị (tấn/kg, m2/gói…), để gộp thành một công tác khi giao thầu.
QUY TẮC:
- Chỉ gom khi chắc chắn cùng loại; đơn giá vật tư "dg_vt" và nhân công "dg_nc" sau khi quy đổi đơn vị phải xấp xỉ nhau (ví dụ 24.500.000 đ/tấn và 24.500 đ/kg là cùng loại).
- Khác quy cách (kích thước, mác, chiều dày, chủng loại) thì KHÔNG gom.
- "ten_chung": tên ngắn, tiếng Việt có dấu, bỏ phần vị trí. "dvt_chung": đơn vị của dòng có giá trị lớn nhất hoặc đơn vị phổ biến nhất.
- "ly_do" tối đa 20 chữ. Mỗi nhóm ít nhất 2 công tác; mỗi công tác chỉ thuộc 1 nhóm. Không chắc thì bỏ qua.`;
const SCHEMA_MG = {
  type: "object",
  properties: { groups: { type: "array", items: { type: "object", properties: { ks: { type: "array", items: { type: "string" } }, ten_chung: { type: "string" }, dvt_chung: { type: "string" }, ly_do: { type: "string" } }, required: ["ks", "ten_chung", "dvt_chung", "ly_do"], additionalProperties: false } } },
  required: ["groups"],
  additionalProperties: false
};

const SYS_PQ = `Bạn là trợ lý quản trị hệ thống của tổng thầu xây dựng Nam Giang. Nhiệm vụ: đọc lời dặn (và ảnh chụp bảng phân quyền có khoanh, ghi chú nếu có) của anh Chung, đổi thành danh sách THAY ĐỔI quyền.
Mức quyền: 0 = Ẩn (không thấy), 1 = Xem (thấy số liệu, không sửa), 2 = Sửa (được nhập, sửa).
"chuc_danh" là danh sách mã chức danh và tên; "khu_vuc" là danh sách mã màn hình/tab, tên và nhóm; "hien_tai" là mức đang dùng theo [chức danh][khu vực].
QUY TẮC:
- Chỉ dùng đúng mã chức danh và mã khu vực có trong danh sách; tên trong lời dặn/ảnh có thể viết tắt hoặc khác chữ, hãy ghép với mục gần nghĩa nhất.
- Chỉ trả các ô CẦN ĐỔI so với "hien_tai". Lời dặn dạng "chỉ X được…" nghĩa là các chức danh khác về mức thấp hơn nếu đang cao hơn.
- Ảnh: đọc chữ ghi chú, mũi tên, khoanh đỏ để hiểu ý; ô bị gạch hoặc ghi "ẩn" là mức 0.
- Lời dặn có thể là lời than khi thử vai (vd "đóng vai X mà không làm được Y"): hiểu là muốn X được làm Y.
- "tom_tat": 1 câu nói lại ý anh dặn bằng lời thường (ai, được làm gì), không dùng mã.
- "ghi_chu": viết cho người không rành máy tính đọc là hiểu, xưng "anh", câu đầy đủ, KHÔNG dùng mã (t:, c:, p:, hcns…) và từ kỹ thuật ("khu vực", "danh sách", "mức 2"); gọi màn hình, chức danh bằng tên trên bảng quyền. Nếu đổi được: để trống hoặc nhắc điều cần lưu ý. Nếu không đổi ô nào: nói rõ vì sao (đã đúng sẵn: ai đã được làm gì; hoặc bảng quyền chưa có mục đó: nói tên việc anh dặn chưa có trên bảng, cần nhờ người làm phần mềm bổ sung) và anh cần làm gì tiếp (vd tải lại trang, đăng nhập lại, kiểm tra ô nào). Tối đa 60 chữ.
- Không chắc thì không đổi, nói điều chưa rõ trong "ghi_chu". "ly_do" tối đa 12 chữ, lời thường.`;
const SCHEMA_PQ = {
  type: "object",
  properties: { thay_doi: { type: "array", items: { type: "object", properties: { chuc_danh: { type: "string" }, khu_vuc: { type: "string" }, muc: { type: "integer", enum: [0, 1, 2] }, ly_do: { type: "string" } }, required: ["chuc_danh", "khu_vuc", "muc", "ly_do"], additionalProperties: false } }, tom_tat: { type: "string" }, ghi_chu: { type: "string" } },
  required: ["thay_doi", "tom_tat", "ghi_chu"],
  additionalProperties: false
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: CORS });
  if (req.method !== "POST") return json({ error: "bad_request" }, 405);
  if (await chanAgent(req)) return json({ error: "forbidden" }, 403);
  const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false, autoRefreshToken: false } });
  const token = (req.headers.get("authorization") || "").replace(/^Bearer\s+/i, "");
  if (laKetNoi(token)) return json({ error: "ket_noi_chi_doc" }, 403);
  if (!token) return json({ error: "auth" }, 401);
  const { data: who, error: whoErr } = await admin.auth.getUser(token);
  if (whoErr || !who?.user) return json({ error: "auth" }, 401);
  { const { data: qok } = await admin.rpc("ai_quota_ok", { uid: who.user.id }); if (qok === false) return json({ error: "het_luot_ngay" }, 429); }
  let b: any;
  try { b = await req.json(); } catch { return json({ error: "bad_json" }, 400); }
  const { data: S } = await admin.from("app_secrets").select("name,value").in("name", ["claude", "claude_model", "claude_models"]);
  const get = (n: string) => (S || []).find((x: any) => x.name === n)?.value || "";
  const key = Deno.env.get("ANTHROPIC_API_KEY") || get("claude");
  if (!key) return json({ error: "chua_ket_noi" }, 503);
  const MG = b.action === "ct_merge", PQ = b.action === "pq_set", ACT = PQ ? "pq_set" : MG ? "ct_merge" : "dm_group";
  const model = pickModel(ACT, get("claude_models"), get("claude_model")), t0 = Date.now();
  const s = (v: any, n: number) => String(v ?? "").slice(0, n);
  if (PQ) {
    const roles = (Array.isArray(b.roles) ? b.roles : []).slice(0, 30).map((x: any) => ({ ma: s(x?.[0], 30), ten: s(x?.[1], 80) }));
    const areas = (Array.isArray(b.areas) ? b.areas : []).slice(0, 120).map((x: any) => ({ ma: s(x?.[0], 40), ten: s(x?.[1], 80), nhom: s(x?.[2], 40) }));
    const R = new Set(roles.map((x: any) => x.ma)), A = new Set(areas.map((x: any) => x.ma));
    const imgs = (Array.isArray(b.images) ? b.images : []).slice(0, 4).filter((m: any) => /^image\/(jpeg|png|webp|gif)$/.test(m?.media_type) && typeof m?.data === "string" && m.data.length < 3000000);
    const content: any[] = imgs.map((m: any) => ({ type: "image", source: { type: "base64", media_type: m.media_type, data: m.data } }));
    content.push({ type: "text", text: JSON.stringify({ loi_dan: s(b.text, 4000), chuc_danh: roles, khu_vuc: areas, hien_tai: b.cur && typeof b.cur === "object" ? b.cur : {} }) });
    const r: any = { model, max_tokens: 16000, system: SYS_PQ, messages: [{ role: "user", content }], output_config: { effort: "medium", format: { type: "json_schema", schema: SCHEMA_PQ } } };
    if (model !== "claude-haiku-5-5") { r.betas = ["server-side-fallback-2026-07-01"]; r.fallbacks = "default"; }
    let out: any = null, err = "", used = model, tin = 0, tout = 0;
    try {
      const msg: any = await new Anthropic({ apiKey: key, timeout: 140000, maxRetries: 1 }).beta.messages.stream(r).finalMessage();
      const u = msg.usage || {}; used = msg.model || model; tin = (u.input_tokens || 0) + (u.cache_read_input_tokens || 0) + (u.cache_creation_input_tokens || 0); tout = u.output_tokens || 0;
      out = JSON.parse((msg.content || []).filter((c: any) => c.type === "text").map((c: any) => c.text).join("").trim());
    } catch (e) {
      err = e instanceof Anthropic.AuthenticationError ? "sai_khoa" : e instanceof Anthropic.RateLimitError ? "het_luot" : e instanceof Anthropic.APIError && (e.status || 0) >= 500 ? "qua_tai" : "ai_error";
      console.error("pq_set", err, String((e as Error)?.message || e).slice(0, 200));
    }
    try { await admin.from("ai_usage").insert({ user_id: who.user.id, provider: "claude", action: "pq_set", model: used, in_tok: tin, out_tok: tout, ms: Date.now() - t0, ok: !err, err: err || null, project_id: null }); } catch (_) { /* bỏ qua */ }
    if (err || !out) return json({ error: err || "ai_error" }, 502);
    return json({ changes: (out.thay_doi || []).filter((c: any) => R.has(String(c.chuc_danh)) && A.has(String(c.khu_vuc)) && [0, 1, 2].includes(Number(c.muc))).map((c: any) => ({ role: String(c.chuc_danh), area: String(c.khu_vuc), lvl: Number(c.muc), why: s(c.ly_do, 120) })), note: s(out.ghi_chu, 400), sum: s(out.tom_tat, 200), model: used });
  }
  if (MG) {
    const it = (Array.isArray(b.items) ? b.items : []).slice(0, 900).map((x: any) => ({ k: s(x.k, 300), ten: s(x.name, 200), quy_cach: s(x.spec, 120), dvt: s(x.unit, 20), dg_vt: Number(x.uv) || 0, dg_nc: Number(x.un) || 0, dau_muc: s(x.dm, 120) }));
    if (it.length < 2) return json({ groups: [] });
    const r: any = { model, max_tokens: 32000, system: SYS_MG, messages: [{ role: "user", content: JSON.stringify({ loi_dan: s(b.guide, 4000), cong_tac: it }) }], output_config: { effort: "low", format: { type: "json_schema", schema: SCHEMA_MG } } };
    if (model !== "claude-haiku-5-5") { r.betas = ["server-side-fallback-2026-07-01"]; r.fallbacks = "default"; }
    let out: any = null, err = "", used = model, tin = 0, tout = 0;
    try {
      const msg: any = await new Anthropic({ apiKey: key, timeout: 140000, maxRetries: 1 }).beta.messages.stream(r).finalMessage();
      const u = msg.usage || {}; used = msg.model || model; tin = (u.input_tokens || 0) + (u.cache_read_input_tokens || 0) + (u.cache_creation_input_tokens || 0); tout = u.output_tokens || 0;
      out = JSON.parse((msg.content || []).filter((c: any) => c.type === "text").map((c: any) => c.text).join("").trim());
    } catch (e) {
      err = e instanceof Anthropic.AuthenticationError ? "sai_khoa" : e instanceof Anthropic.RateLimitError ? "het_luot" : e instanceof Anthropic.APIError && (e.status || 0) >= 500 ? "qua_tai" : "ai_error";
      console.error("ct_merge", err, String((e as Error)?.message || e).slice(0, 200));
    }
    try { await admin.from("ai_usage").insert({ user_id: who.user.id, provider: "claude", action: "ct_merge", model: used, in_tok: tin, out_tok: tout, ms: Date.now() - t0, ok: !err, err: err || null, project_id: s(b.pid, 60) || null }); } catch (_) { /* bỏ qua */ }
    if (err || !out) return json({ error: err || "ai_error" }, 502);
    const K = new Set(it.map((x: any) => x.k)), seen = new Set();
    return json({ groups: (out.groups || []).map((g: any) => ({ ks: (g.ks || []).map(String).filter((k: string) => K.has(k) && !seen.has(k) && (seen.add(k), true)), n: s(g.ten_chung, 160).trim(), u: s(g.dvt_chung, 20).trim(), why: s(g.ly_do, 160) })).filter((g: any) => g.ks.length > 1 && g.n && g.u), model: used });
  }
  const items = (Array.isArray(b.items) ? b.items : []).slice(0, 600).map((x: any) => ({ k: s(x.k, 300), ten: s(x.name, 200), quy_cach: s(x.spec, 120), dvt: s(x.unit, 20), hang_muc: s(x.hm, 160), nhom_boq: s(x.g1, 120), dau_muc_hien_tai: s(x.dm, 120) }));
  if (!items.length) return json({ moves: [] });
  const dms = (Array.isArray(b.dms) ? b.dms : []).slice(0, 120).map((x: any) => s(x, 120));
  const rules = (Array.isArray(b.rules) ? b.rules : []).slice(0, 400).map((x: any) => ({ cong_tac: s(x.name, 200), dau_muc: s(x.dm, 120) }));
  const content = JSON.stringify({ dau_muc: dms, quy_tac: rules, loi_dan: s(b.guide, 4000), cong_tac: items });
  const r: any = { model, max_tokens: 32000, system: SYS, messages: [{ role: "user", content }], output_config: { effort: "low", format: { type: "json_schema", schema: SCHEMA } } };
  if (model !== "claude-haiku-5-5") { r.betas = ["server-side-fallback-2026-07-01"]; r.fallbacks = "default"; }
  let out: any = null, err = "", used = model, tin = 0, tout = 0;
  try {
    const msg: any = await new Anthropic({ apiKey: key, timeout: 140000, maxRetries: 1 }).beta.messages.stream(r).finalMessage();
    const u = msg.usage || {}; used = msg.model || model; tin = (u.input_tokens || 0) + (u.cache_read_input_tokens || 0) + (u.cache_creation_input_tokens || 0); tout = u.output_tokens || 0;
    const text = (msg.content || []).filter((c: any) => c.type === "text").map((c: any) => c.text).join("").trim();
    out = JSON.parse(text);
  } catch (e) {
    err = e instanceof Anthropic.AuthenticationError ? "sai_khoa" : e instanceof Anthropic.RateLimitError ? "het_luot" : e instanceof Anthropic.APIError && (e.status || 0) >= 500 ? "qua_tai" : "ai_error";
    console.error("dm_group", err, String((e as Error)?.message || e).slice(0, 200));
  }
  try { await admin.from("ai_usage").insert({ user_id: who.user.id, provider: "claude", action: "dm_group", model: used, in_tok: tin, out_tok: tout, ms: Date.now() - t0, ok: !err, err: err || null, project_id: s(b.pid, 60) || null }); } catch (_) { /* bỏ qua */ }
  if (err || !out) return json({ error: err || "ai_error" }, 502);
  const K = new Map(items.map((x: any) => [x.k, x.dau_muc_hien_tai]));
  return json({ moves: (out.moves || []).filter((x: any) => x && K.has(String(x.k)) && String(x.dm || "").trim() && String(x.dm).trim() !== K.get(String(x.k))).map((x: any) => ({ k: String(x.k), dm: String(x.dm).trim().slice(0, 120), why: String(x.ly_do || "").slice(0, 120) })), model: used });
});
