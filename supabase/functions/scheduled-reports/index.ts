import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const TZ = "Asia/Karachi";
const localDate = (date: Date) => new Intl.DateTimeFormat("en-CA", {
  timeZone: TZ, year: "numeric", month: "2-digit", day: "2-digit"
}).format(date);
const localMidnight = (dateText: string) => new Date(dateText + "T00:00:00+05:00");
const pkr = (paisa: number) => "PKR " + (paisa / 100).toLocaleString("en-PK", { minimumFractionDigits: 2, maximumFractionDigits: 2 });

Deno.serve(async (request) => {
  if (request.method !== "POST") return new Response("Method not allowed", { status: 405 });
  const expected = Deno.env.get("REPORT_CRON_SECRET");
  if (!expected || request.headers.get("x-cron-secret") !== expected) {
    return Response.json({ error: "Unauthorized." }, { status: 401 });
  }

  const supabase = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    { auth: { persistSession: false, autoRefreshToken: false } }
  );

  const now = new Date();
  const today = localDate(now);
  const todayStart = localMidnight(today);
  const weekday = new Intl.DateTimeFormat("en-US", { timeZone: TZ, weekday: "short" }).format(now);
  const daysSinceMonday = (["Mon","Tue","Wed","Thu","Fri","Sat","Sun"].indexOf(weekday));
  const monday = new Date(todayStart.getTime() - daysSinceMonday * 86400000);
  const [profilesResult, txResult, settlementsResult] = await Promise.all([
    supabase.from("profiles").select("id,display_name").eq("is_active", true),
    supabase.from("transactions").select("id,from_user,to_user,amount_paisa,happened_at,created_at,description"),
    supabase.from("settlements").select("id,transaction_id,amount_paisa,created_at")
  ]);
  if (profilesResult.error || txResult.error || settlementsResult.error) {
    return Response.json({ error: "Could not prepare reports." }, { status: 500 });
  }

  const profiles = profilesResult.data || [];
  const transactions = txResult.data || [];
  const settlements = settlementsResult.data || [];
  const sunday = weekday === "Sun";
  const reports = [{ label: "Daily", start: todayStart, end: now }];
  if (sunday) reports.push({ label: "Weekly", start: monday, end: now });

  for (const profile of profiles) {
    const ownTx = transactions.filter(t => t.from_user === profile.id || t.to_user === profile.id);
    const ownIds = new Set(ownTx.map(t => t.id));
    const ownSettlements = settlements.filter(s => ownIds.has(s.transaction_id));
    for (const report of reports) {
      const startMs = report.start.getTime(), endMs = report.end.getTime();
      const txInPeriod = ownTx.filter(t => {
        const time = new Date(t.happened_at).getTime();
        return time >= startMs && time <= endMs;
      });
      const settlementsInPeriod = ownSettlements.filter(s => {
        const time = new Date(s.created_at).getTime();
        return time >= startMs && time <= endMs;
      });
      const sent = txInPeriod.filter(t => t.from_user === profile.id).reduce((n,t) => n + Number(t.amount_paisa), 0);
      const received = txInPeriod.filter(t => t.to_user === profile.id).reduce((n,t) => n + Number(t.amount_paisa), 0);
      const repaid = settlementsInPeriod.reduce((n,s) => n + Number(s.amount_paisa), 0);
      const body = txInPeriod.length + " new entries · Sent " + pkr(sent) +
        " · Received " + pkr(received) + " · Repayments " + pkr(repaid) +
        ". Open Reports in RPJ Hisab Kitab for the statement.";
      const { error } = await supabase.from("notifications").insert({
        user_id: profile.id,
        category: "report",
        title: report.label + " hisab report is ready",
        body,
        related_id: null
      });
      if (error) return Response.json({ error: "Could not save a member report notification." }, { status: 500 });
    }
  }
  return Response.json({ success: true, generated: reports.map(r => r.label), members: profiles.length });
});
