-- Apply this after 001 if the initial schema was already installed.
create or replace function public.create_settlement(
  p_transaction_id uuid,
  p_amount_paisa bigint,
  p_note text
) returns uuid
language plpgsql
security definer
set search_path=public
as $$
declare
  v_tx public.transactions%rowtype;
  v_paid bigint;
  v_id uuid;
begin
  select * into v_tx from public.transactions
  where id=p_transaction_id for update;

  if not found or auth.uid() not in(v_tx.from_user,v_tx.to_user) then
    raise exception 'Transaction unavailable';
  end if;
  if p_amount_paisa<=0 or length(coalesce(p_note,''))>300 then
    raise exception 'Invalid repayment';
  end if;

  select coalesce(sum(amount_paisa),0) into v_paid
  from public.settlements where transaction_id=p_transaction_id;

  if v_paid+p_amount_paisa>v_tx.amount_paisa then
    raise exception 'Repayment exceeds outstanding';
  end if;

  -- The original receiver (to_user) is the debtor in this ledger entry.
  insert into public.settlements(transaction_id,paid_by,amount_paisa,note)
  values(p_transaction_id,v_tx.to_user,p_amount_paisa,coalesce(p_note,''))
  returning id into v_id;

  insert into public.notifications(user_id,category,title,body,related_id)
  values(
    case when auth.uid()=v_tx.from_user then v_tx.to_user else v_tx.from_user end,
    'repayment','Repayment recorded',coalesce(p_note,''),p_transaction_id
  );
  return v_id;
end
$$;
