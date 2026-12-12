-- RPJ Hisab Kitab: only the person who sends money may record the entry.
-- This migration changes RPC permissions only; it does not modify existing ledger records.

create or replace function public.create_transaction(
 p_to_user uuid,
 p_from_user uuid,
 p_amount_paisa bigint,
 p_description text,
 p_payment_method text,
 p_happened_at timestamptz
) returns uuid
language plpgsql
security definer
set search_path=public
as $func$
declare
 v_id uuid;
begin
 if auth.uid() is null or auth.uid()<>p_from_user then
  raise exception 'Only the person giving the money can add this transaction';
 end if;
 if p_to_user=auth.uid() or p_amount_paisa is null or p_amount_paisa<=0 then
  raise exception 'Invalid transaction';
 end if;
 if not exists(select 1 from public.profiles where id=p_to_user and is_active)
    or not exists(select 1 from public.profiles where id=p_from_user and is_active) then
  raise exception 'Member unavailable';
 end if;
 if p_payment_method not in('Cash','JazzCash','EasyPaisa','Bank Transfer','Other') then
  raise exception 'Invalid payment method';
 end if;

 insert into public.transactions(from_user,to_user,created_by,amount_paisa,description,payment_method,happened_at)
 values(p_from_user,p_to_user,auth.uid(),p_amount_paisa,coalesce(p_description,''),p_payment_method,coalesce(p_happened_at,now()))
 returning id into v_id;

 insert into public.transaction_audit_logs(transaction_id,actor_id,action,new_data)
 select v_id,auth.uid(),'created',to_jsonb(t) from public.transactions t where t.id=v_id;

 insert into public.notifications(user_id,category,title,body,related_id)
 values(p_to_user,'hisab','New hisab entry',coalesce(p_description,''),v_id);

 return v_id;
end
$func$;

-- Only the original sender may change the entry.
create or replace function public.edit_transaction(
 p_transaction_id uuid,
 p_amount_paisa bigint,
 p_description text
) returns void
language plpgsql
security definer
set search_path=public
as $func$
declare
 v_old public.transactions%rowtype;
 v_new jsonb;
begin
 select * into v_old from public.transactions where id=p_transaction_id for update;
 if not found or v_old.deleted_at is not null then
  raise exception 'Transaction not found';
 end if;
 if v_old.from_user<>auth.uid() then
  raise exception 'Only the person who gave the money can edit this entry';
 end if;
 if p_amount_paisa is null or p_amount_paisa<=0 or length(coalesce(p_description,''))>500 then
  raise exception 'Invalid edit';
 end if;

 update public.transactions
 set amount_paisa=p_amount_paisa,description=coalesce(p_description,''),edited_at=now()
 where id=p_transaction_id;

 select to_jsonb(t) into v_new from public.transactions t where t.id=p_transaction_id;
 insert into public.transaction_audit_logs(transaction_id,actor_id,action,old_data,new_data)
 values(p_transaction_id,auth.uid(),'edited',to_jsonb(v_old),v_new);

 insert into public.notifications(user_id,category,title,body,related_id)
 values(v_old.to_user,'hisab','Hisab entry edited',coalesce(p_description,''),p_transaction_id);
end
$func$;

-- For a repayment, the original receiver is now the person sending money back.
create or replace function public.create_settlement(
 p_transaction_id uuid,
 p_amount_paisa bigint,
 p_note text
) returns uuid
language plpgsql
security definer
set search_path=public
as $func$
declare
 v_tx public.transactions%rowtype;
 v_paid bigint;
 v_id uuid;
begin
 select * into v_tx from public.transactions where id=p_transaction_id for update;
 if not found or v_tx.deleted_at is not null then
  raise exception 'Transaction unavailable';
 end if;
 if auth.uid()<>v_tx.to_user then
  raise exception 'Only the person repaying the money can record this repayment';
 end if;
 if p_amount_paisa is null or p_amount_paisa<=0 or length(coalesce(p_note,''))>300 then
  raise exception 'Invalid repayment';
 end if;

 select coalesce(sum(amount_paisa),0) into v_paid
 from public.settlements where transaction_id=p_transaction_id;
 if v_paid+p_amount_paisa>v_tx.amount_paisa then
  raise exception 'Repayment exceeds outstanding';
 end if;

 insert into public.settlements(transaction_id,paid_by,amount_paisa,note)
 values(p_transaction_id,auth.uid(),p_amount_paisa,coalesce(p_note,'')) returning id into v_id;

 insert into public.notifications(user_id,category,title,body,related_id)
 values(v_tx.from_user,'repayment','Repayment recorded',coalesce(p_note,''),p_transaction_id);

 return v_id;
end
$func$;

revoke all on function public.create_transaction(uuid,uuid,bigint,text,text,timestamptz) from public;
revoke all on function public.edit_transaction(uuid,bigint,text) from public;
revoke all on function public.create_settlement(uuid,bigint,text) from public;
grant execute on function public.create_transaction(uuid,uuid,bigint,text,text,timestamptz) to authenticated;
grant execute on function public.edit_transaction(uuid,bigint,text) to authenticated;
grant execute on function public.create_settlement(uuid,bigint,text) to authenticated;
