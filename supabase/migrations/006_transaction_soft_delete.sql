-- RPJ Hisab Kitab: creator-only soft deletion with audit retention and private pair activity.
-- No transaction or audit history is physically removed.

alter table public.transactions
  add column if not exists deleted_at timestamptz,
  add column if not exists deleted_by uuid references public.profiles(id);

do $$
declare c record;
begin
  for c in
    select conname from pg_constraint
    where conrelid = 'public.transaction_audit_logs'::regclass
      and contype = 'c'
      and pg_get_constraintdef(oid) ilike '%action%'
  loop
    execute format('alter table public.transaction_audit_logs drop constraint %I', c.conname);
  end loop;
end $$;

alter table public.transaction_audit_logs
  add constraint transaction_audit_logs_action_check
  check (action in ('created','edited','deleted'));

-- Prevent edits or repayments against an already deleted entry.
create or replace function public.edit_transaction(p_transaction_id uuid,p_amount_paisa bigint,p_description text)
returns void language plpgsql security definer set search_path=public as $$
declare v_old public.transactions%rowtype; v_new jsonb;
begin
  select * into v_old from public.transactions where id=p_transaction_id for update;
  if not found or v_old.deleted_at is not null then raise exception 'Transaction not found or deleted'; end if;
  if v_old.created_by<>auth.uid() then raise exception 'Only creator can edit'; end if;
  if p_amount_paisa<=0 or length(coalesce(p_description,''))>500 then raise exception 'Invalid edit'; end if;
  update public.transactions set amount_paisa=p_amount_paisa,description=coalesce(p_description,''),edited_at=now() where id=p_transaction_id;
  select to_jsonb(t) into v_new from public.transactions t where t.id=p_transaction_id;
  insert into public.transaction_audit_logs(transaction_id,actor_id,action,old_data,new_data)
  values(p_transaction_id,auth.uid(),'edited',to_jsonb(v_old),v_new);
  insert into public.notifications(user_id,category,title,body,related_id)
  values(case when auth.uid()=v_old.from_user then v_old.to_user else v_old.from_user end,'hisab','Hisab entry edited',coalesce(p_description,''),p_transaction_id);
end $$;

create or replace function public.create_settlement(p_transaction_id uuid,p_amount_paisa bigint,p_note text)
returns uuid language plpgsql security definer set search_path=public as $$
declare v_tx public.transactions%rowtype; v_paid bigint; v_id uuid;
begin
  select * into v_tx from public.transactions where id=p_transaction_id for update;
  if not found or v_tx.deleted_at is not null or auth.uid() not in(v_tx.from_user,v_tx.to_user) then raise exception 'Transaction unavailable'; end if;
  if p_amount_paisa<=0 or length(coalesce(p_note,''))>300 then raise exception 'Invalid repayment'; end if;
  select coalesce(sum(amount_paisa),0) into v_paid from public.settlements where transaction_id=p_transaction_id;
  if v_paid+p_amount_paisa>v_tx.amount_paisa then raise exception 'Repayment exceeds outstanding'; end if;
  insert into public.settlements(transaction_id,paid_by,amount_paisa,note)
  values(p_transaction_id,v_tx.to_user,p_amount_paisa,coalesce(p_note,'')) returning id into v_id;
  insert into public.notifications(user_id,category,title,body,related_id)
  values(case when auth.uid()=v_tx.from_user then v_tx.to_user else v_tx.from_user end,'repayment','Repayment recorded',coalesce(p_note,''),p_transaction_id);
  return v_id;
end $$;

create or replace function public.rpj_post_transaction_chat_activity()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_from uuid;
  v_to uuid;
  v_actor uuid;
  v_conversation uuid;
  v_body text;
  v_amount text;
begin
  v_from := NEW.from_user;
  v_to := NEW.to_user;

  if TG_OP = 'INSERT' then
    v_actor := NEW.created_by;
    v_amount := to_char(NEW.amount_paisa::numeric / 100, 'FM999999999990.00');
    v_body := 'New transaction added · PKR ' || v_amount ||
      ' · ' || NEW.payment_method || ' · ' ||
      coalesce(nullif(NEW.description, ''), 'No description') ||
      ' · Direction: ' || case when NEW.from_user = NEW.created_by then 'Given' else 'Received' end ||
      ' · Date: ' || to_char(NEW.happened_at at time zone 'Asia/Karachi', 'DD Mon YYYY HH12:MI AM');
  elsif OLD.deleted_at is null and NEW.deleted_at is not null then
    v_actor := NEW.deleted_by;
    v_amount := to_char(NEW.amount_paisa::numeric / 100, 'FM999999999990.00');
    v_body := 'Transaction deleted · PKR ' || v_amount ||
      ' · ' || NEW.payment_method || ' · ' ||
      coalesce(nullif(NEW.description, ''), 'No description') ||
      ' · Date: ' || to_char(NEW.happened_at at time zone 'Asia/Karachi', 'DD Mon YYYY HH12:MI AM');
  else
    if OLD.amount_paisa is not distinct from NEW.amount_paisa
       and OLD.description is not distinct from NEW.description
       and OLD.happened_at is not distinct from NEW.happened_at
       and OLD.payment_method is not distinct from NEW.payment_method then
      return NEW;
    end if;
    v_actor := auth.uid();
    if v_actor is null then v_actor := NEW.created_by; end if;
    v_amount := to_char(NEW.amount_paisa::numeric / 100, 'FM999999999990.00');
    v_body := 'Transaction edited · PKR ' || v_amount ||
      ' · ' || NEW.payment_method || ' · ' ||
      coalesce(nullif(NEW.description, ''), 'No description') ||
      ' · Date: ' || to_char(NEW.happened_at at time zone 'Asia/Karachi', 'DD Mon YYYY HH12:MI AM');
  end if;

  if v_actor is null or v_actor not in (v_from, v_to) then
    raise exception 'Transaction activity actor is not a member of this pair';
  end if;

  select c.id into v_conversation
  from public.conversations c
  where (select count(*) from public.conversation_members cm where cm.conversation_id = c.id) = 2
    and exists (select 1 from public.conversation_members cm where cm.conversation_id = c.id and cm.user_id = v_from)
    and exists (select 1 from public.conversation_members cm where cm.conversation_id = c.id and cm.user_id = v_to)
  limit 1;

  if v_conversation is null then
    insert into public.conversations(title) values ('Private pair chat')
    returning id into v_conversation;
    insert into public.conversation_members(conversation_id, user_id)
    values (v_conversation, v_from), (v_conversation, v_to);
  end if;

  insert into public.messages(conversation_id, sender_id, body)
  values (v_conversation, v_actor, v_body);

  return NEW;
end;
$$;

drop trigger if exists rpj_transaction_chat_activity on public.transactions;
create trigger rpj_transaction_chat_activity
after insert or update of amount_paisa, description, happened_at, payment_method, deleted_at
on public.transactions
for each row execute function public.rpj_post_transaction_chat_activity();

create or replace function public.delete_transaction(p_transaction_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tx public.transactions%rowtype;
begin
  if auth.uid() is null then raise exception 'Please sign in'; end if;

  select * into v_tx
  from public.transactions
  where id = p_transaction_id
  for update;

  if not found or v_tx.deleted_at is not null then
    raise exception 'Transaction not found or already deleted';
  end if;

  if v_tx.created_by <> auth.uid() then
    raise exception 'Only the transaction creator can delete it';
  end if;

  if exists (select 1 from public.settlements where transaction_id = p_transaction_id) then
    raise exception 'This transaction has repayments. It cannot be deleted until those are resolved.';
  end if;

  update public.transactions
  set deleted_at = now(), deleted_by = auth.uid()
  where id = p_transaction_id;

  insert into public.transaction_audit_logs
    (transaction_id, actor_id, action, old_data, new_data)
  values
    (p_transaction_id, auth.uid(), 'deleted', to_jsonb(v_tx),
     (select to_jsonb(t) from public.transactions t where t.id = p_transaction_id));

  insert into public.notifications(user_id, category, title, body, related_id)
  values (
    case when auth.uid() = v_tx.from_user then v_tx.to_user else v_tx.from_user end,
    'hisab',
    'Hisab entry deleted',
    'A transaction of PKR ' || to_char(v_tx.amount_paisa::numeric / 100, 'FM999999999990.00') ||
      ' was deleted by its creator.',
    p_transaction_id
  );
end;
$$;

revoke all on function public.delete_transaction(uuid) from public;
grant execute on function public.delete_transaction(uuid) to authenticated;
