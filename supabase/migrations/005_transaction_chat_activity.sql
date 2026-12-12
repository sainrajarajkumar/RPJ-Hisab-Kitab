-- RPJ Hisab Kitab: automatically mirror transaction creation and edits into the
-- exact private pair conversation. Existing balances and transaction rows are untouched.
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
  v_action text;
begin
  if TG_OP = 'DELETE' then
    v_from := OLD.from_user;
    v_to := OLD.to_user;
    v_actor := auth.uid();
    v_action := 'deleted';
    v_amount := to_char(OLD.amount_paisa::numeric / 100, 'FM999999999990.00');
    v_body := 'Transaction deleted · PKR ' || v_amount ||
      ' · ' || coalesce(nullif(OLD.description, ''), 'No description');
  elsif TG_OP = 'INSERT' then
    v_from := NEW.from_user;
    v_to := NEW.to_user;
    v_actor := NEW.created_by;
    v_action := 'added';
    v_amount := to_char(NEW.amount_paisa::numeric / 100, 'FM999999999990.00');
    v_body := 'New transaction added · PKR ' || v_amount ||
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
    v_from := NEW.from_user;
    v_to := NEW.to_user;
    v_actor := auth.uid();
    if v_actor is null then v_actor := NEW.created_by; end if;
    v_action := 'edited';
    v_amount := to_char(NEW.amount_paisa::numeric / 100, 'FM999999999990.00');
    v_body := 'Transaction edited · PKR ' || v_amount ||
      ' · ' || NEW.payment_method || ' · ' ||
      coalesce(nullif(NEW.description, ''), 'No description') ||
      ' · Date: ' || to_char(NEW.happened_at at time zone 'Asia/Karachi', 'DD Mon YYYY HH12:MI AM');
  end if;

  if v_actor is null then
    raise exception 'Transaction activity has no actor';
  end if;

  select c.id into v_conversation
  from public.conversations c
  where (select count(*) from public.conversation_members cm where cm.conversation_id = c.id) = 2
    and exists (select 1 from public.conversation_members cm where cm.conversation_id = c.id and cm.user_id = v_from)
    and exists (select 1 from public.conversation_members cm where cm.conversation_id = c.id and cm.user_id = v_to)
  limit 1;

  if v_conversation is null then
    insert into public.conversations(title) values ('Private pair chat') returning id into v_conversation;
    insert into public.conversation_members(conversation_id, user_id)
      values (v_conversation, v_from), (v_conversation, v_to);
  end if;

  insert into public.messages(conversation_id, sender_id, body)
  values (v_conversation, v_actor, v_body);

  return case when TG_OP = 'DELETE' then OLD else NEW end;
end;
$$;

drop trigger if exists rpj_transaction_chat_activity on public.transactions;
create trigger rpj_transaction_chat_activity
after insert or update of amount_paisa, description, happened_at, payment_method
on public.transactions
for each row execute function public.rpj_post_transaction_chat_activity();

-- Realtime is already enabled for messages by the initial schema.
