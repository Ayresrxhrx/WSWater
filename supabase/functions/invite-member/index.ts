import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "Method not allowed." }, 405);

  const url = Deno.env.get("SUPABASE_URL");
  const anon = Deno.env.get("SUPABASE_ANON_KEY");
  const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !anon || !service) return json({ error: "Server configuration incomplete." }, 500);

  const token = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "");
  if (!token) return json({ error: "Authentication required." }, 401);
  const userClient = createClient(url, anon, { auth: { persistSession: false } });
  const { data: authData, error: authError } = await userClient.auth.getUser(token);
  if (authError || !authData.user) return json({ error: "Invalid session." }, 401);

  let body: { org_id?: string; email?: string; full_name?: string; role?: string };
  try { body = await req.json(); } catch { return json({ error: "Invalid JSON." }, 400); }
  const email = String(body.email || "").trim().toLowerCase();
  const role = String(body.role || "");
  if (!body.org_id || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) return json({ error: "Organization and valid email are required." }, 400);
  const allowed = ["manager", "finance", "reader", "technician", "customer_service", "cashier", "admin"];
  if (!allowed.includes(role)) return json({ error: "Invalid staff role." }, 400);

  const admin = createClient(url, service, { auth: { persistSession: false } });
  const { data: membership, error: membershipError } = await admin.from("organization_members")
    .select("role").eq("org_id", body.org_id).eq("user_id", authData.user.id).maybeSingle();
  if (membershipError) return json({ error: "Could not verify organization membership." }, 500);
  if (!membership || !["owner", "admin"].includes(membership.role)) return json({ error: "Only owners and administrators can invite staff." }, 403);
  if (role === "admin" && membership.role !== "owner") return json({ error: "Only the owner can invite an administrator." }, 403);

  const { data: invited, error: inviteError } = await admin.auth.admin.inviteUserByEmail(email, {
    data: { full_name: String(body.full_name || "").trim() },
  });
  if (inviteError || !invited.user) return json({ error: inviteError?.message || "Invitation could not be created." }, 400);

  const { error: insertError } = await admin.from("organization_members").insert({
    org_id: body.org_id, user_id: invited.user.id, role,
  });
  if (insertError) return json({ error: "Invitation sent, but organization membership could not be saved: " + insertError.message }, 500);

  await admin.from("profiles").upsert({ id: invited.user.id, full_name: String(body.full_name || "").trim() }, { onConflict: "id" });
  await admin.from("audit_log").insert({
    org_id: body.org_id, actor_id: authData.user.id, action: "organization.member_invited",
    entity_table: "organization_members", entity_id: invited.user.id,
    details: { email, role },
  });
  return json({ success: true, invited_user_id: invited.user.id, email, role });
});