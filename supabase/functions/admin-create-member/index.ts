import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

Deno.serve(async (request) => {
  if (request.method !== "POST") return new Response("Method not allowed", { status: 405 });
  const authHeader = request.headers.get("Authorization") || "";
  const token = authHeader.replace(/^Bearer\s+/i, "");
  if (!token) return Response.json({ error: "Sign in required." }, { status: 401 });

  const url = Deno.env.get("SUPABASE_URL")!;
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const userClient = createClient(url, anonKey, { global: { headers: { Authorization: `Bearer ${token}` } } });
  const adminClient = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });

  const { data: { user }, error: authError } = await userClient.auth.getUser(token);
  if (authError || !user) return Response.json({ error: "Invalid session." }, { status: 401 });

  const { data: actor, error: actorError } = await adminClient
    .from("profiles").select("role,is_active").eq("id", user.id).maybeSingle();
  if (actorError || !actor?.is_active || actor.role !== "admin") {
    return Response.json({ error: "Admin access required." }, { status: 403 });
  }

  let body: { display_name?: string; email?: string; password?: string };
  try { body = await request.json(); } catch { return Response.json({ error: "Invalid request." }, { status: 400 }); }
  const displayName = body.display_name;
  const email = String(body.email || "").trim().toLowerCase();
  const password = String(body.password || "");
  if (!["Piyaro", "Jalal"].includes(displayName || "") || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) || password.length < 10) {
    return Response.json({ error: "Choose the missing member, a valid email and a password of at least 10 characters." }, { status: 400 });
  }

  const { data: profiles, error: listError } = await adminClient.from("profiles").select("display_name");
  if (listError) return Response.json({ error: listError.message }, { status: 500 });
  if ((profiles || []).some(p => p.display_name === displayName)) {
    return Response.json({ error: displayName + " already has an account." }, { status: 409 });
  }
  if ((profiles || []).length >= 3) return Response.json({ error: "The RPJ three-member limit has been reached." }, { status: 409 });

  const { data: created, error: createError } = await adminClient.auth.admin.createUser({
    email, password, email_confirm: true, user_metadata: { display_name: displayName }
  });
  if (createError || !created.user) return Response.json({ error: createError?.message || "Could not create account." }, { status: 400 });

  const { error: profileError } = await adminClient.from("profiles").insert({
    id: created.user.id, display_name: displayName, role: "member", is_active: true
  });
  if (profileError) {
    await adminClient.auth.admin.deleteUser(created.user.id);
    return Response.json({ error: profileError.message }, { status: 500 });
  }
  return Response.json({ success: true, display_name: displayName, message: displayName + " account created." });
});
