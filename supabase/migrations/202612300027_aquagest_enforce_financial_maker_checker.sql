-- Enforce maker/checker: invoice adjustments must be applied only from the approval RPC.
revoke all on function private.apply_invoice_adjustment(uuid,text,numeric,text) from public,anon,authenticated;
