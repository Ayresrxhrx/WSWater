-- Retire the legacy payment RPC. The cashier terminal now uses the receipt-aware
-- atomic RPC; payment-plan installments keep their dedicated private-backed RPC.
revoke all on function public.record_payment(uuid,uuid,numeric,text,text) from public,anon,authenticated;
