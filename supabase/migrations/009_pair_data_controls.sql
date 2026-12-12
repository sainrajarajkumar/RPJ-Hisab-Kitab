-- RPJ Hisab Kitab: pair-only chat clearing and two-member approval for full pair deletion.
-- Existing third-member records and unrelated pairs are never touched.

create table if not exists public.pair_data_clear_requests (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  requested_by uuid not null references public.profiles(id),
  approved_by uuid references public.profiles(id),
  status text not null default 'pending' check (status in ('pending','approved')),
  created_at timestamptz not null default now(),
  completed_at timestamptz
);

create unique index if not exists pair_data_clear_one_pending
  on public.pair_data_clear_requests(conversation_id) where status = 'pending';

alter table public.pair_data_clear_requests enable row level security;
drop policy if exists "pair members can view clear requests" on public.pair_data_clear_requests;
create policy "pair members can view clear requests"
  on public.pair_data_clear_requests for select to authenticated
  using (exists (
    select 1 from public.conversation_members cm
    where cm.conversation_id = pair_data_clear_requests.conversation_id
      and cm.user_id = auth.uid()
  ));

create or replace function public.clear_pair_chat_history(p_conversation_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null or not exists (
    select 1 from public.conversation_members
    where conversation_id = p_conversation_id and user_id = auth.uid()
  ) then
    raise exception 'You are not a member of this private chat';
  end if;
  if (select count(*) from public.conversation_members where conversation_id = p_conversation_id) <> 2 then
    raise exception 'This action is available only for a two-member private chat';
  end if;

  -- Messages disappear for both participants; financial ledger rows remain intact.
  delete from public.messages where conversation_id = p_conversation_id;
end;
$$;

create or replace function public.request_pair_data_clear(p_conversation_id uuid)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_request_id uuid;
  v_other uuid;
begin
  if auth.uid() is null or not exists (
    select 1 from public.conversation_members
    where conversation_id = p_conversation_id and user_id = auth.uid()
  ) then
    raise exception 'You are not a member of this private chat';
  end if;
  if (select count(*) from public.conversation_members where conversation_id = p_conversation_id) <> 2 then
    raise exception 'This action is available only for a two-member private chat';
  end if;

  select user_id into v_other
  from public.conversation_members
  where conversation_id = p_conversation_id and user_id <> auth.uid()
  limit 1;

  select id into v_request_id
  from public.pair_data_clear_requests
  where conversation_id = p_conversation_id and status = 'pending'
  for update;

  if v_request_id is not null then
    raise exception 'A deletion request is already waiting for the other member';
  end if;

  insert into public.pair_data_clear_requests(conversation_id, requested_by)
  values (p_conversation_id, auth.uid())
  returning id into v_request_id;

  insert into public.notifications(user_id, category, title, body, related_id)
  values (v_other, 'chat', 'Pair data deletion approval needed',
    'The other member requested deletion of this pair’s transactions, repayments and chat. Open the private chat to review and approve or decline.', v_request_id);

  return v_request_id;
end;
$$;

create or replace function public.approve_pair_data_clear(p_request_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_request public.pair_data_clear_requests%rowtype;
  v_a uuid;
  v_b uuid;
begin
  if auth.uid() is null then
    raise exception 'Sign in is required';
  end if;

  select * into v_request
  from public.pair_data_clear_requests
  where id = p_request_id
  for update;

  if not found or v_request.status <> 'pending' then
    raise exception 'This deletion request is no longer pending';
  end if;
  if v_request.requested_by = auth.uid() then
    raise exception 'The other member must approve this request';
  end if;

  if not exists (
    select 1 from public.conversation_members
    where conversation_id = v_request.conversation_id and user_id = auth.uid()
  ) then
    raise exception 'Only the other member of this private pair can approve';
  end if;

  select min(user_id::text)::uuid, max(user_id::text)::uuid
    into v_a, v_b
  from public.conversation_members
  where conversation_id = v_request.conversation_id;
  if v_a is null or v_b is null or v_a = v_b
     or (select count(*) from public.conversation_members where conversation_id = v_request.conversation_id) <> 2 then
    raise exception 'Invalid private pair';
  end if;

  -- Delete only records belonging to the two members in this conversation.
  delete from public.notifications n
  where n.related_id in (
    select t.id from public.transactions t
    where (t.from_user = v_a and t.to_user = v_b)
       or (t.from_user = v_b and t.to_user = v_a)
  );

  delete from public.transaction_audit_logs al
  where al.transaction_id in (
    select t.id from public.transactions t
    where (t.from_user = v_a and t.to_user = v_b)
       or (t.from_user = v_b and t.to_user = v_a)
  );

  delete from public.settlements s
  where s.transaction_id in (
    select t.id from public.transactions t
    where (t.from_user = v_a and t.to_user = v_b)
       or (t.from_user = v_b and t.to_user = v_a)
  );

  delete from public.transactions t
  where (t.from_user = v_a and t.to_user = v_b)
     or (t.from_user = v_b and t.to_user = v_a);

  delete from public.messages where conversation_id = v_request.conversation_id;

  update public.pair_data_clear_requests
  set status = 'approved', approved_by = auth.uid(), completed_at = now()
  where id = p_request_id;
end;
$$;

revoke all on function public.clear_pair_chat_history(uuid) from public;
revoke all on function public.request_pair_data_clear(uuid) from public;
revoke all on function public.approve_pair_data_clear(uuid) from public;
grant execute on function public.clear_pair_chat_history(uuid) to authenticated;
grant execute on function public.request_pair_data_clear(uuid) to authenticated;
grant execute on function public.approve_pair_data_clear(uuid) to authenticated;
