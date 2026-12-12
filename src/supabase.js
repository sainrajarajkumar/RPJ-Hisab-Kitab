import { createClient } from "@supabase/supabase-js";

// This is the public Supabase client key. Database access is still controlled by RLS.
const url = import.meta.env.VITE_SUPABASE_URL || "https://ahtmwrzyonyixxptuvca.supabase.co";
const key = import.meta.env.VITE_SUPABASE_ANON_KEY || "sb_publishable_XYNkjYaeyg260jSE_vtQIw_T2FQStl_";

export const configured = Boolean(url && key && !url.includes("YOUR_PROJECT"));
export const supabase = configured
  ? createClient(url, key, {
      auth: {
        persistSession: true,
        autoRefreshToken: true,
        detectSessionInUrl: true,
      },
      realtime: { params: { eventsPer second: 10 } },
    })
  : null;
