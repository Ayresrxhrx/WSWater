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
  if (req.method !== "POST") return json({ error: "Método não permitido." }, 405);
  const url = Deno.env.get("SUPABASE_URL"), anon = Deno.env.get("SUPABASE_ANON_KEY"), service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !anon || !service) return json({ error: "Configuração do servidor incompleta." }, 500);
  const token = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "");
  if (!token) return json({ error: "É necessário iniciar sessão." }, 401);
  const userClient = createClient(url, anon, { auth: { persistSession: false } });
  const { data: authData, error: authError } = await userClient.auth.getUser(token);
  if (authError || !authData.user) return json({ error: "Sessão inválida." }, 401);
  let body: { org_id?: string; email?: string; full_name?: string; role?: string; password?: string };
  try { body = await req.json(); } catch { return json({ error: "Pedido inválido." }, 400); }
  const email = String(body.email || "").trim().toLowerCase(), role = String(body.role || "");
  const fullName = String(body.full_name || "").trim(), password = String(body.password || "");
  if (!body.org_id || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) return json({ error: "Organização e email válido são obrigatórios." }, 400);
  if (fullName.length < 2 || fullName.length > 120) return json({ error: "Indica o nome completo do colaborador." }, 400);
  if (password.length < 10 || password.length > 128 || !/[A-Za-z]/.test(password) || !/[0-9]/.test(password)) return json({ error: "A senha deve ter pelo menos 10 caracteres e incluir letras e números." }, 400);
  const allowed = ["manager", "finance", "reader", "technician", "customer_service", "cashier", "admin"];
  if (!allowed.includes(role)) return json({ error: "Perfil de acesso inválido." }, 400);
  const admin = createClient(url, service, { auth: { persistSession: false } });
  const { data: membership, error: membershipError } = await admin.from("organization_members").select("role").eq("org_id", body.org_id).eq("user_id", authData.user.id).maybeSingle();
  if (membershipError) return json({ error: "Não foi possível validar as permissões da organização." }, 500);
  if (!membership || !["owner", "admin"].includes(membership.role)) return json({ error: "Apenas proprietário e administrador podem criar colaboradores." }, 403);
  if (role === "admin" && membership.role !== "owner") return json({ error: "Só o proprietário pode criar administradores." }, 403);
  const { data: created, error: createError } = await admin.auth.admin.createUser({
    email, password, email_confirm: true, user_metadata: { full_name: fullName, account_type: "staff" },
  });
  if (createError || !created.user) {
    const message = createError?.message || "Não foi possível criar a conta.";
    return json({ error: /already|registered|exists/i.test(message) ? "Este email já tem uma conta. O colaborador deve usar a recuperação de senha ou pedir associação da conta existente." : message }, 400);
  }
  const { error: profileError } = await admin.from("profiles").upsert({ id: created.user.id, full_name: fullName, email }, { onConflict: "id" });
  if (profileError) {
    await admin.auth.admin.deleteUser(created.user.id);
    return json({ error: "Não foi possível criar o perfil do colaborador: " + profileError.message }, 500);
  }
  const { error: insertError } = await admin.from("organization_members").insert({ org_id: body.org_id, user_id: created.user.id, role });
  if (insertError) {
    await admin.auth.admin.deleteUser(created.user.id);
    return json({ error: "Não foi possível associar o colaborador à organização: " + insertError.message }, 500);
  }
  await admin.from("audit_log").insert({ org_id: body.org_id, actor_id: authData.user.id, action: "organization.member_created", entity_table: "organization_members", entity_id: created.user.id, details: { email, role } });
  return json({ success: true, user_id: created.user.id, email, role });
});
