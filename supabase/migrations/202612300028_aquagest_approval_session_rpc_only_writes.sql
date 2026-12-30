-- Keep approval and session-event writes behind checked server RPCs.
revoke insert,update,delete on public.financial_approval_requests from authenticated;
grant select on public.financial_approval_requests to authenticated;
revoke insert,update,delete on public.user_session_events from authenticated;
grant select on public.user_session_events to authenticated;
