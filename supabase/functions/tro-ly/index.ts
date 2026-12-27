import { chanAgent } from "../_shared/agent.ts";
// Supabase Edge Function: tro-ly – cổng MCP CHỈ ĐỌC để trợ lý (Claude Code) tra dữ liệu web Nam Giang E&C.
// Đăng nhập bằng Supabase OAuth (người dùng bấm đồng ý ở /oauth/consent). Deploy với verify_jwt = false: tự kiểm token ở đây.
// Ghi bị chặn ở cơ sở dữ liệu (migration 20261224_tro_ly_cong_noi_chi_doc), không trông vào việc cổng không có công cụ ghi.
import { McpServer, createMcpHandler } from "npm:@modelcontextprotocol/server@^2.0.0";
import { pipeline } from "npm:@supabase/middleware@1";
import { withOAuthProtectedResource, withSupabase } from "npm:@supabase/server@1";
import { z } from "npm:zod@^4.3.6";
import * as C from "./cong-cu.ts";

const trang = z.number().int().min(1).optional().describe("Trang kết quả, mặc định 1");
const CONG_CU: [keyof typeof C, string, Record<string, z.ZodType>][] = [
  ["danh_sach_du_an", "Danh sách dự án đang có: mã, tên, chủ đầu tư, giá trị hợp đồng.", {}],
  ["tra_boq", "BOQ hợp đồng của một dự án. Không nêu hạng mục hay từ khoá thì trả tổng theo hạng mục.", { du_an: z.string().describe("Mã hoặc tên dự án"), hang_muc: z.string().optional(), tu_khoa: z.string().optional(), trang }],
  ["don_gia_goc", "Đơn giá gốc (giá vốn) toàn công ty theo mã hoặc từ khoá. gia = null là chưa có giá.", { tu_khoa: z.string().optional(), ma: z.string().optional(), trang }],
  ["goi_thau", "Các gói đang đấu thầu: trạng thái, hạn nộp, phần trăm lãi, số dòng đã và chưa có giá. Nêu ma thì kèm danh sách dòng chưa có giá.", { ma: z.string().optional().describe("Mã hoặc tên gói, để xem hạng mục") }],
  ["phieu_vat_tu", "Phiếu vật tư / thanh toán và bước đang chờ. Trạng thái: draft, pending, returned, approved, cancelled.", { du_an: z.string().optional(), trang_thai: z.enum(["draft", "pending", "returned", "approved", "cancelled"]).optional(), trang }],
  ["tien_do", "Tiến độ kế hoạch của một dự án tính đến một ngày: đang làm gì, sắp bắt đầu gì.", { du_an: z.string(), ngay: z.string().optional().describe("dd/mm/yyyy, mặc định hôm nay") }],
  ["ho_so", "Tìm tệp hồ sơ theo dự án, tên hoặc tóm tắt. Chỉ tệp có da_doc_chu mới đọc được nội dung.", { du_an: z.string().optional(), tu_khoa: z.string().optional(), trang }],
  ["doc_ho_so", "Đọc nội dung chữ của một hồ sơ theo file_id (lấy từ ho_so).", { file_id: z.string(), trang }],
  ["tim_bai", "Tìm bài trong kho kiến thức xây dựng (thi công, bóc khối lượng, đấu thầu, biện pháp, đọc bản vẽ, phần mềm). Gõ có dấu hay không dấu đều được.", { tu_khoa: z.string(), trang }],
  ["doc_bai", "Đọc một bài trong kho kiến thức theo duong_dan (lấy từ tim_bai).", { duong_dan: z.string(), trang }],
];

Deno.serve(pipeline([withOAuthProtectedResource(), withSupabase({ auth: "user" })], async (req: Request, { supabase }: { supabase: unknown }) => {
  if (await chanAgent(req, "GET")) return new Response("forbidden", { status: 403 });
  return createMcpHandler(() => {
    const server = new McpServer({ name: "tro-ly-nam-giang", version: "0.2.0" });
    for (const [ten, moTa, vao] of CONG_CU) {
      server.registerTool(ten, { description: moTa, inputSchema: z.object(vao), annotations: { readOnlyHint: true } }, async (a: unknown) => {
        try {
          const d = await (C[ten] as (db: unknown, a: unknown) => Promise<unknown>)(supabase, a);
          return { content: [{ type: "text" as const, text: JSON.stringify(d) }] };
        } catch (e) {
          return { isError: true, content: [{ type: "text" as const, text: (e as Error).message }] };
        }
      });
    }
    return server;
  }).fetch(req);
}));
