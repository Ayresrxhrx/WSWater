import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

type OutboxMessage = {
  id: string;
  org_id: string;
  channel: "sms" | "email";
  recipient: string;
  subject: string | null;
  body: string;
  attempt_count: number;
};

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json", "Cache-Control": "no-store" },
  });

const env = (key: string) => Deno.env.get(key)?.trim() ?? "";

async function sendMessage(message: OutboxMessage): Promise<{ ok: boolean; reference?: string; error?: string }> {
  const isSms = message.channel === "sms";
  const endpoint = env(isSms ? "SMS_GATEWAY_URL" : "EMAIL_GATEWAY_URL");
  const token = env(isSms ? "SMS_GATEWAY_TOKEN" : "EMAIL_GATEWAY_TOKEN");
  const sender = env(isSms ? "SMS_SENDER_ID" : "MAIL_FROM");

  if (!endpoint || !token || !sender) {
    return {
      ok: false,
      error: message.channel.toUpperCase() + " não configurado. Define URL, token e remetente nos secrets da Edge Function.",
    };
  }

  let url: URL;
  try {
    url = new URL(endpoint);
  } catch {
    return { ok: false, error: "URL do fornecedor inválida." };
  }
  if (url.protocol !== "https:") {
    return { ok: false, error: "O endpoint do fornecedor tem de usar HTTPS." };
  }

  const payload = isSms
    ? { from: sender, to: message.recipient, text: message.body, reference: message.id }
    : {
        from: sender,
        to: message.recipient,
        subject: message.subject || "Mensagem AquaGest",
        text: message.body,
        reference: message.id,
      };

  try {
    const response = await fetch(url, {
      method: "POST",
      headers: {
        "Authorization": "Bearer " + token,
        "Content-Type": "application/json",
        "Idempotency-Key": message.id,
      },
      body: JSON.stringify(payload),
      signal: AbortSignal.timeout(15000),
    });
    const responseText = (await response.text()).slice(0, 1500);
    if (!response.ok) {
      return { ok: false, error: "Fornecedor respondeu HTTP " + response.status + ": " + responseText };
    }

    let reference: string | undefined;
    try {
      const parsed = JSON.parse(responseText);
      reference = parsed.id ?? parsed.message_id ?? parsed.reference;
    } catch {
      // A successful non-JSON response is accepted; no provider reference is available.
    }
    return { ok: true, reference };
  } catch (error) {
    return { ok: false, error: error instanceof Error ? error.message : "Erro de ligação ao fornecedor." };
  }
}

Deno.serve(async (request: Request) => {
  if (request.method === "OPTIONS") {
    return new Response("ok", {
      headers: {
        "Access-Control-Allow-Origin": "*",
        "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-dispatch-secret",
        "Access-Control-Allow-Methods": "POST, OPTIONS",
      },
    });
  }

  if (request.method !== "POST") return json({ error: "Method not allowed" }, 405);

  const dispatchSecret = env("COMMUNICATION_DISPATCH_SECRET");
  if (!dispatchSecret || request.headers.get("x-dispatch-secret") !== dispatchSecret) {
    return json({ error: "Unauthorized" }, 401);
  }

  const supabaseUrl = env("SUPABASE_URL");
  const serviceRoleKey = env("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceRoleKey) {
    return json({ error: "Supabase service environment is not configured." }, 500);
  }

  let batchSize = 20;
  try {
    const body = await request.json().catch(() => ({}));
    const requested = Number(body?.batch_size);
    if (Number.isFinite(requested)) batchSize = Math.max(1, Math.min(100, Math.floor(requested)));
  } catch {
    // Use the safe default batch size.
  }

  const client = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { data, error } = await client.rpc("claim_communication_outbox", {
    p_batch_size: batchSize,
  });
  if (error) return json({ error: "Unable to claim communication queue.", detail: error.message }, 500);

  const messages = (data ?? []) as OutboxMessage[];
  const outcomes: Array<{ id: string; channel: string; status: string; error?: string }> = [];

  for (const message of messages) {
    const result = await sendMessage(message);
    const { error: completeError } = await client.rpc("complete_communication_outbox", {
      p_message_id: message.id,
      p_success: result.ok,
      p_provider_reference: result.reference ?? null,
      p_error: result.error ?? null,
    });

    outcomes.push({
      id: message.id,
      channel: message.channel,
      status: completeError ? "acknowledgement_failed" : result.ok ? "sent" : "retry_queued_or_failed",
      ...(completeError ? { error: completeError.message } : result.error ? { error: result.error } : {}),
    });
  }

  return json({
    processed: outcomes.length,
    outcomes,
    message: messages.length
      ? "A fila foi processada. Mensagens sem fornecedor configurado permanecem sujeitas à política de retry."
      : "Não existem mensagens pendentes.",
  });
});
