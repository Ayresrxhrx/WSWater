const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, "Content-Type": "application/json" } });

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const smsKey = Deno.env.get("INTERWEB_SMS_API_KEY");
  const mode = (Deno.env.get("INTERWEB_SMS_MODE") || "sandbox").toLowerCase();

  if (!supabaseUrl || !anonKey || !serviceKey) return json({ error: "Supabase server environment is incomplete." }, 500);
  if (!smsKey) return json({ error: "INTERWEB_SMS_API_KEY is not configured. SMS remains queued." }, 503);
  if (!["sandbox", "production"].includes(mode)) return json({ error: "INTERWEB_SMS_MODE must be sandbox or production." }, 400);

  const auth = req.headers.get("Authorization") || "";
  const token = auth.replace(/^Bearer\s+/i, "");
  if (!token) return json({ error: "Authentication required." }, 401);

  const userResponse = await fetch(supabaseUrl + "/auth/v1/user", {
    headers: { apikey: anonKey, Authorization: "Bearer " + token },
  });
  if (!userResponse.ok) return json({ error: "Invalid user session." }, 401);
  const user = await userResponse.json();

  let body: { org_id?: string };
  try { body = await req.json(); } catch { return json({ error: "Invalid JSON body." }, 400); }
  if (!body.org_id) return json({ error: "org_id is required." }, 400);

  const restHeaders = { apikey: serviceKey, Authorization: "Bearer " + serviceKey };
  const membershipUrl = new URL(supabaseUrl + "/rest/v1/organization_members");
  membershipUrl.searchParams.set("select", "role");
  membershipUrl.searchParams.set("org_id", "eq." + body.org_id);
  membershipUrl.searchParams.set("user_id", "eq." + user.id);
  const membershipResponse = await fetch(membershipUrl, { headers: restHeaders });
  if (!membershipResponse.ok) return json({ error: "Could not verify organization membership." }, 500);
  const memberships = await membershipResponse.json();
  const role = memberships?.[0]?.role;
  if (!["owner", "admin", "manager", "reader", "finance", "cashier"].includes(role)) {
    return json({ error: "Not allowed to dispatch SMS for this organization." }, 403);
  }

  const queueUrl = new URL(supabaseUrl + "/rest/v1/notifications");
  queueUrl.searchParams.set("select", "id,phone_number,body");
  queueUrl.searchParams.set("org_id", "eq." + body.org_id);
  queueUrl.searchParams.set("channel", "eq.sms");
  queueUrl.searchParams.set("status", "eq.queued");
  queueUrl.searchParams.set("order", "created_at.asc");
  queueUrl.searchParams.set("limit", "20");
  const queueResponse = await fetch(queueUrl, { headers: restHeaders });
  if (!queueResponse.ok) return json({ error: "Could not load SMS queue." }, 500);
  const queue = await queueResponse.json();

  let sent = 0, queued = 0, failed = 0, simulated = 0;
  for (const item of queue) {
    if (!item.phone_number) {
      failed++;
      await updateNotification(supabaseUrl, restHeaders, item.id, { status: "failed", error_message: "Customer has no phone number." });
      continue;
    }
    try {
      const response = await fetch("https://api.interweb.co.mz/v1/sms/messages", {
        method: "POST",
        headers: {
          Authorization: "Bearer " + smsKey,
          "Content-Type": "application/json",
          "Idempotency-Key": item.id,
          "X-API-Mode": mode,
        },
        body: JSON.stringify({ number: item.phone_number, text: item.body }),
      });
      const result = await response.json().catch(() => ({}));
      const providerStatus = String(result?.data?.status || "").toLowerCase();
      const providerId = result?.data?.id || result?.data?.message_id || result?.data?.messageId || null;

      if (!response.ok || providerStatus === "failed" || providerStatus === "cancelled") {
        failed++;
        await updateNotification(supabaseUrl, restHeaders, item.id, {
          status: "failed", provider_reference: providerId, error_message: result?.message || result?.error || "SMS provider rejected the request.",
        });
      } else if (providerStatus === "simulated") {
        simulated++;
        await updateNotification(supabaseUrl, restHeaders, item.id, {
          status: "simulated", provider_reference: providerId, error_message: "Sandbox simulation: no SMS was delivered.",
        });
      } else if (providerStatus === "sent") {
        sent++;
        await updateNotification(supabaseUrl, restHeaders, item.id, {
          status: "sent", provider_reference: providerId, error_message: null, sent_at: new Date().toISOString(),
        });
      } else {
        queued++;
        await updateNotification(supabaseUrl, restHeaders, item.id, {
          status: "queued", provider_reference: providerId, error_message: null,
        });
      }
    } catch (error) {
      failed++;
      await updateNotification(supabaseUrl, restHeaders, item.id, {
        status: "failed", error_message: error instanceof Error ? error.message : "SMS request failed.",
      });
    }
  }

  return json({ processed: queue.length, sent, queued, failed, simulated, mode });
});

async function updateNotification(base: string, headers: Record<string, string>, id: string, patch: Record<string, unknown>) {
  await fetch(base + "/rest/v1/notifications?id=eq." + encodeURIComponent(id), {
    method: "PATCH",
    headers: { ...headers, "Content-Type": "application/json", Prefer: "return=minimal" },
    body: JSON.stringify(patch),
  });
}