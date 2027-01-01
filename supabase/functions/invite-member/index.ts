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

  const url = Deno.env.get("SUPABASE_URL");
  const anon = Deno.env.get("SUPABASE_ANON_KEY");
  const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !anon || !service) return json({ error: "Configuração do servidor incompleta." }, 500);

  const token = (req.headers.get("Authorization") || "").replace(/^Bearer\\s+/i, "");
  if (!token) return json({ error: "É necessário iniciar sessão." }, 401);
  const userClient = createClient(url, anon, { auth: { persistSession: false } });
  const { data: authData, error: authError } = await userClient.auth.getUser(token);
  if (authError || !authData.user) return json({ error: "Sessão inválida." }, 401);

  let body: { org_id?: string; email?: string; full_name?: string; role?: string; password?: string };
  try { body = await req.json(); } catch { return json({ error: "Pedido inválido." }, 400); }
  const email = String(body.email || "").trim().toLowerCase();
  const role = String(body.role || "");
  const fullName = String(body.full_name || "").trim();
  const password = String(body.password || "");
  if (!body.org_id || !/^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$/.test(email)) return json({ error: "Organização e email válido são obrigatórios." }, 400);
  if (fullName.length < 2 || fullName.length > 120) return json({ error: "Indica o nome completo do colaborador." }, 400);
  if (password.length < 10 || password.length > 128 || !/[A-Za-z]/.test(password) || !/[0-9]/.test(password)) return json({ error: "A senha deve ter pelo menos 10 caracteres e incluir letras e números." }, 400);

  const allowed = ["manager", "finance", "reader", "technician", "customer_service", "cashier", "admin"];
  if (!allowed.includes(role)) return json({ error: "Perfil de acesso inválido." }, 400);

  const admin = createClient(url, service, { auth: { persistSession: false } });
  const { data: membership, error: membershipError } = await admin
    .from("organization_members").select("role").eq("org_id", body.org_id).eq("user_id", authData.user.id).maybeSingle();
  if (membershipError) return json({ error: "Não foi possível validar as permissões da organização." }, 500);
  if (!membership || !["owner", "admin"].includes(membership.role)) return json({ error: "Apenas proprietário e administrador podem criar colaboradores." }, 403);
  if (role === "admin" && membership.role !== "owner") return json({ error: "Só o proprietário pode criar administradores." }, 403);

  let targetUser: any = null;
  let createdNew = false;
  const { data: created, error: createError } = await admin.auth.admin.createUser({
    email, password, email_confirm: true, user_metadata: { full_name: fullName, account_type: "staff" },
  });

  if (!createError && created.user) {
    targetUser = created.user;
    createdNew = true;
  } else if (/already|registered|exists/i.test(createError?.message || "")) {
    // Reuse an existing login only when it is not a customer portal identity.
    // This repairs old invitation flows where the user account existed but the
    // invitation never created an organization membership.
    for (let page = 1; page <= 20 && !targetUser; page++) {
      const { data, error } = await admin.auth.admin.listUsers({ page, perPage: 100 });
      if (error) return json({ error: "Não foi possível localizar a conta existente." }, 500);
      targetUser = data.users.find((u) => (u.email || "").toLowerCase() === email) || null;
      if (!data.users.length || data.users.length < 100) break;
    }
    if (!targetUser) return json({ error: "A conta já existe, mas não foi possível localizá-la. Usa a recuperação de senha." }, 409);

    const { data: customerLink, error: customerError } = await admin
      .from("customers").select("id").eq("user_id", targetUser.id).limit(1).maybeSingle();
    if (customerError) return json({ error: "Não foi possível validar o tipo de conta existente." }, 500);
    if (customerLink) return json({ error: "Este email já está associado a uma conta de consumidor. Para manter clientes e colaboradores separados, usa outro email para o colaborador." }, 409);

    const { data: existingMember, error: existingMemberError } = await admin
      .from("organization_members").select("id").eq("org_id", body.org_id).eq("user_id", targetUser.id).maybeSingle();
    if (existingMemberError) return json({ error: "Não foi possível verificar a equipa da organização." }, 500);
    if (existingMember) return json({ error: "Esta conta já pertence à equipa da organização." }, 409);
  } else {
    return json({ error: createError?.message || "Não foi possível criar a conta." }, 400);
  }

  const { error: profileError } = await admin.from("profiles").upsert(
    { id: targetUser.id, full_name: fullName, email }, { onConflict: "id" },
  );
  if (profileError) {
    if (createdNew) await admin.auth.admin.deleteUser(targetUser.id);
    return json({ error: "Não foi possível criar o perfil do colaborador: " + profileError.message }, 500);
  }

  const { error: insertError } = await admin.from("organization_members").insert({
    org_id: body.org_id, user_id: targetUser.id, role,
  });
  if (insertError) {
    if (createdNew) await admin.auth.admin.deleteUser(targetUser.id);
    return json({ error: "Não foi possível associar o colaborador à organização: " + insertError.message }, 500);
  }

  if (!createdNew) {
    const { error: updateError } = await admin.auth.admin.updateUserById(targetUser.id, {
      password, email_confirm: true, user_metadata: { ...targetUser.user_metadata, full_name: fullName, account_type: "staff" },
    });
    if (updateError) {
      await admin.from("organization_members").delete().eq("org_id", body.org_id).eq("user_id", targetUser.id);
      return json({ error: "A conta foi localizada, mas não foi possível definir a senha inicial: " + updateError.message }, 500);
    }
  }

  await admin.from("audit_log").insert({
    org_id: body.org_id, actor_id: authData.user.id, action: "organization.member_created",
    entity_table: "organization_members", entity_id: targetUser.id, details: { email, role, reused_existing_account: !createdNew },
  });
  return json({ success: true, user_id: targetUser.id, email, role, reused_existing_account: !createdNew });
});
