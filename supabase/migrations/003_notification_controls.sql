-- Allow each member to manually clear only their own in-app notifications.
create policy "own notifications delete" on public.notifications
for delete to authenticated using(user_id=auth.uid());
grant delete on public.notifications to authenticated;
